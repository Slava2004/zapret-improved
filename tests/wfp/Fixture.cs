using System;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Diagnostics;
class Game {
 public static ulong Endpoint(Socket s) {
    var bytes=new byte[8];
    int size=s.IOControl(0x580000cd,null,bytes);
    if(size!=8 || BitConverter.ToUInt64(bytes,0)==0)throw new Exception("Invalid WFP endpoint: "+size);
    return BitConverter.ToUInt64(bytes,0);
 }
 static void Main(string[] args) {
    try {
      var ip=args[0]=="6"?IPAddress.IPv6Loopback:IPAddress.Loopback;
      bool tcp=args[1]=="tcp";
      using(var s=new Socket(ip.AddressFamily,tcp?SocketType.Stream:SocketType.Dgram,tcp?ProtocolType.Tcp:ProtocolType.Udp)){
        if(!tcp){
          s.ExclusiveAddressUse=false;
          s.SetSocketOption(SocketOptionLevel.Socket,SocketOptionName.ReuseAddress,true);
        }
        s.Bind(new IPEndPoint(ip,int.Parse(args[2])));
        if(tcp && args.Length>3)s.Connect(ip,int.Parse(args[3]));
        Console.WriteLine(((IPEndPoint)s.LocalEndPoint).Port+" "+Endpoint(s));
        while(true){
          var line=Console.ReadLine(); if(line==null||line=="exit")break;
          if(line=="query"){Console.WriteLine(Endpoint(s));continue;}
          byte[] bytes=BitConverter.GetBytes(Endpoint(s));
          if(tcp)s.Send(bytes);
          else s.SendTo(bytes,new IPEndPoint(ip,int.Parse(line)));
          Console.WriteLine(Endpoint(s));
        }
      }
    } catch(SocketException e){Console.WriteLine("ERROR "+e.SocketErrorCode);Environment.ExitCode=1;} catch(Exception e){Console.WriteLine("ERROR "+e.Message);Environment.ExitCode=1;}
 }
}
