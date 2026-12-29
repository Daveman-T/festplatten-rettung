# Holt Dateien mit Namen, Ordnern und Datum aus einem NTFS-Abbild von platte-sichern.ps1. Liest nur das Abbild, nie die defekte Platte.
#   -Abbildordner  Ordner mit P<Nr>_Abbild.img und P<Nr>_Karte.bin     -Partition  Nummer wie beim Sichern
#   -Ziel  neuer Ordner auf einer gesunden Platte    -NurListe  nur zaehlen und pruefen    -Geloescht  geloeschte statt vorhandene Dateien
#   -Muster  nur Pfade, die auf diesen regulaeren Ausdruck passen, z. B. "^Bilder.Urlaub" (Punkt statt Backslash)
# Neben dem Ziel entstehen <Ziel>_Status.txt, <Ziel>_Probleme.csv und bei Bedarf <Ziel>_Luecken.txt. Wiederholen nach dem Nachlesen:
# Dateien mit Luecken werden neu geschrieben, sobald mehr davon gelesen ist. Geloeschte mit Luecken landen unter "<Ziel> (mit Luecken)". Dafuer dasselbe -Ziel nehmen und _Luecken.txt nicht loeschen.
param([Parameter(Mandatory)][string]$Abbildordner, [Parameter(Mandatory)][int]$Partition, [string]$Ziel, [switch]$NurListe, [switch]$Geloescht, [string]$Muster = '')
$ErrorActionPreference = 'Stop'
if (-not $Ziel) { if ($NurListe) { $Ziel = $Abbildordner } else { throw 'Bitte -Ziel angeben.' } }
$Ziel = [IO.Path]::GetFullPath($Ziel); $Abbildordner = (Resolve-Path -LiteralPath $Abbildordner).ProviderPath
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.ComponentModel; using System.IO; using System.Runtime.InteropServices; using System.Text; using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;
public class Holer {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateDirectory(string n, IntPtr sec);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool MoveFileEx(string a, string b, uint f);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool GetFileAttributesEx(string n, int l, byte[] d);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetFileTime(SafeFileHandle h, ref long c, ref long a, ref long w);
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    const int Chunk = 65536;
    class Seg { public long Vcn, Real, Init; public int Flags; public byte[] Res; public List<long[]> Runs; }
    class Rec { public bool Used, Dir, Reparse; public long Base; public string Name; public int Ns = 9; public long Parent; public long C, M, M2; public List<Seg> Data = new List<Seg>(); public int Ads; public bool HasList; public int Seq, PSeq; }
    FileStream img; byte[] map; long cl; int rs; Rec[] recs; int badRecs = 0; long mftFehlt = 0, bmFehlt = 0;
    static Exception Err(string w) { int e = Marshal.GetLastWin32Error(); return new IOException(w + ": " + new Win32Exception(e).Message); }
    void Read(long off, byte[] b, int o, int len) { img.Position = off; while (len > 0) { int x = img.Read(b, o, len); if (x <= 0) throw new IOException("Abbild zu kurz"); o += x; len -= x; } }
    // Bytes in diesem Bereich, die nicht (oder nur teilweise) von der Platte gelesen werden konnten
    long Missing(long off, long len) { long m = 0; for (long c = off / Chunk; c * Chunk < off + len; c++) if (c >= map.Length || map[c] != 1) m += Math.Min(off + len, (c + 1) * Chunk) - Math.Max(off, c * Chunk); return m; }
    // Fingerabdruck der Luecken: aendert sich, sobald an einer davon etwas nachgelesen wurde (auch nur teilweise)
    long spur; void Spur(long off, long len) { for (long c = off / Chunk; c * Chunk < off + len; c++) { int z = c < map.Length ? map[c] : 0; if (z != 1) spur = unchecked(spur * 1000003 + c * 8 + z); } }
    static List<long[]> Runs(byte[] b, int q, int end) {
        var r = new List<long[]>(); long lcn = 0;
        while (q < end && b[q] != 0) {
            int l = b[q] & 15, o = b[q] >> 4; q++; if (l == 0 || l > 8 || o > 8 || q + l + o > end) throw new IOException("Laufliste defekt");
            long c = 0, d = 0; for (int i = 0; i < l; i++) c |= (long)b[q + i] << (8 * i); q += l;
            if (o == 0) { r.Add(new long[] { -1, c }); continue; }
            for (int i = 0; i < o; i++) d |= (long)b[q + i] << (8 * i); if (o < 8 && (b[q + o - 1] & 0x80) != 0) d -= 1L << (8 * o); q += o;
            lcn += d; r.Add(new long[] { lcn, c });
        }
        return r;
    }
    Rec Parse(byte[] b, int s) {
        if (b[s] != 'F' || b[s+1] != 'I' || b[s+2] != 'L' || b[s+3] != 'E') return null;
        int uo = BitConverter.ToUInt16(b, s + 4), uc = BitConverter.ToUInt16(b, s + 6);
        for (int i = 1; i < uc && i * 512 <= rs; i++) { int t = s + i * 512 - 2; if (b[t] != b[s + uo] || b[t+1] != b[s + uo + 1]) { badRecs++; return null; } b[t] = b[s + uo + 2*i]; b[t+1] = b[s + uo + 2*i + 1]; }
        var r = new Rec(); int fl = BitConverter.ToUInt16(b, s + 22); r.Used = (fl & 1) != 0; r.Dir = (fl & 2) != 0; r.Base = BitConverter.ToInt64(b, s + 32) & 0xFFFFFFFFFFFFL; r.Seq = BitConverter.ToUInt16(b, s + 16);
        int p = s + BitConverter.ToUInt16(b, s + 20), stop = s + rs;
        while (p + 24 <= stop) {
            uint t = BitConverter.ToUInt32(b, p); if (t == 0xFFFFFFFF) break; int len = BitConverter.ToInt32(b, p + 4); if (len < 24 || p + len > stop) break;
            bool nr = b[p + 8] != 0; int nl = b[p + 9]; int v = nr ? 0 : p + BitConverter.ToUInt16(b, p + 20), vl = nr ? 0 : BitConverter.ToInt32(b, p + 16);
            if (t == 0x10 && !nr) { r.C = BitConverter.ToInt64(b, v); r.M = BitConverter.ToInt64(b, v + 8); r.M2 = BitConverter.ToInt64(b, v + 16); }
            else if (t == 0x20) r.HasList = true;
            else if (t == 0xC0) r.Reparse = true;
            else if (t == 0x30 && !nr) { int ns = b[v + 65]; int rank = ns == 2 ? 5 : 1; if (rank < r.Ns) { r.Ns = rank; r.Name = Encoding.Unicode.GetString(b, v + 66, b[v + 64] * 2); r.Parent = BitConverter.ToInt64(b, v) & 0xFFFFFFFFFFFFL; r.PSeq = BitConverter.ToUInt16(b, v + 6); } }
            else if (t == 0x80 && nl > 0) r.Ads++;
            else if (t == 0x80) {
                var g = new Seg(); g.Flags = BitConverter.ToUInt16(b, p + 12);
                if (!nr) { g.Res = new byte[vl]; Array.Copy(b, v, g.Res, 0, vl); g.Real = g.Init = vl; }
                else { g.Vcn = BitConverter.ToInt64(b, p + 16); g.Runs = Runs(b, p + BitConverter.ToUInt16(b, p + 32), p + len); if (g.Vcn == 0) { g.Real = BitConverter.ToInt64(b, p + 48); g.Init = BitConverter.ToInt64(b, p + 56); } }
                r.Data.Add(g);
            }
            p += len;
        }
        return r;
    }
    void Load(string dir, string p) {
        map = File.ReadAllBytes(Path.Combine(dir, p + "_Karte.bin")); img = new FileStream(Path.Combine(dir, p + "_Abbild.img"), FileMode.Open, FileAccess.Read, FileShare.Read, 4096);
        byte[] b = new byte[512]; Read(0, b, 0, 512); if (Encoding.ASCII.GetString(b, 3, 4) != "NTFS") throw new Exception("Kein NTFS");
        cl = b[13] * BitConverter.ToUInt16(b, 11); rs = (sbyte)b[64] < 0 ? 1 << -(sbyte)b[64] : (int)(b[64] * cl);
        byte[] m = new byte[rs]; Read(BitConverter.ToInt64(b, 48) * cl, m, 0, rs); Rec r0 = Parse(m, 0); if (r0 == null || r0.Data.Count == 0) throw new Exception("MFT nicht lesbar"); if (r0.HasList) Console.WriteLine("Hinweis: MFT selbst hat Erweiterungssaetze");
        long size = r0.Data[0].Real; var list = new List<Rec>(); byte[] c = new byte[cl];
        long done = 0; foreach (long[] x in r0.Data[0].Runs) { int step = (int)Math.Max(cl, rs); byte[] d = new byte[step]; for (long o = 0; o < x[1] * cl && done < size; o += step) { Read(x[0] * cl + o, d, 0, step); if (Missing(x[0] * cl + o, step) > 0) mftFehlt += step / rs; for (int k = 0; k + rs <= step && done < size; k += rs, done += rs) { Rec q = null; try { q = Parse(d, k); } catch (IOException) { badRecs++; } list.Add(q); } } }
        if (done < size) mftFehlt += (size - done) / rs;
        recs = list.ToArray();
        // Erweiterungssaetze den Hauptsaetzen zuordnen
        foreach (Rec r in recs) if (r != null && r.Base != 0 && r.Base < recs.Length && recs[r.Base] != null && recs[r.Base].Used == r.Used) { Rec h = recs[r.Base]; h.Data.AddRange(r.Data); h.Ads += r.Ads; if (r.Name != null && r.Ns < h.Ns) { h.Name = r.Name; h.Ns = r.Ns; h.Parent = r.Parent; h.PSeq = r.PSeq; } }
    }
    bool del = false; System.Collections.BitArray claimed;
    // Belegungskarte: diese Cluster gehoeren heute vorhandenen Dateien
    void LoadBitmap() {
        claimed = new System.Collections.BitArray((int)(img.Length / cl) + 8); byte[] d = new byte[1 << 20]; long at = 0;
        foreach (Seg g in recs[6].Data) foreach (long[] x in g.Runs) for (long o = 0; o < x[1] * cl; o += d.Length) { int n = (int)Math.Min(d.Length, x[1] * cl - o); Read(x[0] * cl + o, d, 0, n); bmFehlt += Missing(x[0] * cl + o, n); for (int i = 0; i < n; i++, at += 8) if (d[i] != 0) for (int k = 0; k < 8; k++) if ((d[i] >> k & 1) != 0 && at + k < claimed.Length) claimed[(int)(at + k)] = true; }
    }
    // Zaehlt ueberschriebene Cluster und beansprucht den Rest (neueste Datei zuerst)
    long Claim(Rec r) { long bad = 0; foreach (Seg g in r.Data) if (g.Runs != null) foreach (long[] x in g.Runs) if (x[0] >= 0) for (long c = x[0]; c < x[0] + x[1]; c++) { if (c >= claimed.Length || claimed[(int)c]) bad++; else claimed[(int)c] = true; } return bad * cl; }
    // NTFS-Kompression (LZNT1), Einheiten zu 16 Clustern
    static int Lz(byte[] s, int n, byte[] d) {
        int i = 0, o = 0;
        while (i + 2 <= n && o < d.Length) {
            int h = s[i] | s[i + 1] << 8; if (h == 0) break; i += 2; int end = Math.Min(n, i + (h & 0xFFF) + 1), st = o;
            if ((h & 0x8000) == 0) { int l = Math.Min(end - i, d.Length - o); Array.Copy(s, i, d, o, l); o += l; }
            else while (i < end && o < d.Length) { int t = s[i++]; for (int k = 0; k < 8 && i < end && o < d.Length; k++) {
                if ((t >> k & 1) == 0) { d[o++] = s[i++]; continue; } if (i + 2 > end) { i = end; break; }
                int w = s[i] | s[i + 1] << 8; i += 2; int sh = 12, q = o - st - 1; while (q >= 16) { q >>= 1; sh--; }
                int len = (w & ((1 << sh) - 1)) + 3, back = (w >> sh) + 1; if (o - back < st) throw new IOException("Kompression defekt"); for (; len > 0 && o < d.Length; len--, o++) d[o] = d[o - back]; } }
            i = end; o = Math.Min(d.Length, st + 4096);
        }
        return o;
    }
    void WriteComp(FileStream o, List<long[]> runs, long real) {
        int cu = (int)(16 * cl); byte[] s = new byte[cu], d = new byte[cu]; int have = 0, phys = 0; long at = 0;
        foreach (long[] x in runs) for (long c = 0; c < x[1]; c++) {
            if (x[0] >= 0) { Read((x[0] + c) * cl, s, phys, (int)cl); phys += (int)cl; }
            if (++have == 16) { if (at < real) { int n = (int)Math.Min(cu, real - at); if (phys == cu) { o.Position = at; o.Write(s, 0, n); } else if (phys > 0) { Array.Clear(d, 0, cu); Lz(s, phys, d); o.Position = at; o.Write(d, 0, n); } } at += cu; have = 0; phys = 0; }
        }
        if (have > 0 && at < real) { int n = (int)Math.Min(have * cl, real - at); if (phys < have * cl) { Array.Clear(d, 0, cu); Lz(s, phys, d); o.Position = at; o.Write(d, 0, n); } else { o.Position = at; o.Write(s, 0, n); } }
    }
    string DelPath(long i) {
        string s = recs[i].Name; Rec k = recs[i];
        for (int d = 0; d < 200; d++) { long p = k.Parent; if (p == 5) return s; Rec r = p < recs.Length ? recs[p] : null;
            if (r == null || r.Name == null || !r.Dir || !(r.Used ? r.Seq == k.PSeq : r.Seq == ((k.PSeq + 1) & 0xFFFF))) return "_Ordner unbekannt\\" + p + "\\" + s; s = r.Name + "\\" + s; k = r; }
        return "_Ordner unbekannt\\" + s;
    }
    string PathOf(long i) {
        if (del) return DelPath(i);
        string s = ""; for (int d = 0; d < 200; d++) { if (i == 5) return s; Rec r = i < recs.Length ? recs[i] : null; if (r == null || !r.Used || r.Name == null) return "_Ordner unbekannt\\" + i + "\\" + s; s = s == "" ? r.Name : r.Name + "\\" + s; i = r.Parent; } return "_Ordner unbekannt\\" + s;
    }
    static void MkDir(string p) {
        if (GetFileAttributesEx(@"\\?\" + p, 0, new byte[36])) return; int k = p.LastIndexOf('\\'); if (k > 2) MkDir(p.Substring(0, k));
        if (!CreateDirectory(@"\\?\" + p, IntPtr.Zero) && Marshal.GetLastWin32Error() != 183) throw Err(p);
    }
    static long SizeOf(string p) { byte[] a = new byte[36]; if (!GetFileAttributesEx(@"\\?\" + p, 0, a)) return -1; return ((long)BitConverter.ToUInt32(a, 28) << 32) | BitConverter.ToUInt32(a, 32); }
    public void Go(string dir, string p, string ziel, bool nurListe, bool geloescht, string muster) {
        Load(dir, p); del = geloescht; var over = new Dictionary<long, long>(); var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase); int weg = 0, offen = 0, teil = 0, leerN = 0; long wegB = 0, teilB = 0; Regex rx = muster == "" ? null : new Regex(muster, RegexOptions.IgnoreCase);
        int files = 0, dirs = 0, comp = 0, enc = 0, rep = 0, ads = 0, bad = 0, fail = 0, skipped = 0, noData = 0; long bytes = 0, miss = 0, total = 0, last = 0; var prob = new StringBuilder("Datei;Bytes;davon nicht sicher gelesen;Hinweis\r\n"); var t0 = DateTime.Now;
        // Merkliste: Wie viel fehlte einer Datei beim Speichern? Letzter Eintrag gilt.
        string merk = ziel + "_Luecken.txt"; var luecken = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); int repariert = 0;
        if (!nurListe && File.Exists(merk)) foreach (string z in File.ReadAllLines(merk)) { int k = z.IndexOf('\t'); if (k > 0) luecken[z.Substring(k + 1)] = z.Substring(0, k); }
        var todo = new List<long>();
        for (long i = 0; i < recs.Length; i++) { Rec r = recs[i]; if (r == null || r.Used == geloescht || r.Base != 0 || i < 24 || r.Name == null) continue; string q = PathOf(i); if (q.StartsWith("$Extend")) continue; if (rx != null && !rx.IsMatch(q)) continue;
            if (r.Dir) { dirs++; if (!nurListe && !del) MkDir(ziel + "\\" + q); continue; } todo.Add(i); foreach (Seg g in r.Data) if (g.Vcn == 0) total += g.Real; }
        if (del) { LoadBitmap(); todo.Sort((x, y) => recs[y].M2.CompareTo(recs[x].M2)); foreach (long i in todo) over[i] = Claim(recs[i]); }
        // In Reihenfolge der Lage auf der Platte lesen
        todo.Sort((x, y) => First(x).CompareTo(First(y)));
        byte[] buf = new byte[32 << 20]; if (!nurListe) MkDir(ziel); SetThreadExecutionState(0x80000001);
        foreach (long i in todo) {
            spur = 17; Rec r = recs[i]; string q = PathOf(i), hin = ""; files++; if (r.Ads > 0) ads++; if (r.Reparse) { rep++; hin += "Verknuepfung/Sonderdatei "; }
            r.Data.Sort((x, y) => x.Vcn.CompareTo(y.Vcn)); long real = r.Data.Count > 0 ? r.Data[0].Real : 0, m = 0;
            if (r.Data.Count == 0) { noData++; hin += "kein Inhalt verzeichnet "; }
            else if (r.Data[0].Vcn != 0) hin += "Dateianfang fehlt im Verzeichnis ";
            int f = r.Data.Count > 0 ? r.Data[0].Flags : 0; if ((f & 0x4000) != 0) { enc++; hin += "verschluesselt "; } bool kz = (f & 0xFF) != 0; if (kz) comp++;
            // Laeufe zusammenhaengend? Fehlende Teile (Erweiterungssatz verloren) erkennen
            long vcn = 0; var runs = new List<long[]>(); foreach (Seg g in r.Data) if (g.Runs != null) { if (g.Vcn != vcn) { hin += "Luecke in der Laufliste "; if (g.Vcn > vcn) runs.Add(new long[] { -2, g.Vcn - vcn }); else continue; } foreach (long[] x in g.Runs) runs.Add(x); vcn = g.Vcn; foreach (long[] x in g.Runs) vcn += x[1]; }
            bool resident = r.Data.Count > 0 && r.Data[0].Res != null; if (!resident && vcn * cl < real) hin += "Laufliste zu kurz ";
            if (!resident) { long o = 0; foreach (long[] x in runs) { long l = Math.Min(x[1] * cl, r.Data[0].Init - o); if (l <= 0) break; if (x[0] >= 0) { m += Missing(x[0] * cl, l); Spur(x[0] * cl, l); } else if (x[0] == -2) m += l; o += l; } }
            string wurzel = ziel;
            if (del) {
                if (real == 0) { leerN++; continue; }
                long ov = over[i], phy = 0; foreach (Seg g in r.Data) if (g.Runs != null) foreach (long[] x in g.Runs) if (x[0] >= 0) phy += x[1] * cl;
                if (!resident && phy > 0 && ov >= phy) { weg++; wegB += real; prob.Append(q.Replace(';', ',') + ";" + real + ";" + real + ";vollstaendig ueberschrieben, nicht gespeichert\r\n"); continue; }
                if (m >= real) { offen++; prob.Append(q.Replace(';', ',') + ";" + real + ";" + m + ";nichts davon gelesen, nicht gespeichert\r\n"); continue; }
                if (ov > 0) { hin += "teilweise ueberschrieben (" + ov + " Bytes) "; teil++; teilB += real; }
                if (m > 0) { hin += "mit Luecken gespeichert "; wurzel = ziel + " (mit Luecken)"; }
                if (ov > 0 || hin.Contains("Lauf")) wurzel = ziel + " (beschaedigt)";
            }
            {
                if (!names.Add(wurzel + "\\" + q)) q += " (Eintrag " + i + ")" + Path.GetExtension(recs[i].Name);
            }
            if (!nurListe) {
                string dst = wurzel + "\\" + q;
                string lk = i + dst.Substring(ziel.Length), alt, jetzt = m > 0 || hin.Contains("Lauf") || hin.Contains("Dateianfang") || hin.Contains("kein Inhalt") ? m + ":" + real + ":" + spur.ToString("x") : "ok"; bool besser = luecken.TryGetValue(lk, out alt) && jetzt != alt;
                if (jetzt != "ok" && alt == null) { luecken[lk] = jetzt; File.AppendAllText(merk, jetzt + "\t" + lk + "\r\n", new UTF8Encoding(false)); }
                if (SizeOf(dst) == real && !kz && !besser) skipped++;
                else try {
                    int k = dst.LastIndexOf('\\'); MkDir(dst.Substring(0, k)); string tmp = dst + ".teil";
                    using (SafeFileHandle h = CreateFile(@"\\?\" + tmp, 0xC0000000u, 0, IntPtr.Zero, 2, 0x80, IntPtr.Zero)) {
                        if (h.IsInvalid) throw Err(q);
                        using (var o = new FileStream(h, FileAccess.ReadWrite, 4096)) {
                            o.SetLength(real);
                            if (resident) o.Write(r.Data[0].Res, 0, r.Data[0].Res.Length);
                            else if (kz) WriteComp(o, runs, real);
                            else if (r.Data.Count > 0) { long at = 0, init = r.Data[0].Init; foreach (long[] x in runs) { long l = Math.Min(x[1] * cl, init - at); if (l <= 0) break; if (x[0] >= 0) { for (long w = 0; w < l; ) { int n = (int)Math.Min(buf.Length, l - w); Read(x[0] * cl + w, buf, 0, n); o.Position = at + w; o.Write(buf, 0, n); w += n; if ((DateTime.Now.Ticks - last) > 100000000) { last = DateTime.Now.Ticks; Stat(ziel, p, files, todo.Count, bytes + at + w, total, t0, "LAEUFT"); } } } at += l; } }
                            o.Flush(); long c = r.C, a = r.M, wr = r.M; if (c > 0 && wr > 0) SetFileTime(h, ref c, ref a, ref wr);
                        }
                    }
                    if (!MoveFileEx(@"\\?\" + tmp, @"\\?\" + dst, kz || besser ? 1u : 0u)) throw Err(q);
                    if (besser) { luecken[lk] = jetzt; File.AppendAllText(merk, jetzt + "\t" + lk + "\r\n", new UTF8Encoding(false)); repariert++; }
                } catch (Exception e) { fail++; hin += "FEHLER: " + e.Message.Replace(';', ',') + " "; if (new DriveInfo(ziel.Substring(0, 1)).AvailableFreeSpace < 5368709120L) throw new Exception("Ziel fast voll"); }
            }
            bytes += real; miss += m; if (m > 0) bad++; if (m > 0 || hin != "") prob.Append(q.Replace(';', ',') + ";" + real + ";" + m + ";" + hin.Trim() + "\r\n");
        }
        string s = string.Format("{0}: {1} Dateien, {2} Ordner, {3:N2} GB. Mit unlesbaren Stellen: {4} Dateien ({5:N2} MB). Komprimiert {6}, verschluesselt {7}, Sonderdateien {8}, ohne Inhalt {9}, mit Zusatzdaten {10}, defekte Verzeichniseintraege {11}, schon vorhanden {12}, Schreibfehler {13}", p, files, dirs, bytes / 1073741824.0, bad, miss / 1048576.0, comp, enc, rep, noData, ads, badRecs, skipped, fail);
        if (repariert > 0) s += ". Nach dem Nachlesen verbessert: " + repariert;
        if (mftFehlt > 0) s += ". ACHTUNG: rund " + mftFehlt + " Verzeichniseintraege nicht lesbar, Dateien koennen ohne weiteren Hinweis fehlen";
        if (bmFehlt > 0) s += ". ACHTUNG: Belegungskarte unvollstaendig, geloeschte Dateien koennen fremden Inhalt haben";
        if (del) { s += string.Format(". Geloeschte: gespeichert {0}, davon teilweise ueberschrieben {1} ({2:N1} GB); vollstaendig ueberschrieben {3} ({4:N1} GB); ohne Inhalt {5}", files - weg - leerN - offen, teil, teilB / 1073741824.0, weg, wegB / 1073741824.0, leerN);
            // Was bleibt namenlos? 64-KB-Bloecke mit Daten, die weder vorhandenen noch geloeschten Dateien gehoeren: Karte fuer die Suche nach Dateianfaengen
            int q = (int)(Chunk / cl); byte[] rest = new byte[map.Length]; long rn = 0; for (int c = 0; c < map.Length; c++) { bool frei = false; for (int k = 0; k < q && !frei; k++) if ((long)c * q + k < claimed.Length && !claimed[c * q + k]) frei = true; if (frei && (map[c] == 1 || map[c] == 4)) { rest[c] = 1; rn++; } } if (muster == "") File.WriteAllBytes(Path.Combine(dir, p + "_RestKarte.bin"), rest); s += string.Format("; ganz ungelesen " + offen + "; ohne Namen verbleibend (inkl. leerer Stellen): {0:N1} GB", rn / 16384.0); }
        Console.WriteLine(s); if (nurListe) Console.WriteLine(prob.Length > 3000 ? prob.ToString(0, 3000) + "..." : prob.ToString());
        else { File.WriteAllText(ziel + "_Probleme.csv", prob.ToString(), new UTF8Encoding(true)); File.WriteAllText(ziel + "_Status.txt", DateTime.Now + "\r\nFERTIG\r\n" + s + "\r\n", new UTF8Encoding(true)); }
        img.Dispose(); SetThreadExecutionState(0x80000000);
    }
    long First(long i) { foreach (Seg g in recs[i].Data) if (g.Vcn == 0 && g.Runs != null) foreach (long[] x in g.Runs) if (x[0] >= 0) return x[0]; return -1; }
    static void Stat(string ziel, string p, int f, int n, long b, long t, DateTime t0, string x) { double s = Math.Max(1, (DateTime.Now - t0).TotalSeconds); try { File.WriteAllText(ziel + "_Status.txt", string.Format("{0}\r\n{1}\r\n{2}: Datei {3} von {4}, {5:N1} von {6:N1} GB ({7:N1} %), im Schnitt {8:N1} MB/s\r\n", DateTime.Now, x, p, f, n, b / 1073741824.0, t / 1073741824.0, 100.0 * b / Math.Max(1, t), b / 1048576.0 / s), new UTF8Encoding(true)); } catch (IOException) { } }
}
'@
$kopf = New-Object byte[] 512; $f = [IO.File]::Open((Join-Path $Abbildordner "P${Partition}_Abbild.img"), 'Open', 'Read', 'ReadWrite'); try { [void]$f.Read($kopf, 0, 512) } finally { $f.Dispose() }
$art = [Text.Encoding]::ASCII.GetString($kopf, 3, 8)
if ($art -notlike 'NTFS*') {
    $k = [IO.File]::Open((Join-Path $Abbildordner "P${Partition}_Karte.bin"), 'Open', 'Read', 'ReadWrite'); try { $z0 = $k.ReadByte() } finally { $k.Dispose() }
    if ($z0 -ne 1) { "ANFANG NICHT GELESEN: Der Anfang der Partition ist nicht vollstaendig gesichert, deshalb laesst sich das Dateisystem nicht erkennen. Erst mit platte-sichern.ps1 nachlesen (Auftrag ${Partition}:Verzeichnis, dann ${Partition}:Grob und ${Partition}:Fein). Sonst gehen Namen und Ordner unnoetig verloren." }
    elseif ($art -eq '-FVE-FS-') { 'BITLOCKER: Die Partition ist verschluesselt. Dieses Programm kann sie nicht lesen, das Abbild aber aufheben.' }
    else { "KEIN NTFS am Anfang des Abbilds. Das ist kein Absturz: Nach einer Formatierung, bei FAT/exFAT normal. Weiter mit altdaten-suchen.ps1, dann altdateien-herausholen.ps1." }
    exit 1
}
(New-Object Holer).Go($Abbildordner, "P$Partition", $Ziel, [bool]$NurListe, [bool]$Geloescht, $Muster)
