using System;
using System.IO;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Threading.Tasks;
using System.Collections.Generic;
class Lab {
 static string nativeProbe,selectedApp;
 static int checks,blocked;
 static BindingTable gate=new BindingTable();
 static void Check(bool success,string what){
    if(!success)throw new Exception("FAIL "+what);
    checks++;
 }
 static string Read(Process p){
    var r=p.StandardOutput.ReadLineAsync();
    if(!r.Wait(4000)||r.Result==null)throw new IOException("Fixture unavailable");
    if(r.Result.StartsWith("ERROR "))throw new IOException(r.Result);
    return r.Result;
 }
 class Client:IDisposable {
    Process p;
    public int port;
    public ulong endpoint;
    public BindingTable.Binding binding;
    public Client(string dir,int v,string proto,int port=0,int dest=0){
        string path=Path.GetFullPath(Path.Combine(dir,"Game.exe"));
        p=Process.Start(new ProcessStartInfo(path,v+" "+proto+" "+port+(dest==0?"":" "+dest)){
           CreateNoWindow=true,UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true
        });
        try{
            string[] parts=Read(p).Split(' ');
            this.port=int.Parse(parts[0]);
            endpoint=ulong.Parse(parts[1]);
            var id=WfpIdentity.AppId(p.MainModule.FileName);
            Check(id!=null && endpoint!=0,"identity available");
            binding=gate.Open(endpoint,id);
            Check(binding!=null,"endpoint conflict");
        }catch{Dispose();throw;}
    }
    public void Send(){
        p.StandardInput.WriteLine("send");
        Check(ulong.Parse(Read(p))==endpoint,"endpoint changed during send");
    }
    public void Dispose(){
        if(p==null)return;
        gate.Close(binding);
        try{p.StandardInput.Close();p.WaitForExit(3000);}finally{p.Dispose();p=null;}
    }
 }
 static void Probe(int v,string proto){
    bool tcp=proto=="tcp";
    var ip=v==4?IPAddress.Loopback:IPAddress.IPv6Loopback;
    using(var server=new Socket(ip.AddressFamily,tcp?SocketType.Stream:SocketType.Dgram,tcp?ProtocolType.Tcp:ProtocolType.Udp)){
        server.Bind(new IPEndPoint(ip,0));
        if(tcp)server.Listen(2);
        int dest=((IPEndPoint)server.LocalEndPoint).Port;
        int local;
        using(var a=new Client("A",v,proto,0,dest))
        using(var b=new Client("B",v,proto,tcp?0:a.port,dest)){
            local=a.port;
            Check(a.endpoint!=b.endpoint,"distinct endpoints");
            Check(tcp || a.port==b.port,"shared UDP port");
            Check(gate.Selected(a.binding,a.endpoint) && !gate.Selected(b.binding,b.endpoint),"only selected A");
            Check(!gate.Selected(b.binding,a.endpoint) && !gate.Selected(a.binding,b.endpoint),"wrong association");
            Console.WriteLine("IPv{0} {1} {2}: distinct ALE endpoints, selection OK",v,proto,tcp?"connected":"shared bind");
            foreach(var client in new[]{a,b}){
               ulong observed=Delivery(client,server,tcp);
               if(nativeProbe!=null) {
                   NativeCheck(client,observed,v,tcp,dest,client==a);
                   NativeCheck(client,client==a?b.endpoint:a.endpoint,v,tcp,dest,false);
               }
            }
            if(!tcp){
                var old=b.binding;var ep=b.endpoint;b.Dispose();
                Check(!gate.Selected(old,ep) && gate.Selected(a.binding,a.endpoint),"shared close");
                a.Dispose();
                using(var next=new Client("A",v,proto,local,dest)){
                    Check(!gate.Selected(old,ep) && !gate.Selected(old,next.endpoint) && gate.Selected(next.binding,next.endpoint),"rebind");
                    ulong observed=Delivery(next,server,false);
                    if(nativeProbe!=null) {
                        NativeCheck(next,observed,v,false,dest,true);
                        if(ep!=observed)NativeCheck(next,ep,v,false,dest,false);
                    }
                }
            }
        }
        Console.WriteLine("IPv{0} {1} loopback delivery OK",v,proto);
    }
 }
 static void BoundOnly(int v,string proto){
    using(var a=new Client("A",v,proto))
    using(var b=new Client("B",v,proto,proto=="udp"?a.port:0)){
        Check(a.endpoint!=b.endpoint && gate.Selected(a.binding,a.endpoint) && !gate.Selected(b.binding,b.endpoint),"bind only");
    }
 }
 // Only our fixtures supply an endpoint marker. Never infer identity from arbitrary game data.
 static void NativeCheck(Client c,ulong observed,int version,bool tcp,int dest,bool expect){
    using(var p=Process.Start(new ProcessStartInfo(nativeProbe,"--local-data"){
        CreateNoWindow=true,UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true
    })){
        using(var writer=new BinaryWriter(p.StandardInput.BaseStream)){
            writer.Write((uint)version);
            writer.Write((uint)(tcp?6:17));
            writer.Write((uint)c.port);
            writer.Write((uint)dest);
            writer.Write(c.endpoint);
            writer.Write(observed);
            foreach(var id in new[]{selectedApp,c.binding.App}){
                byte[] blob=Convert.FromBase64String(id);
                writer.Write(blob.Length);
                writer.Write(blob);
            }
        }
        string actual=Read(p);
        Check(p.WaitForExit(5000) && p.ExitCode==0 && actual==(expect?"selected":"unselected"),"native conntrack decision "+actual);
        Console.WriteLine("Native IPv{0} {1} {2} {3}",version,tcp?"tcp":"udp",c.binding.App==selectedApp?"A":"B",observed==c.endpoint?actual:"mismatched marker rejected");
    }
 }
 static ulong Delivery(Client c,Socket server,bool tcp){
    c.Send();
    if(!server.Poll(2000000,SelectMode.SelectRead))throw new TimeoutException("Loopback delivery timeout");
    var rx=tcp?server.Accept():server;
    try{
        rx.ReceiveTimeout=2000;
        var buf=new byte[8];int got=0;
        EndPoint sender=new IPEndPoint(IPAddress.Any,0);
        if(tcp){
            sender=rx.RemoteEndPoint;
            do{int n=rx.Receive(buf,got,8-got,SocketFlags.None);if(n==0)break;got+=n;}while(got<8);
        }else{
            sender=new IPEndPoint(((IPEndPoint)server.LocalEndPoint).Address,0);
            got=rx.ReceiveFrom(buf,ref sender);
        }
        Check(((IPEndPoint)sender).Port==c.port,"source port changed");
        Check(got==8 && BitConverter.ToUInt64(buf,0)==c.endpoint,"fixture delivery");
        return BitConverter.ToUInt64(buf,0);
    }finally{if(tcp)rx.Dispose();}
 }
 static void MarkerCase(int v,bool tcp){
    var ip=v==4?IPAddress.Loopback:IPAddress.IPv6Loopback;
    string proto=tcp?"tcp":"udp";
    using(var server=new Socket(ip.AddressFamily,tcp?SocketType.Stream:SocketType.Dgram,tcp?ProtocolType.Tcp:ProtocolType.Udp)){
        server.Bind(new IPEndPoint(ip,0));
        if(tcp)server.Listen(2);
        int dest=((IPEndPoint)server.LocalEndPoint).Port;
        using(var baseline=new Client("A",v,proto,0,dest))Delivery(baseline,server,tcp);
        using(new LoopbackMarker(v,dest))
        using(var b=new Client("B",v,proto,0,dest)){
            int shared=tcp?0:b.port;
            Delivery(b,server,tcp);
            bool denied=false;
            try{
                using(var a=new Client("A",v,proto,shared,dest)){
                    if(tcp)throw new Exception("Unexpected TCP connect");
                    a.Send();
                    denied=!server.Poll(600000,SelectMode.SelectRead);
                }
            }catch(IOException e){if(e.Message!="ERROR AccessDenied")throw;denied=true;}
            Check(denied,"A must be blocked by the test marker");
            if(!tcp){
                Delivery(b,server,false);
                b.Dispose();
                using(var replacement=new Client("B",v,proto,shared,dest))Delivery(replacement,server,false);
            }
        }
        using(var after=new Client("A",v,proto,0,dest))Delivery(after,server,tcp);
        Console.WriteLine("WFP AppId marker verified IPv{0} {1}: baseline, A blocked, B delivered, restored",v,proto);
    }
 }
 static int Main(string[] args){
    var a=WfpIdentity.AppId(Path.GetFullPath("A/Game.exe"));
    var b=WfpIdentity.AppId(Path.GetFullPath("B/Game.exe"));
    Check(a!=null && b!=null && a!=b,"two AppIds");
    selectedApp=a;
    int probeArg=Array.IndexOf(args,"--native");
    if(probeArg>=0)nativeProbe=args[probeArg+1];
    Check(WfpIdentity.AppId("Game.exe")==null,"reject filename");
    gate.SetSelection(a);
    var old=gate.Open(11,b);gate.Close(old);
    var fresh=gate.Open(11,a);gate.Close(old);
    Check(gate.Selected(fresh,11) && !gate.Selected(old,11),"recycled numeric ID");
    Check(!gate.Selected(fresh,0) && !gate.Selected(null,11),"missing metadata");
    Check(gate.Open(11,b)==null && !gate.Selected(fresh,11),"ambiguous owner");
    gate.SetSelection(a);var x=gate.Open(12,a);gate.SetSelection(b);
    Check(!gate.Selected(x,12),"selection revocation");
    gate.SetSelection(a);
    bool ipv4Only=Array.IndexOf(args,"--ipv4-only")>=0;
    if(ipv4Only) Console.WriteLine("IPv4-only run requested. IPv6 not tested.");
    foreach(var v in (ipv4Only?new[]{4}:new[]{4,6}))foreach(var p in new[]{"tcp","udp"}){
        BoundOnly(v,p);
        Console.WriteLine("IPv{0} {1} bind only OK",v,p);
        try{Probe(v,p);}catch(IOException e){blocked++;Console.WriteLine("INCOMPLETE "+e.Message);}
        catch(TimeoutException e){blocked++;Console.WriteLine("INCOMPLETE "+e.Message);}catch(SocketException e){blocked++;Console.WriteLine("INCOMPLETE "+e.SocketErrorCode);}
    }
    if(args.Length==1 && args[0]=="--marker")foreach(var v in new[]{4,6})foreach(var tcp in new[]{true,false})MarkerCase(v,tcp);
    Console.WriteLine("Assertions {0}, incomplete loopback cases {1}. No WFP driver attached.",checks,blocked);
    return blocked==0?0:2;
 }
}
