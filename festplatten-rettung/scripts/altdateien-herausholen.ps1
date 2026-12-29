# Holt alte Dateien ohne Verzeichniseintrag aus dem Abbild (z. B. nach Formatierung). Vorher altdaten-suchen.ps1 laufen lassen. Liest nur das Abbild.
# Die Laenge ergibt sich aus dem Aufbau der Datei, der Name aus alten Ordnerlisten, wenn die Groesse auf das Byte passt.
#   -Suche  Ordner mit den Suchergebnissen (ohne Angabe P<Nr>_Suche im Abbildordner)    -NurListe  nur ermitteln -> AlteDateien.csv
#   -VonGB/-BisGB  nur dieser Bereich    -Ziel  neuer Ordner auf einer gesunden Platte. Unterbrochen? Gleicher Aufruf setzt fort.
# "Aufbau vollstaendig" heisst nicht, dass sich die Datei oeffnen laesst. "ohne Namen 012.3456 GB.jpg" nennt die Lage auf der Platte, nicht die Groesse.
# Grenze: Nur Dateien, die an einem Stueck liegen, werden vollstaendig. Zerstueckelte landen meist unter "(vermutlich beschaedigt)" oder fehlen.
param([Parameter(Mandatory)][string]$Abbildordner, [Parameter(Mandatory)][int]$Partition, [string]$Suche, [string]$Ziel, [switch]$NurListe, [double]$VonGB = 0, [double]$BisGB = 99999)
$ErrorActionPreference = 'Stop'
$Abbildordner = (Resolve-Path -LiteralPath $Abbildordner).ProviderPath
if (-not $Suche) { $Suche = Join-Path $Abbildordner "P${Partition}_Suche" }
$Suche = (Resolve-Path -LiteralPath $Suche).ProviderPath
if (-not $Ziel) { if ($NurListe) { $Ziel = $Suche } else { throw 'Bitte -Ziel angeben.' } }
$Ziel = [IO.Path]::GetFullPath($Ziel).TrimEnd('\')
if ((Get-Content (Join-Path $Suche 'Status.txt') -TotalCount 2)[1] -ne 'FERTIG') { throw 'Die Suche ist noch nicht fertig.' }
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public class Alte {
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    FileStream f; byte[] map; long Size; byte[] cb = new byte[65536]; long cp = -1; int cl = 0;
    class Fund { public long P, L, M; public string A, I, Hin = "", Name; public bool Ok; public DateTime T; }
    class Alt { public string N; public DateTime T; }
    // kleiner Lesepuffer fuer Kopfdaten
    byte B(long p) { if (p < cp || p >= cp + cl || cp < 0) { if (p < 0 || p >= Size) throw new EndOfStreamException(); cp = p / 4096 * 4096; f.Position = cp; cl = 0; int x; int want = (int)Math.Min(cb.Length, Size - cp); while (cl < want && (x = f.Read(cb, cl, want - cl)) > 0) cl += x; } return cb[p - cp]; }
    uint L4(long p) { return (uint)(B(p) | B(p+1) << 8 | B(p+2) << 16 | B(p+3) << 24); }
    uint B4(long p) { return (uint)(B(p) << 24 | B(p+1) << 16 | B(p+2) << 8 | B(p+3)); }
    ulong B8(long p) { return (ulong)B4(p) << 32 | B4(p + 4); }
    string S4(long p) { return "" + (char)B(p) + (char)B(p+1) + (char)B(p+2) + (char)B(p+3); }
    static bool Druck(string s) { foreach (char c in s) if (c < 32 || c > 126) return false; return true; }
    long Avi(long s, out bool ok) {
        ok = false; long e = s; bool idx = false, movi = false, gut = true;
        while (e + 12 < Size && S4(e) == "RIFF" && (e == s || S4(e + 8) == "AVIX")) {
            long n = 8 + (long)L4(e + 4); if (n < 100) return -1; long p = e + 12, end = e + n;
            while (p + 8 <= end) { string t = S4(p); long l = L4(p + 4); if (!Druck(t)) { gut = false; break; } if (t == "idx1") idx = true; if (t == "LIST" && S4(p + 8) == "movi") movi = true; p += 8 + l + (l & 1); }
            if (p < end || p > end + 1) gut = false; e = end + (n & 1);
        }
        ok = gut && movi && (idx || e - s > 1000000000L); return e - s;
    }
    long Riff(long s, out bool ok) { long n = 8 + (long)L4(s + 4), p = s + 12, end = s + n; ok = false; while (p + 8 <= end) { if (!Druck(S4(p))) return n; long l = L4(p + 4); p += 8 + l + (l & 1); } ok = p == end || p == end + 1; return n; }
    long Mp4(long s, out bool ok) {
        long p = s; bool moov = false, mdat = false; ok = false;
        while (p + 8 < Size) { string t = S4(p + 4); if (" ftyp moov mdat free skip wide uuid moof mfra sidx styp meta pnot udta PICT ".IndexOf(" " + t + " ") < 0 || (t == "ftyp" && p > s)) break; long l = B4(p); if (l == 1) l = (long)B8(p + 8); if (l < 8 || p + l > Size) break; if (t == "moov") moov = true; if (t == "mdat") mdat = true; p += l; }
        ok = moov && mdat; return p - s;
    }
    // EBML-Zahl: Laenge in n, unbekannte Groesse = -1
    long Vint(long p, bool id, out int n) { int b = B(p); n = 1; int m = 0x80; while (n <= 8 && (b & m) == 0) { m >>= 1; n++; } if (n > 8) throw new IOException(); long v = id ? b : b & (m - 1); bool alle = (b & (m - 1)) == m - 1; for (int i = 1; i < n; i++) { int x = B(p + i); v = v * 256 + x; if (x != 255) alle = false; } return !id && alle ? -1 : v; }
    long Mkv(long s, out bool ok) {
        ok = false; int a, b; long id = Vint(s, true, out a), l = Vint(s + a, false, out b); long p = s + a + b + l; id = Vint(p, true, out a); if (id != 0x18538067) return -1; l = Vint(p + a, false, out b); long q = p + a + b; if (l < 0) return -1; long end = q + l; bool gut = true;
        while (q < end) { try { id = Vint(q, true, out a); long k = Vint(q + a, false, out b); if (id != 0x1F43B675 && id != 0x114D9B74 && id != 0x1549A966 && id != 0x1654AE6B && id != 0x1C53BB6B && id != 0x1254C367 && id != 0x1941A469 && id != 0x1043A770 && id != 0xEC && id != 0xBF || k < 0) { gut = false; break; } q += a + b + k; } catch (Exception) { gut = false; break; } }
        ok = gut && q == end; return end - s;
    }
    // MPEG-Programmstrom (DVD, SVCD): Pakete ablaufen, bis die Kette abreisst
    byte[] mb = new byte[8 << 20];
    long Mpeg(long s, out bool ok) {
        long p = s, mp = 0; int ml = 0; ok = false;
        while (p + 16 < Size) {
            if (p < mp || p + 16 > mp + ml) { mp = p / 4096 * 4096; f.Position = mp; ml = 0; int x; int want = (int)Math.Min(mb.Length, Size - mp); while (ml < want && (x = f.Read(mb, ml, want - ml)) > 0) ml += x; if (p + 16 > mp + ml) break; }
            int o = (int)(p - mp); if (mb[o] != 0 || mb[o+1] != 0 || mb[o+2] != 1) break; int c = mb[o+3];
            if (c == 0xBA) p += (mb[o+4] & 0xC0) == 0x40 ? 14 + (mb[o+13] & 7) : 12; else if (c == 0xB9) { p += 4; ok = true; break; } else if (c >= 0xBB) p += 6 + (mb[o+4] << 8 | mb[o+5]); else break;
        }
        if (p - s > 1048576) ok = true; return p - s;
    }
    long Flv(long s, out bool ok) { long p = s + 9 + 4; int n = 0; ok = false; while (p + 15 < Size) { int a = B(p); if (a != 8 && a != 9 && a != 18) break; long l = B(p+1) << 16 | B(p+2) << 8 | B(p+3); if (B(p+8) != 0 || B(p+9) != 0 || B(p+10) != 0 || B4(p + 11 + l) != 11 + l) break; p += 15 + l; n++; } ok = n > 100; return n < 3 ? -1 : p - s; }
    // TV-Aufnahme: Pakete zu 188 oder 192 Bytes
    long Ts(long s, int schritt, out bool ok) { long p = s + (schritt - 188); long mp = 0; int ml = 0; while (p + 4 < Size) { if (p < mp || p >= mp + ml) { mp = p / 4096 * 4096; f.Position = mp; ml = 0; int x; int want = (int)Math.Min(mb.Length, Size - mp); while (ml < want && (x = f.Read(mb, ml, want - ml)) > 0) ml += x; } if (mb[p - mp] != 0x47) break; p += schritt; } long l = p - s - (schritt - 188); ok = l > 1000000; return l; }
    // Bekannter Dateianfang an dieser Stelle? (Formate, die die Suche nicht gemeldet hat)
    string Art(long p) { if (p + 1000 > Size) return null; uint a = B4(p); if (a == 0x1BA) return "MPEG"; if (a >> 8 == 0x464C56 && B(p + 3) == 1 && B4(p + 5) == 9) return "FLV"; if (B(p) == 0x47 && B(p + 188) == 0x47 && B(p + 376) == 0x47 && B(p + 564) == 0x47) return "TS"; if (B(p + 4) == 0x47 && B(p + 196) == 0x47 && B(p + 388) == 0x47 && B(p + 580) == 0x47) return "M2TS"; return null; }
    long Jpeg(long s, out bool ok) {
        ok = false; long p = s + 2, max = Math.Min(Size, s + 100000000L); while (p + 4 < max) {
            if (B(p) != 0xFF) return -1; int m = B(p + 1); if (m == 0xFF) { p++; continue; } if (m == 0xD9) { ok = true; return p + 2 - s; } if (m == 0 || m >= 0xD0 && m <= 0xD8) return -1;
            int l = B(p + 2) << 8 | B(p + 3); if (l < 2) return -1; p += 2 + l; if (m != 0xDA) continue;
            while (p + 1 < max) { if (B(p) == 0xFF) { int k = B(p + 1); if (k != 0 && !(k >= 0xD0 && k <= 0xD7) && k != 0xFF) break; } p++; } }
        return -1;
    }
    long Png(long s, out bool ok) { ok = false; long p = s + 8; while (p + 12 < Size) { long l = B4(p); string t = S4(p + 4); if (l > 100000000 || !Druck(t)) return -1; p += 12 + l; if (t == "IEND") { ok = true; return p - s; } } return -1; }
    long Gif(long s, out bool ok) { ok = false; long p = s + 13; int fl = B(s + 10); if ((fl & 0x80) != 0) p += 3 << ((fl & 7) + 1); while (p < s + 50000000) { int c = B(p); if (c == 0x3B) { ok = true; return p + 1 - s; } if (c == 0x21) p += 2; else if (c == 0x2C) { fl = B(p + 9); p += 10; if ((fl & 0x80) != 0) p += 3 << ((fl & 7) + 1); p++; } else return -1; int n; while ((n = B(p)) != 0) p += n + 1; p++; } return -1; }
    long Mp3(long s, out bool ok) {
        ok = false; long p = s; if (S4(s).StartsWith("ID3")) p += 10 + ((B(s+6) & 127) << 21 | (B(s+7) & 127) << 14 | (B(s+8) & 127) << 7 | (B(s+9) & 127)); int n = 0; int[] v1 = {0,32,40,48,56,64,80,96,112,128,160,192,224,256,320,0}, v2 = {0,8,16,24,32,40,48,56,64,80,96,112,128,144,160,0}; int[] sr = {44100,48000,32000,0};
        for (int k = 0; k < 4096 && n == 0 && B(p) != 0xFF; k++) p++;
        while (p + 4 < Size) { int a = B(p), b = B(p+1), c = B(p+2); if (a != 0xFF || (b & 0xE6) != 0xE2) break; int ver = b >> 3 & 3, br = (ver == 3 ? v1 : v2)[c >> 4], r = sr[c >> 2 & 3]; if (ver == 1 || br == 0 || r == 0) break; if (ver == 2) r /= 2; if (ver == 0) r /= 4; p += (ver == 3 ? 144 : 72) * br * 1000 / r + (c >> 1 & 1); n++; }
        if (n < 50) return -1; if (S4(p).StartsWith("TAG")) p += 128; ok = true; return p - s;
    }
    long Exe(long s, out bool ok) { ok = false; long h = s + L4(s + 60); int n = B(h+6) | B(h+7) << 8, o = B(h+20) | B(h+21) << 8; bool p64 = (B(h+24) | B(h+25) << 8) == 0x20B; if (n == 0 || n > 96) return -1; long e = 0; for (int i = 0; i < n; i++) { long q = h + 24 + o + i * 40; e = Math.Max(e, (long)L4(q + 16) + L4(q + 20)); } long c = h + 24 + (p64 ? 144 : 128), ca = L4(c), cs = L4(c + 4); if (ca >= e && ca < e + 4096 && cs > 0 && cs < 1000000) e = ca + cs; ok = e > 1000; return e; }
    long Ole(long s, out bool ok) { ok = false; int sh = B(s + 30); if (sh != 9 && sh != 12) return -1; long ss = 1L << sh, nf = L4(s + 44); if (nf == 0 || nf > 109) return -1; long max = -1; for (int i = 0; i < nf; i++) { long fs = s + ((long)L4(s + 76 + i * 4) + 1) * ss; if (fs > Size) return -1; for (long k = 0; k < ss / 4; k++) if (L4(fs + k * 4) != 0xFFFFFFFF) max = i * (ss / 4) + k; } ok = max > 0; return (max + 2) * ss; }
    long Sieben(long s, out bool ok) { long a = L4(s + 12), a2 = L4(s + 16), b = L4(s + 20); ok = a2 < 16; return ok ? 32 + (a2 << 32) + a + b : -1; }
    long Psd(long s, out bool ok) { ok = false; long ch = B(s+12) << 8 | B(s+13), h = B4(s + 14), w = B4(s + 18), d = B(s+22) << 8 | B(s+23), p = s + 26; p += 4 + (long)B4(p); p += 4 + (long)B4(p); p += 4 + (long)B4(p); int c = B(p) << 8 | B(p+1); p += 2; if (ch > 56 || h > 300000 || w > 300000) return -1; if (c == 0) p += ch * h * ((w * d + 7) / 8); else if (c == 1) { long sum = 0; for (long i = 0; i < ch * h; i++) sum += B(p + 2*i) << 8 | B(p + 2*i + 1); p += 2 * ch * h + sum; } else return -1; ok = true; return p - s; }
    // Bis zu einer Endemarke suchen (PDF, ZIP)
    long Suche(long s, long grenze, bool zip, out bool ok) {
        ok = false; long last = -1, max = Math.Min(Math.Min(grenze, Size), s + 1000000000L);
        for (long p = s; p + 22 < max; p++) { if (zip) { if (B(p) == 'P' && B(p+1) == 'K' && B(p+2) == 5 && B(p+3) == 6) { long cd = (long)L4(p + 12) + L4(p + 16); if (cd == p - s) { ok = true; return p + 22 + (B(p+20) | B(p+21) << 8) - s; } } } else if (B(p) == '%' && S4(p + 1) == "%EOF") { last = p + 5; long q = last; while (q < last + 2 && (B(q) == 13 || B(q) == 10)) q++; last = q; } else if (last > 0 && p - last > 2000000) break; }
        ok = last > 0; return last > 0 ? last - s : -1;
    }
    static string Gruppe(string a) { switch (a) { case "avi": case "mp4": case "mov": case "mkv": case "mpg": case "flv": case "ts": case "m2ts": return "Videos"; case "jpg": case "png": case "gif": case "psd": case "webp": return "Bilder"; case "mp3": case "wav": case "m4a": return "Musik"; case "pdf": case "doc": case "zip": return "Dokumente"; default: return "Sonstiges"; } }
    static string Endung(Fund x) { switch (x.A) { case "RIFF": return x.I.StartsWith("AVI") ? "avi" : x.I.StartsWith("WAV") ? "wav" : x.I.StartsWith("WEB") ? "webp" : "riff"; case "MP4": return x.I.StartsWith("qt") ? "mov" : x.I.StartsWith("M4A") ? "m4a" : "mp4"; case "MKV": return "mkv"; case "MPEG": return "mpg"; case "JPEG": return "jpg"; case "OLE": return "doc"; default: return x.A.ToLower(); } }
    static bool Passt(string end, string name) { string n = Path.GetExtension(name).TrimStart('.').ToLower(); if (n == end) return true; switch (end) { case "mp4": case "mov": case "m4a": return " mp4 m4v mov m4a 3gp ".Contains(" " + n + " "); case "mkv": return n == "webm" || n == "mk3d" || n == "mka"; case "ts": case "m2ts": return " ts m2ts mts tp trp ".Contains(" " + n + " "); case "mpg": return " vob mpeg mpe m2p dat bup ".Contains(" " + n + " "); case "jpg": return n == "jpeg" || n == "thm"; case "doc": return !" avi mkv mp4 mp3 jpg png gif exe dll ".Contains(" " + n + " "); case "exe": return " dll ocx sys scr ax cpl 8bf ".Contains(" " + n + " "); case "zip": return " docx xlsx pptx jar odt ods epub apk zxp ".Contains(" " + n + " "); case "avi": return n == "divx"; case "gif": return false; default: return false; } }
    long Fehlt(long p, long l) { long m = 0; for (long c = p / 65536; c * 65536 < p + l; c++) if (map[c] != 1) m += Math.Min(p + l, (c + 1) * 65536) - Math.Max(p, c * 65536); return m; }
    public void Go(string dir, string part, string suche, string restKarte, string ziel, bool nurListe, double von, double bis) {
        map = File.ReadAllBytes(Path.Combine(dir, part + "_Karte.bin")); f = new FileStream(Path.Combine(dir, part + "_Abbild.img"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 4096); Size = f.Length;
        var namen = new Dictionary<long, List<Alt>>(); int nn = 0; foreach (string z in File.ReadAllLines(Path.Combine(suche, "Namen.csv"))) { if (nn++ == 0) continue; string[] q = z.Split(';'); if (q.Length < 10 || q[6] == "1") continue; long l = long.Parse(q[4]); if (l < 1000) continue; List<Alt> a; if (!namen.TryGetValue(l, out a)) namen[l] = a = new List<Alt>(); a.Add(new Alt { N = q[3], T = DateTime.Parse(q[8], System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.AssumeUniversal | System.Globalization.DateTimeStyles.AdjustToUniversal) }); }
        byte[] rest = restKarte == null ? map : File.ReadAllBytes(restKarte); var st = new List<Fund>(); int zn = 0;
        // Dateien beginnen an einer 4-KB-Grenze. Bereiche, die bekannten Dateien gehoeren, auslassen
        foreach (string z in File.ReadLines(Path.Combine(suche, "Funde.csv"))) { if (zn++ == 0) continue; string[] q = z.Split(new char[] { ';' }, 3); long p0; if (q.Length < 3 || !long.TryParse(q[0], out p0) || p0 % 4096 != 0 || p0 / 65536 >= rest.Length || rest[p0 / 65536] != 1 && rest[p0 / 65536] != 4) continue; if (q[1] == "INDX" || q[1].StartsWith("BOOT") || q[1] == "GPT" || q[1] == "TIFF") continue; long p = long.Parse(q[0]); if (p < von * 1073741824.0 || p >= bis * 1073741824.0) continue; st.Add(new Fund { P = p, A = q[1], I = q[2] }); }
        st.Sort((x, y) => x.P.CompareTo(y.P)); var gut = new List<Fund>(); long ende = 0; bool fest = false; int innen = 0, unklar = 0; SetThreadExecutionState(0x80000001);
        for (int i = 0; i < st.Count; i++) { Fund x = st[i]; bool stark = x.A == "MKV" || x.A == "MP4" || x.A == "MPEG" || x.A == "FLV" || x.A == "TS" || x.A == "M2TS" || (x.A == "RIFF" && x.I.StartsWith("AVI")); if (x.P < ende && (fest || !stark)) { innen++; continue; }
            long naechste = Size; for (int k = i + 1; k < st.Count; k++) if (st[k].A == "MKV" || st[k].A == "MP4" || (st[k].A == "RIFF" && st[k].I.StartsWith("AVI"))) { naechste = st[k].P; break; }
            long l = -1; bool ok = false; try { switch (x.A) { case "RIFF": l = x.I.StartsWith("AVI") ? Avi(x.P, out ok) : Riff(x.P, out ok); break; case "MP4": l = Mp4(x.P, out ok); break; case "MKV": l = Mkv(x.P, out ok); break; case "MPEG": l = Mpeg(x.P, out ok); break; case "FLV": l = Flv(x.P, out ok); break; case "TS": l = Ts(x.P, 188, out ok); break; case "M2TS": l = Ts(x.P, 192, out ok); break; case "JPEG": l = Jpeg(x.P, out ok); break; case "PNG": l = Png(x.P, out ok); break; case "GIF": l = Gif(x.P, out ok); break; case "MP3": l = Mp3(x.P, out ok); break; case "EXE": l = Exe(x.P, out ok); break; case "OLE": l = Ole(x.P, out ok); break; case "7Z": l = Sieben(x.P, out ok); break; case "PSD": l = Psd(x.P, out ok); break; case "PDF": l = Suche(x.P, naechste, false, out ok); break; case "ZIP": l = Suche(x.P, naechste, true, out ok); break; } } catch (EndOfStreamException) { } catch (IOException) { }
            if (l > Size - x.P) { l = Size - x.P; ok = false; }
            if (!ok && stark && (l <= 0 || x.P + l > naechste)) { if (l <= 0) l = Math.Min(naechste - x.P, 5000000000L); else l = naechste - x.P; x.Hin = "Ende geschaetzt "; }
            if (l < 64 || (x.A == "MPEG" && l < 100000)) { unklar++; continue; }
            x.L = l; x.Ok = ok; if (!ok) x.Hin += "Aufbau nicht durchgehend gueltig "; x.M = Fehlt(x.P, l); List<Alt> al; string en = Endung(x);
            if (namen.TryGetValue(l, out al)) { Alt w = null; var vs = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (Alt c in al) if (Passt(en, c.N)) { vs.Add(c.N); if (w == null) w = c; } if (w != null) { if (vs.Count == 1) { x.Name = w.N; x.T = w.T; } else x.Hin += "Name nicht eindeutig, " + vs.Count + " moegliche, z. B. " + w.N + " "; } }
            gut.Add(x); if (l > 65536 || ok) { ende = x.P + l; fest = ok;
                // Direkt dahinter (naechste 4-KB-Grenze) kann eine weitere Datei beginnen, die in Anfaenge.csv fehlt
                long nn1 = (ende + 4095) / 4096 * 4096; if (ok && nn1 < bis * 1073741824.0 && (i + 1 >= st.Count || st[i + 1].P > nn1 || x.A == "MPEG")) { string a = null; try { a = Art(nn1); } catch (EndOfStreamException) { } if (a != null) { int k = i + 1; while (k < st.Count && st[k].P < nn1) k++; if (k >= st.Count || st[k].P != nn1) st.Insert(k, new Fund { P = nn1, A = a, I = "" }); } } } }
        var sum = new SortedDictionary<string, double[]>(); var bel = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var csv = new StringBuilder("Position;Art;Bytes;Name;Gueltig;nicht gelesen;Hinweis;Datei\r\n"); long tot = 0, done = 0; foreach (Fund x in gut) tot += x.L; DateTime t0 = DateTime.Now, last = DateTime.MinValue; byte[] buf = new byte[32 << 20]; int nr = 0;
        foreach (Fund x in gut) { nr++; string en = Endung(x), g = Gruppe(en); double[] s; if (!sum.TryGetValue(g + " " + en, out s)) sum[g + " " + en] = s = new double[5]; s[0]++; s[1] += x.L / 1073741824.0; if (x.Ok) s[2]++; if (x.Name != null) s[3]++; if (x.M > 0) s[4]++;
            string n = x.Name ?? string.Format(System.Globalization.CultureInfo.InvariantCulture, "ohne Namen {0:000.0000} GB.{1}", x.P / 1073741824.0, en); foreach (char c in Path.GetInvalidFileNameChars()) n = n.Replace(c, '_'); if (n.Length > 150) n = n.Substring(0, 140) + Path.GetExtension(n);
            string ord = Path.Combine(ziel, g + (x.M > 0 ? " (mit Luecken)" : !x.Ok ? " (vermutlich beschaedigt)" : "")), dst = Path.Combine(ord, n); if (!bel.Add(dst)) { dst = Path.Combine(ord, Path.GetFileNameWithoutExtension(n) + " (" + x.P / 4096 + ")" + Path.GetExtension(n)); bel.Add(dst); }
            csv.Append(x.P + ";" + x.A + ";" + x.L + ";" + (x.Name ?? "").Replace(';', ',') + ";" + (x.Ok ? 1 : 0) + ";" + x.M + ";" + x.Hin.Trim() + ";" + dst.Substring(ziel.Length + 1).Replace(';', ',') + "\r\n");
            if (nurListe) continue; var fi = new FileInfo(dst); if (x.M == 0 && fi.Exists && fi.Length == x.L) { done += x.L; continue; }
            if (new DriveInfo(ziel.Substring(0, 1)).AvailableFreeSpace < x.L + 5000000000L) throw new Exception("Ziel fast voll");
            Directory.CreateDirectory(ord); using (var o = new FileStream(dst + ".teil", FileMode.Create, FileAccess.Write, FileShare.None, 4096)) { o.SetLength(x.L); for (long w = 0; w < x.L; ) { int k = (int)Math.Min(buf.Length, x.L - w), got = 0, y; f.Position = x.P + w; while (got < k && (y = f.Read(buf, got, k - got)) > 0) got += y; if (got < k) throw new IOException("Abbild zu kurz"); o.Write(buf, 0, k); w += k; done += k;
                if ((DateTime.Now - last).TotalSeconds > 10) { last = DateTime.Now; try { File.WriteAllText(ziel + "_Status.txt", string.Format("{0}\r\nLAEUFT\r\nDatei {1} von {2}, {3:N1} von {4:N1} GB, im Schnitt {5:N1} MB/s\r\n", DateTime.Now, nr, gut.Count, done / 1073741824.0, tot / 1073741824.0, done / 1048576.0 / Math.Max(1, (DateTime.Now - t0).TotalSeconds)), new UTF8Encoding(true)); } catch (IOException) { } } } }
            if (File.Exists(dst)) File.Delete(dst); File.Move(dst + ".teil", dst); if (x.Name != null) File.SetLastWriteTimeUtc(dst, x.T); }
        var a1 = new StringBuilder("Art | Anzahl | MB | Aufbau vollstaendig | mit Namen | mit Luecken\r\n"); foreach (var k in sum) a1.Append(string.Format("{0} | {1:N0} | {2:N1} | {3:N0} | {4:N0} | {5:N0}\r\n", k.Key, k.Value[0], k.Value[1] * 1024, k.Value[2], k.Value[3], k.Value[4])); a1.Append(string.Format("Zusammen {0} Dateien, {1:N2} GB; in anderen Dateien enthalten {2}, nicht verwertbar {3}\r\n", gut.Count, tot / 1073741824.0, innen, unklar)); Console.WriteLine(a1);
        File.WriteAllText(nurListe ? Path.Combine(suche, "AlteDateien.csv") : ziel + "_Liste.csv", csv.ToString(), new UTF8Encoding(true)); if (!nurListe) File.WriteAllText(ziel + "_Status.txt", DateTime.Now + "\r\nFERTIG\r\n" + a1, new UTF8Encoding(true)); f.Dispose(); SetThreadExecutionState(0x80000000);
    }
}
public static class Listen {
    static string Z(long t) { return DateTime.FromFileTimeUtc(t).ToString("yyyy-MM-dd HH:mm:ss"); }
    public static void Go(string dir) {
        const long min = 116444736000000000L, max = 135000000000000000L; int blocks = 0, defekt = 0; var seen = new HashSet<string>(); byte[] b = new byte[4104];
        using (var o = new StreamWriter(Path.Combine(dir, "Namen.csv"), false, new UTF8Encoding(true))) using (var f = new FileStream(Path.Combine(dir, "Ordnerlisten.bin"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 20)) {
            o.WriteLine("Block;Eltern;Nummer;Name;Bytes;Belegt;Ordner;Erstellt;Geaendert;EintragGeaendert");
            while (true) {
                int got = 0; while (got < 4104) { int x = f.Read(b, got, 4104 - got); if (x <= 0) break; got += x; } if (got < 4104) break; blocks++;
                long pos = BitConverter.ToInt64(b, 0); int s = 8, uo = BitConverter.ToUInt16(b, s + 4), uc = BitConverter.ToUInt16(b, s + 6); if (uc != 9 || uo > 100) { defekt++; continue; }
                for (int i = 1; i < 9; i++) { int t = s + i * 512 - 2; if (b[t] == b[s + uo] && b[t+1] == b[s + uo + 1]) { b[t] = b[s + uo + 2*i]; b[t+1] = b[s + uo + 2*i + 1]; } }
                // Jede 8-Byte-Position pruefen, ob dort ein Dateiname-Eintrag steht
                for (int p = s + 64; p + 82 < s + 4096; p += 8) {
                    int kl = BitConverter.ToUInt16(b, p + 10), el = BitConverter.ToUInt16(b, p + 8), k = p + 16; int nl = b[k + 64], ns = b[k + 65]; if (nl == 0 || ns > 3 || ns == 2 || kl != 66 + 2 * nl || el < 16 + kl || k + kl > s + 4096) continue;
                    long c = BitConverter.ToInt64(b, k + 8), m = BitConverter.ToInt64(b, k + 16), e = BitConverter.ToInt64(b, k + 24), al = BitConverter.ToInt64(b, k + 40), sz = BitConverter.ToInt64(b, k + 48);
                    if (c < min || c > max || m < min || m > max || e < min || e > max || sz < 0 || sz > 4000000000000L) continue;
                    string nm = Encoding.Unicode.GetString(b, k + 66, nl * 2); if (nm.IndexOfAny(new char[] { '\\', '/', ':', '"', '<', '>', '|', '\0' }) >= 0) continue; long par = BitConverter.ToInt64(b, k) & 0xFFFFFFFFFFFFL, nr = BitConverter.ToInt64(b, p) & 0xFFFFFFFFFFFFL;
                    string q = par + ";" + nr + ";" + nm.Replace(';', ',') + ";" + sz + ";" + al + ";" + ((BitConverter.ToUInt32(b, k + 56) >> 28) & 1) + ";" + Z(c) + ";" + Z(m) + ";" + Z(e); if (seen.Add(q)) o.WriteLine(pos + ";" + q);
                }
            }
        }
        Console.WriteLine("Ordnerlisten: " + blocks + ", unbrauchbar " + defekt + ", verschiedene Namen " + seen.Count);
    }
}
'@
$rest = Join-Path $Abbildordner "P${Partition}_RestKarte.bin"
if (-not (Test-Path -LiteralPath $rest)) { Write-Warning 'Keine RestKarte gefunden: Auch noch vorhandene Dateien werden gefunden. Bei NTFS vorher dateien-herausholen.ps1 mit -Geloescht -NurListe laufen lassen.'; $rest = $null }
elseif ((Get-Item -LiteralPath $rest).LastWriteTimeUtc -lt (Get-Item -LiteralPath (Join-Path $Abbildordner "P${Partition}_Karte.bin")).LastWriteTimeUtc) { Write-Warning "Die RestKarte ist aelter als das Abbild. Neu gelesene Stellen werden sonst uebersehen: bei NTFS zuerst dateien-herausholen.ps1 mit -Geloescht -NurListe wiederholen, dann altdaten-suchen.ps1. Ist das Abbild kein NTFS, $rest umbenennen." }
[Listen]::Go($Suche)
(New-Object Alte).Go($Abbildordner, "P$Partition", $Suche, $rest, $Ziel, [bool]$NurListe, $VonGB, $BisGB)
