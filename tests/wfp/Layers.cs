using System;
using System.Runtime.InteropServices;
public static class WfpLayers {
    [StructLayout(LayoutKind.Sequential)] struct Layer {
        public Guid key;
        public IntPtr name, description;
        public uint flags, count;
        public IntPtr fields;
        public Guid subLayer;
        public ushort id;
    }
    [DllImport("fwpuclnt.dll")] static extern uint FwpmEngineOpen0(IntPtr server,uint auth,IntPtr identity,IntPtr session,out IntPtr engine);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmEngineClose0(IntPtr engine);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmLayerGetByKey0(IntPtr engine,ref Guid key,out IntPtr layer);
    [DllImport("fwpuclnt.dll")] static extern void FwpmFreeMemory0(ref IntPtr p);
    static readonly Guid app=new Guid("d78e1e87-8644-4ea5-9437-d809ecefc971");
    public static int Main(string[] args) {
        IntPtr h;
        uint err=FwpmEngineOpen0(IntPtr.Zero,10,IntPtr.Zero,IntPtr.Zero,out h);
        if(err!=0){Console.WriteLine("FwpmEngineOpen0 0x{0:X8}",err);return 2;}
        try {
            foreach(string item in args){
                var parts=item.Split('=');
                Guid id=new Guid(parts[1]);
                IntPtr p;
                err=FwpmLayerGetByKey0(h,ref id,out p);
                if(err!=0){Console.WriteLine("{0}: 0x{1:X8}",parts[0],err);continue;}
                try {
                    var layer=(Layer)Marshal.PtrToStructure(p,typeof(Layer));
                    bool found=false;
                    for(int i=0;i<layer.count;i++){
                        var field=Marshal.ReadIntPtr(layer.fields,i*(IntPtr.Size+8));
                        if(field!=IntPtr.Zero && (Guid)Marshal.PtrToStructure(field,typeof(Guid))==app)found=true;
                    }
                    Console.WriteLine("{0} fields={1} ALE_APP_ID={2}",parts[0],layer.count,found);
                } finally{ FwpmFreeMemory0(ref p); }
            }
        }finally{FwpmEngineClose0(h);}
        return 0;
    }
}
