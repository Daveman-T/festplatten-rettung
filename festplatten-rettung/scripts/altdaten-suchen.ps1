# Durchsucht ein Abbild nach Dateianfaengen und Resten alter Dateisysteme (nach Formatierung oder Loeschung). Liest nur das Abbild.
# Ergebnis im Ordner -Ziel: Funde.csv (Position;Art;Info), Eintraege.bin (NTFS-Eintraege), Ordnerlisten.bin, Status.txt
param([Parameter(Mandatory)][string]$Abbildordner, [Parameter(Mandatory)][int]$Partition, [double]$VonGB = 0, [double]$BisGB = 99999, [string]$Ziel)
$ErrorActionPreference = 'Stop'
$Abbildordner = (Resolve-Path -LiteralPath $Abbildordner).ProviderPath
if (-not $Ziel) { $Ziel = Join-Path $Abbildordner "P${Partition}_Suche" }
$Ziel = [IO.Path]::GetFullPath($Ziel); [void](New-Item -ItemType Directory -Force $Ziel)
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class Sucher {
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    static bool At(byte[] b, int o, string s) { for (int i = 0; i < s.Length; i++) if (b[o + i] != (byte)s[i]) return false; return true; }
    static string Art(byte[] b, int o) {
        byte x = b[o], y = b[o + 1], z = b[o + 2], w = b[o + 3];
        if (x == 0 && y == 0 && At(b, o + 4, "ftyp")) return "MP4;" + Encoding.ASCII.GetString(b, o + 8, 4).Replace(';', ' ');
        if (At(b, o + 3, "NTFS    ") && b[o + 510] == 0x55 && b[o + 511] == 0xAA) return "BOOT-NTFS;Sektoren " + BitConverter.ToInt64(b, o + 40) + " MFT " + BitConverter.ToInt64(b, o + 48) + " Cluster " + b[o + 13] + " versteckt " + BitConverter.ToUInt32(b, o + 28);
        if (At(b, o + 3, "EXFAT   ")) return "BOOT-EXFAT;Start " + BitConverter.ToInt64(b, o + 64) + " Laenge " + BitConverter.ToInt64(b, o + 72);
        if (At(b, o + 82, "FAT32   ")) return "BOOT-FAT32;";
        switch (x) {
            case 0xFF: if (y == 0xD8 && z == 0xFF && w >= 0xC0) return "JPEG;"; break;
            case 0x89: if (At(b, o + 1, "PNG\r\n")) return "PNG;"; break;
            case (byte)'G': if (At(b, o, "GIF8")) return "GIF;"; if (b[o + 188] == 0x47 && b[o + 376] == 0x47 && b[o + 564] == 0x47) return "TS;"; break;
            case (byte)'R': if (At(b, o, "RIFF")) return "RIFF;" + Encoding.ASCII.GetString(b, o + 8, 3) + " " + BitConverter.ToUInt32(b, o + 4); if (At(b, o, "Rar!")) return "RAR;"; break;
            case 0x1A: if (y == 0x45 && z == 0xDF && w == 0xA3) return "MKV;"; break;
            case (byte)'P': if (At(b, o, "PK\x03\x04")) { int n = Math.Min(60, (int)BitConverter.ToUInt16(b, o + 26)); return "ZIP;" + Sauber(Encoding.ASCII.GetString(b, o + 30, n)); } break;
            case (byte)'%': if (At(b, o, "%PDF")) return "PDF;"; break;
            case (byte)'M': if (y == 'Z') { int p = BitConverter.ToInt32(b, o + 60); if (p >= 64 && p < 508 && b[o + p] == 'P' && b[o + p + 1] == 'E') return "EXE;"; } if (y == 'T' && At(b, o, "MThd")) return "MIDI;"; if (y == 'M' && z == 0 && w == '*') return "TIFF;"; break;
            case (byte)'I': if (At(b, o, "ID3") && w < 5) return "MP3;"; if (y == 'I' && z == '*' && w == 0) return "TIFF;" + (At(b, o + 8, "CR") ? "CR2" : ""); if (At(b, o, "INDX")) return "INDX;"; break;
            case (byte)'E': if (At(b, o, "EFI PART")) return "GPT;"; break;
            case 0xD0: if (y == 0xCF && z == 0x11 && w == 0xE0) return "OLE;"; break;
            case (byte)'7': if (y == 'z' && z == 0xBC && w == 0xAF) return "7Z;"; break;
            case (byte)'O': if (At(b, o, "OggS") && b[o + 5] == 2) return "OGG;"; break;
            case (byte)'F': if (y == 'L' && z == 'V' && w == 1 && b[o + 5] == 0 && b[o + 8] == 9) return "FLV;"; break;
            case (byte)'f': if (At(b, o, "fLaC")) return "FLAC;"; break;
            case (byte)'8': if (At(b, o, "8BPS")) return "PSD;"; break;
            case 0x30: if (y == 0x26 && z == 0xB2 && w == 0x75) return "WMV/WMA;"; break;
            case 0: if (y == 0 && z == 1 && w == 0xBA) return "MPEG;"; break;
            case (byte)'S': if (At(b, o, "SQLite format 3")) return "SQLITE;"; break;
            case (byte)'!': if (At(b, o, "!BDN")) return "PST;"; break;
        }
        if (b[o + 4] == 0x47 && b[o + 196] == 0x47 && b[o + 388] == 0x47 && b[o + 580] == 0x47) return "M2TS;";
        return null;
    }
    static string Sauber(string s) { var r = new StringBuilder(); foreach (char c in s) r.Append(c < 32 || c == ';' || c > 126 ? '_' : c); return r.ToString(); }
    public static void Go(string dir, string p, double von, double bis, string ziel) {
        byte[] map = File.ReadAllBytes(Path.Combine(dir, p + "_Karte.bin")); int a = (int)(von * 16384), e = (int)Math.Min(map.Length, bis * 16384);
        const int K = 512; byte[] b = new byte[K * 65536 + 1024]; long data = 0, rec = 0, funde = 0; var t0 = DateTime.Now; var last = DateTime.Now;
        var cnt = new SortedDictionary<string, long>(); var folgen = new Dictionary<string, long>(); SetThreadExecutionState(0x80000001);
        using (var f = new FileStream(Path.Combine(dir, p + "_Abbild.img"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 4096))
        using (var csv = new StreamWriter(Path.Combine(ziel, "Funde.csv"), false, new UTF8Encoding(true)))
        using (var idx = new FileStream(Path.Combine(ziel, "Ordnerlisten.bin"), FileMode.Create)) using (var bin = new FileStream(Path.Combine(ziel, "Eintraege.bin"), FileMode.Create)) {
            csv.WriteLine("Position;Art;Info");
            for (int c = a; c < e; ) {
                if (map[c] != 1 && map[c] != 4) { c++; continue; }
                int k = 1; while (k < K && c + k < e && (map[c + k] == 1 || map[c + k] == 4)) k++;
                int len = (int)Math.Min((long)k * 65536, f.Length - (long)c * 65536), got = 0; f.Position = (long)c * 65536; while (got < len) { int x = f.Read(b, got, len - got); if (x <= 0) break; got += x; }
                for (int o = 0; o + 512 <= got; o += 512) {
                    long pos = (long)c * 65536 + o;
                    if (o + 1024 <= got && b[o] == 'F' && b[o+1] == 'I' && b[o+2] == 'L' && b[o+3] == 'E' && (b[o+4] == 0x30 || b[o+4] == 0x2A)) { bin.Write(BitConverter.GetBytes(pos), 0, 8); bin.Write(b, o, 1024); rec++; o += 512; continue; }
                    string s = Art(b, o);
                    // DVD-Videos und TV-Aufnahmen bestehen aus tausenden gleichartigen Paketen: nur den Anfang jeder Folge melden
                    if (s == "MPEG;" || s == "TS;" || s == "M2TS;") { long v0; bool folge = folgen.TryGetValue(s, out v0) && pos - v0 <= 65536; folgen[s] = pos; if (folge) s = null; }
                    if (s != null) { if (s == "INDX;" && o + 4096 <= got) { idx.Write(BitConverter.GetBytes(pos), 0, 8); idx.Write(b, o, 4096); } csv.WriteLine(pos + ";" + s); funde++; string q = s.Substring(0, s.IndexOf(';')); long v; cnt.TryGetValue(q, out v); cnt[q] = v + 1; }
                }
                data += got; c += k;
                if ((DateTime.Now - last).TotalSeconds > 10 || c >= e) { last = DateTime.Now; Stat(ziel, "LAEUFT", c, e, data, rec, funde, t0, cnt); }
            }
        }
        long fehlt = 0; for (int c = a; c < e; c++) if (map[c] != 1) fehlt++;
        Stat(ziel, "FERTIG", e, e, data, rec, funde, t0, cnt); if (fehlt > 0) File.AppendAllText(Path.Combine(ziel, "Status.txt"), string.Format("ACHTUNG: {0:N1} von {1:N1} GB dieses Bereichs sind im Abbild nicht oder nur teilweise gesichert und wurden nicht vollstaendig durchsucht\r\n", fehlt / 16384.0, (e - a) / 16384.0), new UTF8Encoding(false)); SetThreadExecutionState(0x80000000);
    }
    static void Stat(string ziel, string x, int c, int e, long d, long r, long fu, DateTime t0, SortedDictionary<string, long> cnt) {
        string s = DateTime.Now + "\r\n" + x + string.Format("\r\nbei {0:N1} von {1:N1} GB, {2:N1} MB/s, NTFS-Eintraege {3}, Funde {4}\r\n", c / 16384.0, e / 16384.0, d / 1048576.0 / Math.Max(1, (DateTime.Now - t0).TotalSeconds), r, fu); foreach (var k in cnt) s += k.Key + ": " + k.Value + "\r\n";
        try { File.WriteAllText(Path.Combine(ziel, "Status.txt"), s, new UTF8Encoding(true)); } catch (IOException) { }
    }
}
'@
[Sucher]::Go($Abbildordner, "P$Partition", $VonGB, $BisGB, $Ziel)
Get-Content (Join-Path $Ziel 'Status.txt')
