using System;
using System.IO;
using System.Runtime.InteropServices;

// CI-only measurement marker. Dynamic block limited to the A fixture, loopback and
// one ephemeral destination port. Never registered by the application.
internal sealed class LoopbackMarker : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct Session {
        public Guid key;
        public IntPtr name, desc;
        public uint flags, timeout, pid;
        public IntPtr sid, user;
        public int kernel;
    }
    [StructLayout(LayoutKind.Sequential)] struct Value {
        public uint type;
        public IntPtr data;
    }
    [StructLayout(LayoutKind.Sequential)] struct Condition {
        public Guid field;
        public uint match;
        public Value value;
    }
    [StructLayout(LayoutKind.Sequential)] struct Filter {
        public Guid key;
        public IntPtr name, description;
        public uint flags;
        public IntPtr provider;
        public uint size;
        public IntPtr data;
        public Guid layer, sublayer;
        public Value weight;
        public uint count;
        public IntPtr conditions;
        public uint action;
        public Guid actionKey;
        public ulong context1,context2;
        public IntPtr reserved;
        public ulong id;
        public Value effective;
    }
    [DllImport("fwpuclnt.dll")] static extern uint FwpmEngineOpen0(IntPtr server,uint auth,IntPtr identity,ref Session session,out IntPtr engine);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmEngineClose0(IntPtr engine);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmFilterAdd0(IntPtr engine,ref Filter filter,IntPtr sd,out ulong id);
    [DllImport("fwpuclnt.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern uint FwpmGetAppIdFromFileName0(string file, out IntPtr id);
    [DllImport("fwpuclnt.dll")] static extern void FwpmFreeMemory0(ref IntPtr p);
    IntPtr engine;
    static void Require(uint err,string op){
        if(err!=0)throw new InvalidOperationException(op+" 0x"+err.ToString("X8"));
    }
    public LoopbackMarker(int version,int port){
        if(Environment.GetEnvironmentVariable("GITHUB_ACTIONS")!="true" ||
            Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT")!="github-hosted" ||
            IntPtr.Size!=8 || port<1024 || port>65535) throw new InvalidOperationException("Hosted lab only");
        var session=new Session{flags=1}; // FWPM_SESSION_FLAG_DYNAMIC
        IntPtr app=IntPtr.Zero, name=IntPtr.Zero, cond=IntPtr.Zero;
        try{
            Require(FwpmEngineOpen0(IntPtr.Zero,10,IntPtr.Zero,ref session,out engine),"BFE");
            Require(FwpmGetAppIdFromFileName0(Path.GetFullPath("A/Game.exe"),out app),"AppId");
            var rules=new Condition[]{
                new Condition{field=new Guid("d78e1e87-8644-4ea5-9437-d809ecefc971"),value=new Value{type=12,data=app}},
                new Condition{field=new Guid("c35a604d-d22b-4e1a-91b4-68f674ee674b"),value=new Value{type=2,data=new IntPtr(port)}},
                new Condition{field=new Guid("632ce23b-5167-435c-86d7-e903684aa80c"),match=6,value=new Value{type=3,data=new IntPtr(1)}}
            };
            int stride=Marshal.SizeOf(typeof(Condition));
            cond=Marshal.AllocHGlobal(stride*rules.Length);
            for(int i=0;i<rules.Length;i++) Marshal.StructureToPtr(rules[i],IntPtr.Add(cond,i*stride),false);
            name=Marshal.StringToHGlobalUni("Temporary loopback fixture A");
            var f=new Filter{
                name=name,layer=new Guid(version==4?"c38d57d1-05a7-4c33-904f-7fbceee60e82":"4a72393b-319f-44bc-84c3-ba54dcb3b6b4"),
                sublayer=new Guid("eebecc03-ced4-4380-819a-2734397b2b74"),
                count=(uint)rules.Length,conditions=cond,action=0x1001
            };
            ulong id;
            Require(FwpmFilterAdd0(engine,ref f,IntPtr.Zero,out id),"Temporary fixture filter");
        }catch{Dispose();throw;}
        finally{
            if(app!=IntPtr.Zero)FwpmFreeMemory0(ref app);
            if(name!=IntPtr.Zero)Marshal.FreeHGlobal(name);
            if(cond!=IntPtr.Zero)Marshal.FreeHGlobal(cond);
        }
    }
    public void Dispose(){
        if(engine==IntPtr.Zero)return;
        var h=engine;engine=IntPtr.Zero;
        Require(FwpmEngineClose0(h),"Close dynamic session");
    }
}
