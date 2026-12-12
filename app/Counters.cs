using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

// PDH resolves English counter names on localized Windows installations.
public sealed class OptimizerCounters : IDisposable {
    [StructLayout(LayoutKind.Sequential)]
    struct Value { public uint status; public double number; }
    [StructLayout(LayoutKind.Sequential)]
    struct Item { public IntPtr name; public Value value; }
    [DllImport("pdh.dll", CharSet=CharSet.Unicode)] static extern uint PdhOpenQuery(string source, IntPtr context, out IntPtr query);
    [DllImport("pdh.dll", CharSet=CharSet.Unicode)] static extern uint PdhAddEnglishCounter(IntPtr query, string path, IntPtr context, out IntPtr counter);
    [DllImport("pdh.dll")] static extern uint PdhCollectQueryData(IntPtr query);
    [DllImport("pdh.dll")] static extern uint PdhCloseQuery(IntPtr query);
    [DllImport("pdh.dll", CharSet=CharSet.Unicode)] static extern uint PdhGetFormattedCounterArray(IntPtr counter, uint format, ref uint bytes, out uint count, IntPtr buffer);
    IntPtr query;
    readonly Dictionary<string,IntPtr> handles = new Dictionary<string,IntPtr>();
    void Add(string id,string path) {
        IntPtr h;
        if(PdhAddEnglishCounter(query,path,IntPtr.Zero,out h)==0) handles[id]=h;
    }
    public OptimizerCounters() {
        if(PdhOpenQuery(null,IntPtr.Zero,out query)!=0) throw new InvalidOperationException("PDH");
        Add("cores", @"\Processor Information(*)\% Processor Time");
        Add("mhz", @"\Processor Information(*)\Processor Frequency");
        Add("gpu", @"\GPU Engine(*)\Utilization Percentage");
        Add("vram", @"\GPU Adapter Memory(*)\Dedicated Usage");
        Add("disk", @"\PhysicalDisk(*)\Disk Bytes/sec");
        Add("net", @"\Network Interface(*)\Bytes Total/sec");
        PdhCollectQueryData(query);
    }
    Dictionary<string,double> Read(string id) {
        var values = new Dictionary<string,double>();
        IntPtr h; uint bytes=0, count;
        if(!handles.TryGetValue(id,out h)) return values;
        const uint format=0x200;
        PdhGetFormattedCounterArray(h,format,ref bytes,out count,IntPtr.Zero);
        if(bytes==0 || bytes>16777216) return values;
        int size=Marshal.SizeOf(typeof(Item)), capacity=(int)bytes;
        IntPtr mem=Marshal.AllocHGlobal(capacity);
        try {
            if(PdhGetFormattedCounterArray(h,format,ref bytes,out count,mem)!=0 || count>capacity/size) return values;
            for(int i=0;i<count;i++){
                Item item=(Item)Marshal.PtrToStructure(IntPtr.Add(mem,i*size),typeof(Item));
                if(item.value.status>1 || item.name==IntPtr.Zero || item.value.number<0 || Double.IsNaN(item.value.number) || Double.IsInfinity(item.value.number)) continue;
                values[Marshal.PtrToStringUni(item.name)]=item.value.number;
            }
        } finally { Marshal.FreeHGlobal(mem); }
        return values;
    }
    public class Sample {
        public double? Cpu, Gpu, VramMB, DiskMB, NetMB, Mhz;
        public Dictionary<string,double> Cores = new Dictionary<string,double>();
    }
    public Sample Next() {
        var s=new Sample();
        if(PdhCollectQueryData(query)!=0) return s;
        foreach(var c in Read("cores")) {
            if(c.Key=="_Total") s.Cpu=c.Value;
            else if(!c.Key.EndsWith("_Total")) s.Cores[c.Key]=c.Value;
        }
        foreach(var c in Read("mhz")) if(c.Key=="_Total" && c.Value>0) s.Mhz=c.Value;
        foreach(var c in Read("disk")) if(c.Key=="_Total") s.DiskMB=c.Value/1048576;
        foreach(var c in Read("net")) s.NetMB=(s.NetMB??0)+c.Value/1048576;
        foreach(var c in Read("vram")) s.VramMB=(s.VramMB??0)+c.Value/1048576;
        // An engine is shared by processes. Sum per engine, then take the busiest engine.
        var engines=new Dictionary<string,double>();
        foreach(var c in Read("gpu")) {
            int p=c.Key.IndexOf("luid_",StringComparison.Ordinal);
            if(p<0) continue;
            string key=c.Key.Substring(p);
            double previous;
            engines.TryGetValue(key,out previous);
            engines[key]=previous+c.Value;
            s.Gpu=Math.Min(100,Math.Max(s.Gpu??0,engines[key]));
        }
        return s;
    }
    public void Dispose() {
        if(query!=IntPtr.Zero) { PdhCloseQuery(query); query=IntPtr.Zero; }
    }
}
