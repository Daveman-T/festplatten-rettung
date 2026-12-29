# "Anfang passt" heisst nur: Die ersten Bytes gehoeren zur Dateiart. Ob sich die Datei oeffnen laesst, zeigt erst das Oeffnen.
# Prueft, ob der Inhalt geretteter geloeschter Dateien zur Dateiendung passt. Ohne -Verschieben wird nur gezaehlt.
# -Verschieben: unpassende Dateien wandern (gleicher Unterordner) nach "<Ordner> (falscher Inhalt)". Es wird nichts geloescht.
param([Parameter(Mandatory)][string]$Ordner, [switch]$Verschieben)
$ErrorActionPreference = 'Stop'; $Ordner = (Resolve-Path -LiteralPath $Ordner).ProviderPath.TrimEnd('\')
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic;
public static class Inhalt {
    static string Hex(byte[] b, int n) { return BitConverter.ToString(b, 0, Math.Min(n, b.Length)).Replace("-", ""); }
    static bool Text(byte[] b, int n) {
        if (n >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF))) return true;
        int nul = 0, st = 0; for (int i = 0; i < n; i++) { if (b[i] == 0) nul++; else if (b[i] < 32 && b[i] != 9 && b[i] != 10 && b[i] != 13 && b[i] != 12 && b[i] != 26 && b[i] != 27) st++; }
        if (nul > 0) { int g = 0, u = 0; for (int i = 0; i < n; i++) if (b[i] == 0) { if (i % 2 == 0) g++; else u++; } return st < n / 50 + 1 && (g > n * 0.4 && u < n / 50 + 1 || u > n * 0.4 && g < n / 50 + 1); }
        return st <= n / 50;
    }
    // 1 passt, 0 passt nicht, -1 nicht pruefbar
    static int Pruefe(string e, byte[] b, int n) {
        string h = Hex(b, 16);
        switch (e) {
            case ".png": return h.StartsWith("89504E47") ? 1 : 0;
            case ".gif": return h.StartsWith("47494638") ? 1 : 0;
            case ".jpg": case ".jpeg": return h.StartsWith("FFD8FF") || h.StartsWith("89504E47") || h.StartsWith("47494638") || h.StartsWith("424D") ? 1 : 0;
            case ".tif": case ".tiff": return h.StartsWith("49492A00") || h.StartsWith("4D4D002A") || h.StartsWith("49492B00") || h.StartsWith("4D4D002B") ? 1 : 0;
            case ".bmp": return h.StartsWith("424D") ? 1 : 0;
            case ".mp3": return h.StartsWith("494433") || (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) || h.StartsWith("52494646") ? 1 : 0;
            case ".exe": case ".dll": return h.StartsWith("4D5A") || h.StartsWith("535A4444") ? 1 : 0;
            case ".cab": return h.StartsWith("4D534346") || h.StartsWith("49536328") ? 1 : 0;
            case ".pdf": return Encoding.ASCII.GetString(b, 0, Math.Min(n, 1024)).Contains("%PDF") ? 1 : 0;
            case ".zip": case ".jar": case ".docx": case ".xlsx": case ".pptx": return h.StartsWith("504B") || h.StartsWith("D0CF11E0") ? 1 : 0;
            case ".avi": case ".wav": return h.StartsWith("52494646") ? 1 : 0;
            case ".mp4": case ".m4a": case ".mov": return h.Length >= 16 && (h.Substring(8, 8) == "66747970" || h.Substring(8, 8) == "6D6F6F76" || h.Substring(8, 8) == "6D646174") ? 1 : 0;
            case ".mkv": return h.StartsWith("1A45DFA3") ? 1 : 0;
            case ".htm": case ".html": case ".xml": case ".h": case ".txt": case ".js": case ".json": case ".cfg": case ".svg": case ".fx": case ".css": case ".cpp": case ".jsx": case ".md": case ".properties": case ".glsl": case ".ini": case ".log": case ".py": case ".lua": return Text(b, n) ? 1 : 0;
        }
        return -1;
    }
    public static string Go(string ordner, bool verschieben) {
        string ziel = ordner + " (falscher Inhalt)"; var z = new SortedDictionary<string, long[]>(); long[] s = new long[8]; var liste = new List<string>(); int fehler = 0;
        var alle = new List<string>(Directory.EnumerateFiles(@"\\?\" + ordner, "*", SearchOption.AllDirectories)); byte[] b = new byte[4096];
        foreach (string f in alle) {
            int n = 0, r; long len; string e = Path.GetExtension(f).ToLowerInvariant();
            try { using (var fs = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1)) { len = fs.Length; Array.Clear(b, 0, 4096); int x; while (n < 4096 && (x = fs.Read(b, n, 4096 - n)) > 0) n += x; } } catch (Exception) { fehler++; continue; }
            r = n == 0 ? -1 : Pruefe(e, b, n);
            // Auch bei unbekannter Endung: ein Anfang nur aus Nullen in groesseren Dateien ist kein Beweis, daher nur zaehlen
            int k = r == 1 ? 0 : r == 0 ? 1 : 2; s[k]++; s[k + 3] += len; long[] a; if (r >= 0) { if (!z.TryGetValue(e, out a)) z[e] = a = new long[2]; a[k]++; }
            if (r == 0) { string rel = f.Substring(4 + ordner.Length + 1); liste.Add("\"" + rel + "\";" + len + ";" + Hex(b, 12)); if (verschieben) { string nz = @"\\?\" + ziel + "\\" + rel; try { Directory.CreateDirectory(nz.Substring(0, nz.LastIndexOf('\\'))); if (File.Exists(nz)) { fehler++; continue; } File.Move(f, nz); } catch (Exception) { fehler++; } } }
        }
        if (liste.Count > 0) File.WriteAllText(@"\\?\" + ziel + "_Liste.csv", "Datei;Bytes;Anfang\r\n" + string.Join("\r\n", liste.ToArray()), new UTF8Encoding(true));
        var o = new StringBuilder(); o.AppendFormat("{0} Dateien: Anfang passt {1} ({2:N1} GB), passt nicht {3} ({4:N1} GB), nicht pruefbar {5} ({6:N1} GB), Fehler {7}\r\n", alle.Count, s[0], s[3] / 1073741824.0, s[1], s[4] / 1073741824.0, s[2], s[5] / 1073741824.0, fehler);
        foreach (var q in z) o.AppendFormat("{0}: Anfang passt {1}, passt nicht {2}\r\n", q.Key, q.Value[0], q.Value[1]); return o.ToString();
    }
}
'@
[Inhalt]::Go($Ordner, [bool]$Verschieben)
