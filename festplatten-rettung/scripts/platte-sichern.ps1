# Sichert Partitionen einer defekten Platte als fortsetzbares Abbild. Oeffnet die Platte nur mit Leserecht. Braucht Administratorrechte.
#   -Modell   Name der DEFEKTEN Platte wie in platten-anzeigen.ps1 oder ein eindeutiger Teil davon (Leerzeichen sind egal)
#   -Ziel     Ordner auf einer anderen, gesunden NTFS-Platte
#   -Auftrag  Schritte "Partition:Modus" in Reihenfolge, z. B. 1:Verzeichnis,1:Belegt,1:Stichprobe,1:3.5-560,2:Fein
#             Partition 1 = vorderste, 0 = ganze Platte. Modi: Verzeichnis, Belegt (beide nur NTFS), Stichprobe (1 MB je GB),
#             Dicht (1 MB je 128 MB), Grob, Fein (alles) oder ein Bereich in GB.
#   -Ruhigstellen  setzt die Platte in Windows auf offline + schreibgeschuetzt (auf der Platte wird nichts geschrieben)
# Anhalten: Datei P<Nr>_STOPP.txt im Zielordner anlegen. Fortsetzen: gleicher Aufruf. -Test* nur zum Testen.
param([string]$Modell = '', [Parameter(Mandatory)][string]$Ziel, [Parameter(Mandatory)][string[]]$Auftrag, [switch]$Ruhigstellen, [switch]$VonHinten, [double]$GeduldMinuten = 20, [double]$StichprobeAbGB = 0, [int]$WarteMinuten = 720,
    [string]$TestQuelle, [long[]]$TestDefekt = @(), [long]$TestAusfall = -1)
