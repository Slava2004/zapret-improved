using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Collections.Generic;

// Laboratory adapter for ALE AppId. No registration of filters or callouts.
internal static class WfpIdentity {
    [StructLayout(LayoutKind.Sequential)] struct Blob { public uint Size; public IntPtr Data; }
    [DllImport("fwpuclnt.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern uint FwpmGetAppIdFromFileName0(string file, out IntPtr id);
    [DllImport("fwpuclnt.dll")] static extern void FwpmFreeMemory0(ref IntPtr p);
    public static string AppId(string path) {
        if (String.IsNullOrEmpty(path) || !Path.IsPathRooted(path) || !File.Exists(path)) return null;
        IntPtr p;
        uint err=FwpmGetAppIdFromFileName0(Path.GetFullPath(path),out p);
        if(err!=0 || p==IntPtr.Zero) return null;
        try {
            var blob=(Blob)Marshal.PtrToStructure(p,typeof(Blob));
            if(blob.Data==IntPtr.Zero || blob.Size==0 || blob.Size>65536) return null;
            var bytes=new byte[blob.Size]; Marshal.Copy(blob.Data,bytes,0,bytes.Length);
            return Convert.ToBase64String(bytes);
        } finally { FwpmFreeMemory0(ref p); }
    }
}

// One object per authenticated endpoint lifetime. This is a decision model, not a packet source.
// A real WFP consumer must retain this context with the original operation, never reconstruct
// it later from a port, a PID, or a numeric handle alone.
internal sealed class BindingTable {
    internal sealed class Binding {
        internal readonly ulong Endpoint;
        internal readonly string App;
        internal Binding(ulong endpoint,string app){ Endpoint=endpoint;App=app; }
    }
    readonly Dictionary<ulong,Binding> live = new Dictionary<ulong,Binding>();
    readonly HashSet<string> allowed = new HashSet<string>(StringComparer.Ordinal);
    public void SetSelection(params string[] ids){
        lock(live){
            allowed.Clear(); live.Clear();
            foreach(var id in ids) if(!String.IsNullOrEmpty(id))allowed.Add(id);
        }
    }
    public Binding Open(ulong endpoint,string app){
        if(endpoint==0)return null;
        lock(live){
            if(live.ContainsKey(endpoint) || String.IsNullOrEmpty(app)){
                live[endpoint]=null; // ambiguity persists until reset
                return null;
            }
            return live[endpoint]=new Binding(endpoint,app);
        }
    }
    public bool Selected(Binding token,ulong endpoint){
        lock(live){
            Binding current;
            return token!=null && endpoint!=0 && token.Endpoint==endpoint &&
                live.TryGetValue(endpoint,out current) && Object.ReferenceEquals(token,current) &&
                allowed.Contains(token.App);
        }
    }
    public void Close(Binding token){
        lock(live){
            Binding current;
            if(token!=null && live.TryGetValue(token.Endpoint,out current) &&
                Object.ReferenceEquals(token,current)) live.Remove(token.Endpoint);
        }
    }
}
