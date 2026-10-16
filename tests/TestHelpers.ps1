# ==================================================================
#  ОБЩЕЕ ДЛЯ ТЕСТОВ: Check и поддельный реестр (FakeKey) с теми же
#  методами, что у Microsoft.Win32.RegistryKey.
# ==================================================================
$global:TestFails = 0; $global:TestPasses = 0
function Check([string]$name, [bool]$cond) {
    if ($cond) { $global:TestPasses++ } else { $global:TestFails++; [Console]::WriteLine("FAIL: $name") }
}

if (-not ('FakeKey' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Linq; using Microsoft.Win32;
public class FakeKey {
    public Dictionary<string, FakeKey> Subs = new Dictionary<string, FakeKey>(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, object> Vals = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, RegistryValueKind> Kinds = new Dictionary<string, RegistryValueKind>(StringComparer.OrdinalIgnoreCase);
    FakeKey Walk(string path, bool create) {
        FakeKey cur = this;
        if (string.IsNullOrEmpty(path)) return cur;
        foreach (var part in path.Split('\\')) {
            FakeKey next;
            if (!cur.Subs.TryGetValue(part, out next)) { if (!create) return null; next = new FakeKey(); cur.Subs[part] = next; }
            cur = next;
        }
        return cur;
    }
    public FakeKey OpenSubKey(string path, bool writable) { return Walk(path, false); }
    public FakeKey CreateSubKey(string path) { return Walk(path, true); }
    public void DeleteSubKey(string path, bool throwIfMissing) {
        int i = path.LastIndexOf('\\');
        var parent = i < 0 ? this : Walk(path.Substring(0, i), false);
        string leaf = i < 0 ? path : path.Substring(i + 1);
        FakeKey k;
        if (parent == null || !parent.Subs.TryGetValue(leaf, out k)) { if (throwIfMissing) throw new ArgumentException("missing"); return; }
        if (k.Subs.Count > 0) throw new InvalidOperationException("has subkeys");
        parent.Subs.Remove(leaf);
    }
    public string[] GetValueNames() { return Vals.Keys.ToArray(); }
    public RegistryValueKind GetValueKind(string n) { return Kinds[n]; }
    public object GetValue(string n, object def, RegistryValueOptions o) { object v; return Vals.TryGetValue(n, out v) ? v : def; }
    public object GetValue(string n) { object v; return Vals.TryGetValue(n, out v) ? v : null; }
    public void SetValue(string n, object v, RegistryValueKind k) {
        if (k == RegistryValueKind.DWord && !(v is int)) throw new ArgumentException("DWord needs Int32, got " + (v == null ? "null" : v.GetType().Name));
        if (k == RegistryValueKind.Binary && !(v is byte[])) throw new ArgumentException("Binary needs byte[]");
        if (k == RegistryValueKind.MultiString && !(v is string[])) throw new ArgumentException("MultiString needs string[]");
        Vals[n] = v; Kinds[n] = k;
    }
    public void DeleteValue(string n, bool t) { Vals.Remove(n); Kinds.Remove(n); }
    public int ValueCount { get { return Vals.Count; } }
    public int SubKeyCount { get { return Subs.Count; } }
    public void Close() {}
    public int TotalCount() { int c = Vals.Count + Subs.Count; foreach (var s in Subs.Values) c += s.TotalCount(); return c; }
}
'@
}