$ErrorActionPreference = 'Stop'
# "powershell -File" uebergibt Listen als einen Text
$schritte = foreach ($a in ($Auftrag -split ',')) {
    $a = $a.Trim(); if (-not $a) { continue }
    if ($a -match '^(\d+):([0-9.]+)-([0-9.]+)$') {
        $ci = [Globalization.CultureInfo]::InvariantCulture; $von = [long]([double]::Parse($Matches[2], $ci) * 1GB); $bis = [long]([double]::Parse($Matches[3], $ci) * 1GB)
        if ($bis -le $von) { throw "Unbekannter Auftrag: $a" }
        [pscustomobject]@{ Text = $a; Nr = [int]$Matches[1]; Modus = 'Bereich'; Von = $von; Bis = $bis }
    } elseif ($a -match '^(\d+):(Verzeichnis|Stichprobe|Dicht|Belegt|Grob|Fein)$') { [pscustomobject]@{ Text = $a; Nr = [int]$Matches[1]; Modus = $Matches[2]; Von = 0; Bis = 0 } }
    else { throw "Unbekannter Auftrag: $a" }
}
if (-not $TestQuelle) {
    if (($Modell -replace '\s').Length -lt 3) { throw 'Bitte -Modell der defekten Platte angeben (mindestens 3 Zeichen).' }
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')) { throw 'Bitte als Administrator starten.' }
}
$Ziel = [IO.Path]::GetFullPath($Ziel)
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public class Imager {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string n, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool ReadFile(SafeFileHandle h, IntPtr buf, uint len, out uint got, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFilePointerEx(SafeFileHandle h, long off, IntPtr np, uint method);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr size, uint type, uint prot);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr i, uint il, IntPtr o, uint ol, out uint ret, IntPtr ov);
    [DllImport("kernel32.dll")]
    static extern uint SetThreadExecutionState(uint f);

    // Zustand je 64-KB-Block: 0 offen, 1 gesichert, 2 Fehler (grob), 3 Fehler (64 KB), 4 teilweise/defekt, 5/6 uebersprungen (vorwaerts/rueckwaerts)
    const int Chunk = 65536, Sector = 4096, Run = 16;
    SafeFileHandle src; IntPtr ubuf; byte[] buf = new byte[Chunk * Run];
    FileStream img; byte[] map; int n;
    public long Base, Size; public string Dir; public long[] TestBad = new long[0];
    public int Parts;
    string pass = ""; long errors = 0, badSectors = 0; int lastErr = 0;
    long goodBytes = 0, startGood = 0; Stopwatch sw = Stopwatch.StartNew(); double lastSave = 0, lastStat = 0;
    class Ende : Exception { public Ende(string m) : base(m) { } }
    class Weg : Exception { }
    public long TestKill = -1, Gained = 0; public int Boost = 0, Which = 0; public string Pre = "P1_"; public int SektorGroesse = 512, SampleStart = 0; public double Geduld = 1200; bool zaeh = false; double zaehSeit = 0; long zaehGut = 0; public bool DirOnly = false, Sample = false, ForwardFirst = false, UsedOnly = false; bool[] want = null; string wantName = "Belegte Daten"; public long FromByte = 0, ToByte = 0; public int SampleStep = 16384; bool killed = false;

    // Name direkt vom Geraet (IOCTL_STORAGE_QUERY_PROPERTY): Hersteller und Produkt. USB-Adapter teilen den Namen oft mittendrin.
    public static string Model(string path) {
        using (SafeFileHandle h = CreateFile(path, 0u, 3u, IntPtr.Zero, 3u, 0u, IntPtr.Zero)) {
            if (h.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            IntPtr p = Marshal.AllocHGlobal(1024);
            try {
                for (int i = 0; i < 1024; i++) Marshal.WriteByte(p, i, 0);
                uint r; if (!DeviceIoControl(h, 0x2D1400, p, 12, p, 1023, out r, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                string t = ""; foreach (int f in new int[] { 12, 16 }) { int o = Marshal.ReadInt32(p, f); if (o > 0 && o < 1000) t += " " + Marshal.PtrToStringAnsi(IntPtr.Add(p, o)); } return t.Trim();
            } finally { Marshal.FreeHGlobal(p); }
        }
    }
    public static bool Passt(string name, string modell) { string a = System.Text.RegularExpressions.Regex.Replace(name, @"\s", ""), b = System.Text.RegularExpressions.Regex.Replace(modell, @"\s", ""); return b.Length >= 3 && a.IndexOf(b, StringComparison.OrdinalIgnoreCase) >= 0; }
    // Setzt die Platte in Windows auf "offline" und "schreibgeschuetzt", damit Windows sie nicht mehr einbindet.
    // Das ist eine Einstellung in Windows, auf der Platte selbst wird nichts geschrieben.
    public static void Quiet(string path, string modell) {
        if (!Passt(Model(path), modell)) throw new Exception("Falsche Platte: " + Model(path));
        using (SafeFileHandle h = CreateFile(path, 0xC0000000u, 3u, IntPtr.Zero, 3u, 0u, IntPtr.Zero)) {
            if (h.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            IntPtr p = Marshal.AllocHGlobal(40);
            try {
                for (int i = 0; i < 40; i++) Marshal.WriteByte(p, i, 0);
                Marshal.WriteInt32(p, 0, 40); Marshal.WriteByte(p, 4, 1); Marshal.WriteInt64(p, 8, 3); Marshal.WriteInt64(p, 16, 3);
                uint r; if (!DeviceIoControl(h, 0x7C0F4, p, 40, IntPtr.Zero, 0, out r, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                DeviceIoControl(h, 0x70140, IntPtr.Zero, 0, IntPtr.Zero, 0, out r, IntPtr.Zero);
            } finally { Marshal.FreeHGlobal(p); }
        }
    }
    public void Open(string path) {
        // GENERIC_READ, FILE_SHARE_READ|WRITE, OPEN_EXISTING, NO_BUFFERING
        src = CreateFile(path, 0x80000000u, 3u, IntPtr.Zero, 3u, 0x20000000u, IntPtr.Zero);
        if (src.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        ubuf = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)(Chunk * Run), 0x3000, 4);
        if (ubuf == IntPtr.Zero) throw new OutOfMemoryException();
    }
    int Raw(long abs, int len) {
        uint got;
        if (!SetFilePointerEx(src, abs, IntPtr.Zero, 0)) return Marshal.GetLastWin32Error();
        if (!ReadFile(src, ubuf, (uint)len, out got, IntPtr.Zero)) return Marshal.GetLastWin32Error();
        if (got != len) return 38;
        Marshal.Copy(ubuf, buf, 0, len);
        return 0;
    }
    int ReadAt(long rel, int len) {
        for (int i = 0; i + 1 < TestBad.Length; i += 2)
            if (rel < TestBad[i] + TestBad[i + 1] && rel + len > TestBad[i]) { errors++; lastErr = 23; return 23; }
        if (TestKill >= rel && TestKill < rel + len) { errors++; lastErr = 1117; killed = true; TestKill = -1; return 1117; }
        int e = Raw(Base + rel, len);
        if (e != 0) { errors++; lastErr = e; }
        return e;
    }
    // Partitionen aus GPT oder MBR (Start, Laenge in Bytes), nach Lage sortiert
    public List<long[]> Partitions() {
        int e = Raw(0, 65536); if (e != 0) throw new Exception("Partitionstabelle nicht lesbar, Windows-Fehler " + e);
        var all = new List<long[]>(); int g = 0;
        foreach (int s in new int[] { 512, 4096 }) if (g == 0 && System.Text.Encoding.ASCII.GetString(buf, s, 8) == "EFI PART") g = s;
        if (g > 0) {
            long tab = BitConverter.ToInt64(buf, g + 72) * g; int cnt = BitConverter.ToInt32(buf, g + 80), es = BitConverter.ToInt32(buf, g + 84);
            if (es < 128) throw new Exception("GPT beschaedigt");
            for (int i = 0; i < cnt; i++) {
                long o = tab + (long)i * es; if (o < 0 || o + es > 65536) break;
                bool used = false; for (int k = 0; k < 16; k++) if (buf[o + k] != 0) used = true; if (!used) continue;
                long f = BitConverter.ToInt64(buf, (int)o + 32), l = BitConverter.ToInt64(buf, (int)o + 40); all.Add(new long[] { f * g, (l - f + 1) * g });
            }
        } else {
            if (buf[510] != 0x55 || buf[511] != 0xAA) throw new Exception("Weder GPT noch MBR gefunden. Ganze Platte mit Partition 0 sichern.");
            long ext = 0; var tabelle = new byte[64]; Array.Copy(buf, 446, tabelle, 0, 64);
            for (int i = 0; i < 4; i++) { byte t = tabelle[i * 16 + 4]; long f = BitConverter.ToUInt32(tabelle, i * 16 + 8), l = BitConverter.ToUInt32(tabelle, i * 16 + 12); if (t == 0 || l == 0) continue; if (t == 5 || t == 15) { ext = f; continue; } all.Add(new long[] { f * SektorGroesse, l * SektorGroesse }); }
            // Logische Laufwerke in der erweiterten Partition
            long next = ext; for (int n0 = 0; next > 0 && n0 < 64; n0++) {
                long at = next * SektorGroesse, al = at / 4096 * 4096; if (Raw(al, 8192) != 0) break; int o = (int)(at - al); if (buf[o + 510] != 0x55 || buf[o + 511] != 0xAA) break;
                long f = BitConverter.ToUInt32(buf, o + 454), l = BitConverter.ToUInt32(buf, o + 458); if (buf[o + 450] != 0 && l > 0) all.Add(new long[] { (next + f) * SektorGroesse, l * SektorGroesse });
                long w = BitConverter.ToUInt32(buf, o + 470); next = buf[o + 466] != 0 && w > 0 ? ext + w : 0;
            }
        }
        all.Sort((x, y) => x[0].CompareTo(y[0])); Parts = all.Count; return all;
    }
    // Which: 0 = ganze Platte, 1 = vorderste Partition, 2 = naechste ...
    public void FindPartition(long diskSize) {
        if (Which == 0) { Base = 0; Size = diskSize / 4096 * 4096; return; }
        var all = Partitions(); if (all.Count < Which) throw new Exception("Partition " + Which + " nicht gefunden, vorhanden: " + all.Count);
        Base = all[Which - 1][0]; Size = all[Which - 1][1]; if (Base % 4096 != 0) throw new Exception("Partition beginnt nicht an einer 4-KB-Grenze. Ganze Platte mit Partition 0 sichern.");
        if (Base + Size > diskSize) throw new Exception("Partition reicht ueber das Ende der Platte hinaus");
    }
    int Len(int i, int k) { return (int)Math.Min((long)k * Chunk, Size - (long)i * Chunk); }
    void Save() {
        img.Flush(true);
        string m = Path.Combine(Dir, Pre + "Karte.bin"), t = m + ".neu";
        File.WriteAllBytes(t, map);
        if (File.Exists(m)) File.Replace(t, m, null); else File.Move(t, m);
        lastSave = sw.Elapsed.TotalSeconds;
    }
    public void Status(string extra) {
        long[] c = new long[7]; foreach (byte b in map) c[b]++;
        double s = Math.Max(1, sw.Elapsed.TotalSeconds), g = 1073741824.0;
        string t = DateTime.Now + "\r\nPhase: " + pass
            + string.Format("\r\nGesichert: {0:N2} von {1:N2} GB ({2:N1} %)", c[1] * (double)Chunk / g, Size / g, 100.0 * c[1] / n)
            + string.Format("\r\nOffen: {0:N2} GB, Fehlerbereiche: {1:N3} GB, teilweise/defekt: {2:N3} GB", (c[0] + c[5] + c[6]) * (double)Chunk / g, (c[2] + c[3]) * (double)Chunk / g, c[4] * (double)Chunk / g)
            + string.Format("\r\nTempo im Schnitt: {0:N1} MB/s, Lesefehler: {1}, defekte 4-KB-Sektoren in diesem Lauf: {2}, letzter Fehlercode: {3}", (goodBytes - startGood) / s / 1048576, errors, badSectors, lastErr)
            + "\r\n" + extra + "\r\n";
        if (want != null) { long g1 = 0; for (int i = 0; i < n; i++) if (want[i] && map[i] == 1) g1++; t = string.Format(wantName + ": {0:N2} von {1:N2} GB gesichert ({2:N2} %)\r\n", g1 / 16384.0, wanted / 16384.0, 100.0 * g1 / Math.Max(1, wanted)) + t; }
        try { File.WriteAllText(Path.Combine(Dir, Pre + "Status.txt"), t, System.Text.Encoding.UTF8); } catch (IOException) { }
        lastStat = sw.Elapsed.TotalSeconds;
    }
    void Tick() {
        double s = sw.Elapsed.TotalSeconds;
        if (s - lastSave > 30) {
            Save();
            if (new DriveInfo(Path.GetPathRoot(Dir)).AvailableFreeSpace < 5368709120L) throw new Ende("ANGEHALTEN: Ziel fast voll");
        }
        if (s - lastStat > 10) Status("LAEUFT");
        // Kaum noch Fortschritt an den Reststellen: aufhoeren, damit andere Auftraege drankommen und die Platte geschont wird
        if (zaeh && s - zaehSeit > Geduld) { if (goodBytes - zaehGut < 20971520) throw new Ende("ANGEHALTEN: Reststellen zu langsam, spaeter fortsetzen"); zaehSeit = s; zaehGut = goodBytes; }
        if (File.Exists(Path.Combine(Dir, Pre + "STOPP.txt"))) throw new Ende("ANGEHALTEN: Stopp-Datei gefunden");
    }
    // Nach jedem Fehler: Ist die Platte ueberhaupt noch da? Sonst nichts als defekt markieren.
    void Probe() {
        if (killed) { killed = false; throw new Weg(); }
        for (int t = 0; t < 3; t++) {
            if (Raw(0, 4096) == 0) return;
            System.Threading.Thread.Sleep(5000);
        }
        throw new Weg();
    }
    void Write(long rel, int len) {
        // Reine Nullen nicht schreiben: Das Abbild ist dort ohnehin leer (spart Platz)
        bool leer = true; for (int i = 0; i < len; i++) if (buf[i] != 0) { leer = false; break; }
        if (!leer) { img.Position = rel; img.Write(buf, 0, len); }
        goodBytes += len; Gained += len; }
    void Mark(int i, int k, byte v) { for (int j = 0; j < k; j++) map[i + j] = v; }

    // Zu lesende Bloecke: Modus 0 nur offene, Modus 1 auch vorwaerts uebersprungene, Modus 2 alle uebersprungenen, Modus 3 auch rueckwaerts uebersprungene.
    static bool Todo(byte v, int mode) { return v == 0 || ((mode == 1 || mode == 2) && v == 5) || (mode >= 2 && v == 6); }
    // Nach Fehlern wird ein wachsender Bogen gemacht; erst nach 64 MB ohne Fehler wird er wieder klein.
    void Scan(int from, int to, bool back, int mode, int startSkip, int maxSkip) {
        int i = back ? to - 1 : from, skip = startSkip, okRun = 0; byte sm = (byte)(back ? 6 : 5);
        while (back ? i >= from : i < to) {
            if (!Ok(i, mode)) { i += back ? -1 : 1; continue; }
            int k = 1;
            while (k < Run && (back ? i - k >= from : i + k < to) && Ok(back ? i - k : i + k, mode)) k++;
            int a = back ? i - k + 1 : i, len = Len(a, k); double t0 = sw.Elapsed.TotalSeconds;
            int e = ReadAt((long)a * Chunk, len);
            bool slow = sw.Elapsed.TotalSeconds - t0 > 3;
            i = back ? a - 1 : a + k;
            if (e == 0) { Write((long)a * Chunk, len); Mark(a, k, 1); okRun += k; if (okRun >= 1024) skip = startSkip; }
            else Mark(a, k, 2);
            if (e != 0 || slow) {
                okRun = 0;
                if (maxSkip > 0) {
                    for (int j = 0; j < skip && (back ? i >= from : i < to); j++) { if (Ok(i, mode)) map[i] = sm; i += back ? -1 : 1; }
                    skip = Math.Min(skip * 2, maxSkip);
                }
                if (e != 0) Probe();
            }
            Tick();
        }
    }
    // Position des NTFS-Inhaltsverzeichnisses (MFT) aus dem Bootsektor im Abbild
    int MftChunk() {
        byte[] b = new byte[512]; img.Position = 0; if (img.Read(b, 0, 512) != 512) return 0;
        if (System.Text.Encoding.ASCII.GetString(b, 3, 4) != "NTFS") return 0;
        long p = BitConverter.ToInt64(b, 48) * b[13] * BitConverter.ToUInt16(b, 11);
        return p > 0 && p < Size ? (int)(p / Chunk) : 0;
    }
    // Datenbereiche (Byte-Position, Laenge) eines Systemeintrags: 0 = Inhaltsverzeichnis, 6 = Belegungskarte
    long extReal = 0;
    List<long[]> Extents(int rec) {
        extReal = 0; var res = new List<long[]>(); byte[] b = new byte[512]; img.Position = 0; img.Read(b, 0, 512);
        long cl = b[13] * BitConverter.ToUInt16(b, 11), mft = BitConverter.ToInt64(b, 48) * cl;
        int rs = (sbyte)b[64] < 0 ? 1 << -(sbyte)b[64] : (int)(b[64] * cl);
        long off = mft + (long)rec * rs; if (off / Chunk >= n || map[off / Chunk] != 1) return res;
        b = new byte[rs]; img.Position = off; img.Read(b, 0, rs);
        if (b[0] != 'F' || b[1] != 'I' || b[2] != 'L' || b[3] != 'E') return res;
        int uo = BitConverter.ToUInt16(b, 4), uc = BitConverter.ToUInt16(b, 6);
        for (int i = 1; i < uc && i * 512 <= rs && uo + 2 * i + 1 < rs; i++) { b[i * 512 - 2] = b[uo + 2 * i]; b[i * 512 - 1] = b[uo + 2 * i + 1]; }
        int p = BitConverter.ToUInt16(b, 20);
        while (p + 24 < rs) {
            uint t = BitConverter.ToUInt32(b, p); if (t == 0xFFFFFFFF) break;
            int len = BitConverter.ToInt32(b, p + 4); if (len < 24 || p + len > rs) break;
            if (t == 0x80 && b[p + 8] != 0 && b[p + 9] == 0) {
                int q = p + BitConverter.ToUInt16(b, p + 32), end = p + len; long lcn = 0; if (p + 56 <= rs && BitConverter.ToInt64(b, p + 16) == 0) extReal = BitConverter.ToInt64(b, p + 48);
                while (q < end && b[q] != 0) {
                    int l = b[q] & 15, o = b[q] >> 4; q++; if (l == 0 || l > 8 || o == 0 || o > 7 || q + l + o > end) break;
                    long c = 0, d = 0; for (int i = 0; i < l; i++) c |= (long)b[q + i] << (8 * i); q += l;
                    for (int i = 0; i < o; i++) d |= (long)b[q + i] << (8 * i); if ((b[q + o - 1] & 0x80) != 0) d -= 1L << (8 * o); q += o;
                    lcn += d; if (lcn >= 0 && c > 0 && (lcn + c) * cl <= Size) res.Add(new long[] { lcn * cl, c * cl });
                }
            }
            p += len;
        }
        return res;
    }
    bool Ok(int i, int mode) { return Todo(map[i], mode) && (want == null || want[i]); }
    // Belegungskarte auswerten: nur Bloecke mit belegten Clustern lesen
    void LoadUsed() {
        byte[] b = new byte[512]; img.Position = 0; img.Read(b, 0, 512); long cl = b[13] * BitConverter.ToUInt16(b, 11);
        var w = new bool[n]; long pos = 0, need = (Size / cl + 7) / 8; long blocks = 0;
        foreach (long[] x in Extents(6)) {
            for (long o = 0; o < x[1] && pos < need; o += Sector) {
                int l = (int)Math.Min(Sector, Math.Min(x[1] - o, need - pos)); byte[] m = new byte[l];
                bool unklar = map[(x[0] + o) / Chunk] != 1;   // unlesbarer Teil der Karte: alles dort als belegt behandeln
                img.Position = x[0] + o; if (img.Read(m, 0, l) != l) throw new Ende("ANGEHALTEN: Belegungskarte nicht lesbar"); if (unklar) for (int i = 0; i < l; i++) m[i] = 255;
                for (int i = 0; i < l; i++) if (m[i] != 0) for (int k = 0; k < 8; k++) if ((m[i] >> k & 1) != 0) {
                    long a = ((pos + i) * 8 + k) * cl / Chunk, e = (((pos + i) * 8 + k + 1) * cl - 1) / Chunk;
                    for (long c = a; c <= e && c < n; c++) if (!w[c]) { w[c] = true; blocks++; }
                }
                pos += l;
            }
        }
        if (pos < need) throw new Ende("ANGEHALTEN: Belegungskarte nicht gefunden, stattdessen Grob und spaeter Fein nehmen");
        want = w; wanted = blocks;
    }
    long wanted = 0;
    void ReadDir(int m0) {
        if (m0 == 0) throw new Ende("ANGEHALTEN: kein NTFS-Bootsektor lesbar");
        Scan(m0, Math.Min(n, m0 + Run), false, 2, 0, 0);
        foreach (int rec in new int[] { 0, 6 })
            foreach (long[] x in Extents(rec)) Scan((int)(x[0] / Chunk), (int)Math.Min(n, (x[0] + x[1] + Chunk - 1) / Chunk), false, 2, 0, 0);
    }
    // Was fehlt vom Inhaltsverzeichnis und der Belegungskarte? Nicht als "fertig" melden, wenn etwas unlesbar blieb.
    string DirErgebnis() {
        long[] f = new long[7]; long kurz = 0; foreach (int rec in new int[] { 0, 6 }) { var e = Extents(rec); if (e.Count == 0) return rec == 0 ? "VERZEICHNIS NICHT LESBAR: Der Anfang des Inhaltsverzeichnisses fehlt" : "VERZEICHNIS UNVOLLSTAENDIG: Belegungskarte nicht gefunden"; foreach (long[] x in e) for (long c = x[0] / Chunk; c * Chunk < x[0] + x[1] && c < n; c++) if (map[c] != 1) f[rec]++; if (rec == 0) { long da = 0; foreach (long[] x in e) da += x[1]; kurz = Math.Max(0, extReal - da); } }
        string t = ""; if (f[0] > 0) t += f[0] * 64 + " KB der Dateiliste nicht lesbar, Dateien koennen fehlen. "; if (f[6] > 0) t += f[6] * 64 + " KB der Belegungskarte nicht lesbar, Belegt liest dort vorsichtshalber alles. "; if (kurz > 0) t += "Dateiliste stark zerstueckelt, der Rest kommt erst mit Belegt. ";
        return t == "" ? "VERZEICHNIS FERTIG" : "VERZEICHNIS UNVOLLSTAENDIG: " + t.Trim();
    }
    // Ein defekter Sektor soll nicht gleich 1 MB Verzeichnis kosten: Fehlerstellen dort einmal in 64 KB nachlesen
    void DirFein() {
        want = new bool[n]; wanted = 0; wantName = "Verzeichnis"; foreach (int rec in new int[] { 0, 6 }) foreach (long[] x in Extents(rec)) for (long c = x[0] / Chunk; c * Chunk < x[0] + x[1] && c < n; c++) if (!want[c]) { want[c] = true; wanted++; }
        Chunks();
    }
    void Zaeh() { zaeh = true; zaehSeit = sw.Elapsed.TotalSeconds; zaehGut = goodBytes; }
    void Chunks() {
        for (int i = 0; i < n; i++) {
            if (map[i] != 2 || (want != null && !want[i])) continue;
            int len = Len(i, 1);
            if (ReadAt((long)i * Chunk, len) == 0) { Write((long)i * Chunk, len); map[i] = 1; } else { map[i] = 3; Probe(); }
            Tick();
        }
    }
    static int haenger = -1;
    void Sectors() {
        for (int i = 0; i < n; i++) {
            if (map[i] != 3 || (want != null && !want[i])) continue;
            int len = Len(i, 1), bad = 0;
            for (int o = 0; o < len; o += Sector) {
                int l = Math.Min(Sector, len - o); long rel = (long)i * Chunk + o;
                if (ReadAt(rel, l) == 0) Write(rel, l); else bad++;
            }
            // Antwortet die Platte nicht mehr, den Block spaeter noch einmal versuchen. Erst beim zweiten Aufhaenger an derselben Stelle aufgeben.
            if (bad > 0) try { Probe(); } catch (Weg) { if (haenger == i) map[i] = 4; haenger = i; throw; }
            badSectors += bad; map[i] = (byte)(bad == 0 ? 1 : 4);
            Tick();
        }
    }
    public string Go(bool fein) {
        n = (int)((Size + Chunk - 1) / Chunk);
        string ip = Path.Combine(Dir, Pre + "Abbild.img"), mp = Path.Combine(Dir, Pre + "Karte.bin");
        bool weiter = File.Exists(mp);
        if (!weiter && File.Exists(ip)) throw new Exception("Abbild ohne Karte vorhanden, es wird nichts ueberschrieben");
        if (weiter && !File.Exists(ip)) throw new Exception("Karte ohne Abbild vorhanden");
        img = new FileStream(ip, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read, 4096);
        string res;
        try {
            if (weiter) {
                map = File.ReadAllBytes(mp);
                if (map.Length != n || img.Length != Size) throw new Exception("Karte oder Abbild passt nicht zur Partition");
            } else {
                uint r;
                if (!DeviceIoControl(img.SafeFileHandle, 0x900C4, IntPtr.Zero, 0, IntPtr.Zero, 0, out r, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
                img.SetLength(Size); map = new byte[n]; Save();
            }
            SetThreadExecutionState(0x80000001);
            try {
                int m0, m1;
                // Fehler am Partitionsanfang koennen von einem Aufhaenger stammen: noch einmal versuchen
                for (int j = 0; j < Math.Min(n, Run); j++) if (map[j] == 2 || map[j] == 5) map[j] = 0;
                pass = "1 Anfang der Partition"; Status("LAEUFT"); Scan(0, Math.Min(n, Run), false, 0, Run, Run);
                m0 = MftChunk(); m1 = Math.Min(n, m0 + 8192);
                if (DirOnly) { pass = "Nur Inhaltsverzeichnis"; Status("LAEUFT"); ReadDir(m0);
                    DirFein(); throw new Ende(DirErgebnis()); }
                if (Sample) {
                    pass = "Stichproben"; Status("LAEUFT");
                    for (int i = SampleStart; i + Run <= n; i += SampleStep) Scan(i, i + Run, false, 2, 0, 0);
                    throw new Ende("STICHPROBEN FERTIG");
                }
                if (ToByte > 0) {
                    // Zusammenhaengender Bereich, auch laut Belegungskarte freie Stellen
                    want = new bool[n]; wantName = "Bereich";
                    for (int i = 0; i < n; i++) if ((long)i * Chunk >= FromByte && (long)i * Chunk < ToByte) { want[i] = true; wanted++; }
                    pass = "Bereich vorwaerts"; Scan(0, n, false, 0, 256 << (2 * Boost), 16384);
                    pass = "Bereich rueckwaerts"; Scan(0, n, true, 1, 64, 1024);
                    Zaeh(); pass = "Bereich, restliche Stellen"; Scan(0, n, false, 2, 0, 0);
                    pass = "Bereich, Fehlerstellen in 64 KB"; Chunks();
                    pass = "Bereich, Fehlerstellen in 4 KB"; Sectors();
                    throw new Ende("BEREICH FERTIG");
                }
                if (UsedOnly) {
                    pass = "Inhaltsverzeichnis"; Status("LAEUFT"); ReadDir(m0); DirFein(); want = null; wantName = "Belegte Daten"; LoadUsed();
                    pass = "Belegte Bereiche vorwaerts"; Scan(0, n, false, 0, 256 << (2 * Boost), 16384);
                    pass = "Belegte Bereiche rueckwaerts"; Scan(0, n, true, 1, 64, 1024);
                    Zaeh(); pass = "Belegte Bereiche, restliche Stellen"; Scan(0, n, false, 2, 0, 0);
                    pass = "Belegte Fehlerbereiche in 64 KB"; Chunks();
                    pass = "Belegte Fehlerbereiche in 4 KB"; Sectors();
                    throw new Ende("BELEGTE BEREICHE FERTIG");
                }
                if (ForwardFirst) { pass = "Alles vorwaerts"; Scan(0, n, false, 0, 256 << (2 * Boost), 65536); pass = "Uebersprungenes rueckwaerts"; Scan(0, n, true, 1, 64, 16384); }
                pass = "2 Inhaltsverzeichnis"; Scan(m0, m1, false, 0, 64, 1024);
                pass = "3 gesunde Bereiche vom Ende her"; Scan(m1, n, true, 0, 256 << (2 * Boost), 65536);
                pass = "4 uebersprungene Bereiche vorwaerts"; Scan(m1, n, false, 3, 64 << (2 * Boost), 16384);
                pass = "4b Rest des Inhaltsverzeichnisses"; Scan(m0, m1, true, 1, 64, 1024);
                pass = "5 Bereich vor dem Inhaltsverzeichnis"; Scan(0, m0, true, 1, 256, 16384);
                if (fein) {
                    Zaeh(); pass = "6 restliche Bereiche"; Scan(0, n, false, 2, 0, 0);
                    pass = "7 Fehlerbereiche in 64 KB"; Chunks();
                    pass = "8 Fehlerbereiche in 4 KB"; Sectors();
                }
                res = fein ? "FERTIG" : "GROBDURCHGANG FERTIG";
            } catch (Weg) { res = "WEG";
            } catch (Ende x) { res = x.Message; }
            Save(); Status(res == "WEG" ? "WARTET: Platte antwortet nicht, bitte neu anstecken" : "ERGEBNIS: " + res);
        } finally { img.Dispose(); SetThreadExecutionState(0x80000000); }
        return res;
    }
    public void Close() { if (src != null) src.Dispose(); }
}
'@

function Find-Platte {
    $zielNr = (Get-Partition -DriveLetter ([IO.Path]::GetPathRoot($Ziel).Substring(0, 1))).DiskNumber
    $alle = @(Get-Disk | Where-Object { [Imager]::Passt($_.FriendlyName, $Modell) }); $d = @($alle | Where-Object { $_.Number -ne $zielNr })
    if ($alle.Count -and -not $d.Count) { throw "Nur die Zielplatte passt auf '$Modell'. Ist die defekte Platte angesteckt und liegt das Ziel auf der neuen?" }
    if ($d.Count -ne 1) { throw "Erwartet genau eine Platte mit Modell '$Modell', gefunden: $($d.Count)" }
    if ($d[0].IsBoot -or $d[0].IsSystem) { throw 'Das ist die Windows-Platte. Abbruch.' }
    return $d[0]
}
function Open-Quelle($S) {
    $x = New-Object Imager; $x.Dir = $Ziel; $x.Pre = "P$($S.Nr)_"; $x.Which = $S.Nr; $x.ForwardFirst = -not $VonHinten; $x.Geduld = $GeduldMinuten * 60
    $x.DirOnly = $S.Modus -eq 'Verzeichnis'; $x.Sample = $S.Modus -in 'Stichprobe', 'Dicht'; $x.UsedOnly = $S.Modus -eq 'Belegt'; $x.FromByte = $S.Von; $x.ToByte = $S.Bis
    $x.SampleStep = if ($TestQuelle) { 64 } elseif ($S.Modus -eq 'Dicht') { 2048 } else { 16384 }; $x.SampleStart = [int]($StichprobeAbGB * 16384)
    try {
        if ($TestQuelle) { $pfad = $TestQuelle; $x.TestBad = $TestDefekt; $groesse = (Get-Item -LiteralPath $TestQuelle).Length }
        else {
            $d = Find-Platte; $groesse = $d.Size; $x.SektorGroesse = $d.LogicalSectorSize
            $pfad = "\\.\PhysicalDrive$($d.Number)"
            $geraet = [Imager]::Model($pfad); if (-not [Imager]::Passt($geraet, $Modell)) { throw "Modell der Platte stimmt nicht: '$geraet' statt '$Modell'." }
            if ($groesse -le 0) { throw 'Die Platte meldet noch keine Groesse.' }
            # Beim Fortsetzen muss es dieselbe Platte sein
            $kennung = "$($d.FriendlyName.Trim())|$groesse"; $merk = Join-Path $Ziel 'Quelle.txt'
            if (Test-Path -LiteralPath $merk) { if ((Get-Content -LiteralPath $merk -TotalCount 1) -ne $kennung) { throw "Andere Platte als beim letzten Mal: $kennung" } }
            if ($Ruhigstellen -and -not ($d.IsOffline -and $d.IsReadOnly)) {
                try { [Imager]::Quiet($pfad, $Modell.Trim()); Write-Host 'Windows laesst die defekte Platte jetzt in Ruhe (offline, schreibgeschuetzt).' }
                catch { Write-Host "Hinweis: Offline-Schalten nicht moeglich: $($_.Exception.Message)" }
            }
        }
        $x.Open($pfad); $x.FindPartition($groesse)
        if (-not $TestQuelle -and -not (Test-Path -LiteralPath $merk)) { $kennung | Out-File -LiteralPath $merk -Encoding utf8 }
        return $x
    } catch { $x.Close(); throw }
}
function Wait-Quelle($S, [int]$Minuten, [switch]$Start) {
    # Beim Start wird nur auf eine fehlende oder nicht bereite Platte gewartet. Nach einem Ausfall kann auch die Partitionstabelle voruebergehend unlesbar sein.
    $sofort = 'Abbruch'; if ($Start) { $sofort += '|Andere Platte|Nur die Zielplatte|Modell der Platte stimmt nicht|Partition \d+ nicht gefunden|Weder GPT noch MBR|GPT beschaedigt|4-KB-Grenze|ueber das Ende der Platte' }
    $bis = (Get-Date).AddMinutes($Minuten); $gemeldet = ''
    while ($true) {
        if (-not $TestQuelle -and (Test-Path -LiteralPath "$Ziel\P$($S.Nr)_STOPP.txt")) { throw 'Stopp-Datei gefunden.' }
        try { return (Open-Quelle $S) } catch {
            if ($_.Exception.Message -match $sofort -or (Get-Date) -gt $bis) { throw }
            if ($gemeldet -ne $_.Exception.Message) { $gemeldet = $_.Exception.Message; Write-Host "$(Get-Date -Format HH:mm) Warte auf die defekte Platte: $gemeldet" }
            Start-Sleep 10
        }
    }
}
function Save-Schritt($S) {
    $im = $null; $ohneGewinn = 0; $ausfaelle = 0; $ab = Join-Path $Ziel "P$($S.Nr)_Abbruch.txt"
    try {
        [void](New-Item -ItemType Directory -Force $Ziel)
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Ziel)).DriveFormat -ne 'NTFS') { throw 'Das Ziel muss mit NTFS formatiert sein.' }
        if (Test-Path -LiteralPath $ab) { Remove-Item -LiteralPath $ab }
        $im = Wait-Quelle $S 60 -Start
        if ($TestAusfall -ge 0) { $im.TestKill = $TestAusfall }
        Write-Host "$(Get-Date -Format HH:mm) Partition $($S.Nr) wird gelesen. Bitte dieses Fenster offen lassen und nicht hineinklicken."
        while ($true) {
            $erg = $im.Go($S.Modus -eq 'Fein')
            if ($erg -ne 'WEG') { Write-Host "Partition $($S.Nr): ERGEBNIS: $erg"; return }
            $ausfaelle++
            if ($im.Gained -lt 50MB) { $ohneGewinn++ } else { $ohneGewinn = 0 }
            $im.Close(); $im = $null
            if ($ohneGewinn -ge 5) { throw 'Platte faellt ohne Fortschritt immer wieder aus.' }
            Write-Host "$(Get-Date -Format HH:mm) Platte antwortet nicht (Ausfall $ausfaelle). Bitte USB-Kabel der DEFEKTEN Platte ziehen (und das Netzteil, falls sie eins hat), 30 Sekunden warten, wieder anstecken. Die Zielplatte nicht anfassen. Es geht dann von selbst weiter."
            if (-not $TestQuelle) { [Console]::Beep(880, 700); Start-Sleep 10 }
            $im = Wait-Quelle $S $WarteMinuten
            $im.Boost = $ohneGewinn
            Write-Host "$(Get-Date -Format HH:mm) Platte ist wieder da, es geht weiter."
        }
    } catch {
        $m = "Partition $($S.Nr): ABGEBROCHEN: " + $_.Exception.Message
        Write-Host $m
        $script:abbrueche++
        if (Test-Path -LiteralPath $Ziel) {
            "$(Get-Date) $m" | Out-File -LiteralPath $ab -Encoding utf8
            $st = Join-Path $Ziel "P$($S.Nr)_Status.txt"; $alt = if (Test-Path -LiteralPath $st) { "`r`nStand davor:`r`n" + (Get-Content -LiteralPath $st -Raw) } else { '' }
            "$(Get-Date)`r`nERGEBNIS: ABGEBROCHEN: $($_.Exception.Message)$alt" | Out-File -LiteralPath $st -Encoding utf8
        }
    } finally { if ($im) { $im.Close() } }
}
$abbrueche = 0; foreach ($s in $schritte) { Write-Host "Schritt: $($s.Text)"; Save-Schritt $s }
if ($abbrueche) { Write-Host "ACHTUNG: $abbrueche Schritt(e) abgebrochen, Grund siehe oben." }
Write-Host 'ALLES BEENDET. Das Fenster kann geschlossen werden.'