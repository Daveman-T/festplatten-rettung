# Prueft dateien-herausholen.ps1, altdaten-suchen.ps1, altdateien-herausholen.ps1 und inhalt-pruefen.ps1 an einem kuenstlichen Abbild. Beruehrt keine echte Platte.
$ErrorActionPreference = 'Stop'
$t = Join-Path ([IO.Path]::GetTempPath()) ('rettungstest-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory "$t\a"); $sha = [Security.Cryptography.SHA256]::Create(); $alle = $true; $zufall = New-Object Random 5
function Test-Punkt([string]$Name, [bool]$Ok) { if (-not $Ok) { $script:alle = $false }; "{0,-6} {1}" -f $(if ($Ok) { 'OK' } else { 'FEHLER' }), $Name }
function Get-Summe([byte[]]$B) { [BitConverter]::ToString($sha.ComputeHash($B)) }
function Get-Zufall([int]$N) { $b = New-Object byte[] $N; $zufall.NextBytes($b); for ($i = 0; $i -lt $N; $i++) { if ($b[$i] -eq 255) { $b[$i] = 1 } }; , $b }
function Get-Zahl([long]$Wert, [int]$Bytes, [switch]$Klein) { $b = New-Object byte[] $Bytes; for ($i = 0; $i -lt $Bytes; $i++) { $k = if ($Klein) { $i } else { $Bytes - 1 - $i }; $b[$k] = [byte](($Wert -shr (8 * $i)) -band 255) }; , $b }
function Join-Teile { $m = New-Object IO.MemoryStream; foreach ($x in $args) { [byte[]]$y = if ($x -is [string]) { [Text.Encoding]::ASCII.GetBytes($x) } else { $x }; if ($null -ne $y) { $m.Write($y, 0, $y.Length) } }; , $m.ToArray() }
function New-Kasten([string]$Typ, [byte[]]$Inhalt) { , (Join-Teile (Get-Zahl ($Inhalt.Length + 8) 4) $Typ $Inhalt) }
function New-Vob([int]$Pakete) { $m = New-Object IO.MemoryStream; $kopf = [byte[]](0, 0, 1, 0xBA, 0x44, 0, 4, 0, 4, 1, 1, 0x89, 0xC3, 0xF8, 0, 0, 1, 0xE0, 7, 0xEC); $inh = Get-Zufall 2028; for ($i = 0; $i -lt $Pakete; $i++) { $inh[0] = $i -band 127; $m.Write($kopf, 0, 20); $m.Write($inh, 0, 2028) }; , $m.ToArray() }
try {
    $d = [ordered]@{}
    $d['mp4'] = Join-Teile (New-Kasten 'ftyp' (Join-Teile 'isom' (Get-Zahl 512 4) 'isom')) (New-Kasten 'mdat' (Get-Zufall 300001)) (New-Kasten 'moov' (Get-Zufall 5000))
    $bild = Get-Zufall 9000
    $d['jpg'] = Join-Teile ([byte[]](0xFF, 0xD8, 0xFF, 0xE0, 0, 16)) (Get-Zufall 14) ([byte[]](0xFF, 0xDA, 0, 8)) (Get-Zufall 6) $bild ([byte[]](0xFF, 0xD9))
    $d['png'] = Join-Teile ([byte[]](0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10)) (Get-Zahl 13 4) 'IHDR' (Get-Zufall 17) (Get-Zahl 7000 4) 'IDAT' (Get-Zufall 7004) (Get-Zahl 0 4) 'IEND' (Get-Zufall 4)
    $d['avi'] = Join-Teile 'RIFF' (Get-Zahl 200040 4 -Klein) 'AVI ' 'LIST' (Get-Zahl 200004 4 -Klein) 'movi' (Get-Zufall 200000) 'idx1' (Get-Zahl 16 4 -Klein) (Get-Zufall 16)
    $d['mkv'] = Join-Teile ([byte[]](0x1A, 0x45, 0xDF, 0xA3, 0x84)) (Get-Zufall 4) ([byte[]](0x18, 0x53, 0x80, 0x67, 0x01)) (Get-Zahl 150012 7) ([byte[]](0x1F, 0x43, 0xB6, 0x75, 0x01)) (Get-Zahl 150000 7) (Get-Zufall 150000)
    $d['vob1'] = New-Vob 601; $d['vob2'] = New-Vob 601
    $m = New-Object IO.MemoryStream; $x = [byte[]](0x46, 0x4C, 0x56, 1, 5, 0, 0, 0, 9, 0, 0, 0, 0); $m.Write($x, 0, 13); for ($i = 0; $i -lt 150; $i++) { $x = Join-Teile ([byte[]]@(9)) (Get-Zahl 500 3) (New-Object byte[] 7) (Get-Zufall 500) (Get-Zahl 511 4); $m.Write($x, 0, $x.Length) }; $d['flv'] = $m.ToArray()
    $m = New-Object IO.MemoryStream; $x = Get-Zufall 188; $x[0] = 0x47; for ($i = 0; $i -lt 6000; $i++) { $x[1] = $i -band 127; $m.Write($x, 0, 188) }; $d['ts'] = $m.ToArray()
    $d['luecke'] = Join-Teile (New-Kasten 'ftyp' (Join-Teile 'isom' (Get-Zahl 512 4) 'isom')) (New-Kasten 'mdat' (Get-Zufall 400003)) (New-Kasten 'moov' (Get-Zufall 5000))

    # Alles hintereinander an 4-KB-Grenzen, dazu eine alte Ordnerliste
    $img = New-Object byte[] (8MB); $pos = 1MB; $ort = @{}
    foreach ($k in $d.Keys) { if ($k -eq 'luecke') { $pos = [int]([math]::Ceiling($pos / 65536) * 65536) }; $ort[$k] = $pos; $d[$k].CopyTo($img, $pos); $pos = [int]([math]::Ceiling(($pos + $d[$k].Length) / 4096) * 4096) }
    $zeit = (Get-Date '2015-07-04 12:00:00').ToFileTimeUtc(); $i0 = 64KB; [Text.Encoding]::ASCII.GetBytes('INDX').CopyTo($img, $i0); $img[$i0 + 4] = 40; $img[$i0 + 6] = 9; $e = $i0 + 64
    foreach ($n in @('Urlaub 2015.mp4', $d['mp4'].Length), @('Hund.png', $d['png'].Length), @('Katze.png', $d['png'].Length)) {
        $l = 66 + 2 * $n[0].Length; $el = [int]([math]::Ceiling((16 + $l) / 8) * 8); (Get-Zahl 77 8 -Klein).CopyTo($img, $e); (Get-Zahl $el 2 -Klein).CopyTo($img, $e + 8); (Get-Zahl $l 2 -Klein).CopyTo($img, $e + 10); (Get-Zahl 5 8 -Klein).CopyTo($img, $e + 16)
        foreach ($o in 8, 16, 24, 32) { [BitConverter]::GetBytes([long]$zeit).CopyTo($img, $e + 16 + $o) }; foreach ($o in 40, 48) { (Get-Zahl $n[1] 8 -Klein).CopyTo($img, $e + 16 + $o) }
        $img[$e + 80] = $n[0].Length; $img[$e + 81] = 1; [Text.Encoding]::Unicode.GetBytes($n[0]).CopyTo($img, $e + 82); $e += $el
    }
    # Sektor-Endmarken wie bei NTFS setzen
    $img[$i0 + 40] = 7; for ($i = 1; $i -lt 9; $i++) { $p = $i0 + $i * 512 - 2; $img[$i0 + 40 + 2 * $i] = $img[$p]; $img[$i0 + 41 + 2 * $i] = $img[$p + 1]; $img[$p] = 7; $img[$p + 1] = 0 }
    $karte = New-Object byte[] 128; for ($i = 0; $i -lt 128; $i++) { $karte[$i] = 1 }
    $rest = [byte[]]$karte.Clone(); $karte[[int]($ort['luecke'] / 65536) + 2] = 2; [Array]::Clear($img, $ort['luecke'] + 131072, 65536)
    [IO.File]::WriteAllBytes("$t\a\P1_Abbild.img", $img); [IO.File]::WriteAllBytes("$t\a\P1_Karte.bin", $karte); [IO.File]::WriteAllBytes("$t\a\P1_RestKarte.bin", $rest)

    [void](& "$PSScriptRoot\altdaten-suchen.ps1" -Abbildordner "$t\a" -Partition 1)
    Test-Punkt 'Suche laeuft durch' ((Get-Content "$t\a\P1_Suche\Status.txt" -Raw) -match 'FERTIG')
    [void](& "$PSScriptRoot\altdateien-herausholen.ps1" -Abbildordner "$t\a" -Partition 1 -NurListe)
    Test-Punkt 'Nur Liste schreibt keine Dateien' ((Test-Path "$t\a\P1_Suche\AlteDateien.csv") -and -not (Test-Path "$t\z"))
    [void](& "$PSScriptRoot\altdateien-herausholen.ps1" -Abbildordner "$t\a" -Partition 1 -Ziel "$t\z")
    $f = @(Get-ChildItem "$t\z" -Recurse -File); $summen = @($f | ForEach-Object { Get-Summe ([IO.File]::ReadAllBytes($_.FullName)) })
    foreach ($k in $d.Keys) { if ($k -ne 'luecke') { Test-Punkt "Inhalt gleich: $k" ($summen -contains (Get-Summe $d[$k])) } }
    Test-Punkt 'Keine ueberzaehligen Dateien' ($f.Count -eq $d.Count)
    $u = "$t\z\Videos\Urlaub 2015.mp4"; Test-Punkt 'Name und Datum aus alter Ordnerliste' ((Test-Path $u) -and (Get-Item $u).LastWriteTimeUtc.ToFileTimeUtc() -eq $zeit)
    Test-Punkt 'Mehrdeutiger Name wird nicht vergeben' (-not ($f | Where-Object { $_.Name -in 'Hund.png', 'Katze.png' }) -and (Get-ChildItem "$t\z\Bilder" -Filter 'ohne Namen*.png'))
    Test-Punkt 'Datei mit Luecke getrennt abgelegt' (@(Get-ChildItem "$t\z\Videos (mit Luecken)" -ErrorAction SilentlyContinue).Count -eq 1)

    # Bereiche bekannter Dateien werden uebersprungen
    [Array]::Clear($rest, 0, 128); [IO.File]::WriteAllBytes("$t\a\P1_RestKarte.bin", $rest); [void](& "$PSScriptRoot\altdateien-herausholen.ps1" -Abbildordner "$t\a" -Partition 1 -Ziel "$t\y")
    Test-Punkt 'Bekannte Dateien werden uebersprungen' (-not (Test-Path "$t\y"))

    [void](New-Item -ItemType Directory "$t\i\u"); [IO.File]::WriteAllBytes("$t\i\u\gut.png", $d['png']); [IO.File]::WriteAllBytes("$t\i\u\falsch.png", $bild); [IO.File]::WriteAllText("$t\i\text.txt", 'Hallo Welt'); [IO.File]::WriteAllBytes("$t\i\kaputt.txt", $bild)
    [void](& "$PSScriptRoot\inhalt-pruefen.ps1" -Ordner "$t\i"); Test-Punkt 'Inhalt pruefen aendert ohne -Verschieben nichts' (@(Get-ChildItem "$t\i" -Recurse -File).Count -eq 4)
    [void](& "$PSScriptRoot\inhalt-pruefen.ps1" -Ordner "$t\i" -Verschieben); $w = "$t\i (falscher Inhalt)"
    Test-Punkt 'Falscher Inhalt wird aussortiert' ((Test-Path "$w\u\falsch.png") -and (Test-Path "$w\kaputt.txt") -and (Test-Path "$t\i\u\gut.png") -and (Test-Path "$t\i\text.txt") -and @(Get-ChildItem $w -Recurse -File).Count -eq 2)
    Test-Punkt 'Keine leere Liste ohne Treffer' $(Remove-Item "$t\i (falscher Inhalt)_Liste.csv"; [void](& "$PSScriptRoot\inhalt-pruefen.ps1" -Ordner "$t\i"); -not (Test-Path "$t\i (falscher Inhalt)_Liste.csv"))

    # Kleines NTFS: Verzeichnis in Block 1-2, Belegungskarte in Block 3. Beim ersten Lauf fehlen Block 2 (Verzeichnis) und Block 10 (mitten in gross.jpg)
    function New-Teil([int]$Typ, [byte[]]$Wert) { $l = [int]([math]::Ceiling((24 + $Wert.Length) / 8) * 8); $b = New-Object byte[] $l; $b[0] = $Typ; (Get-Zahl $l 4 -Klein).CopyTo($b, 4); (Get-Zahl $Wert.Length 4 -Klein).CopyTo($b, 16); $b[20] = 24; $Wert.CopyTo($b, 24); , $b }
    function New-Lauf([int]$Cluster, [int]$Anzahl, [long]$Bytes) { $b = New-Object byte[] 72; $b[0] = 0x80; $b[4] = 72; $b[8] = 1; $b[32] = 64; (Get-Zahl ($Anzahl - 1) 8 -Klein).CopyTo($b, 24); (Get-Zahl ($Anzahl * 4096) 8 -Klein).CopyTo($b, 40); foreach ($o in 48, 56) { (Get-Zahl $Bytes 8 -Klein).CopyTo($b, $o) }; $b[64] = 0x22; (Get-Zahl $Anzahl 2 -Klein).CopyTo($b, 65); (Get-Zahl $Cluster 2 -Klein).CopyTo($b, 67); , $b }
    function Set-Eintrag([int]$Nr, [string]$Name, [int]$Eltern, [int]$Art, [byte[]]$Daten) {
        $z8 = [BitConverter]::GetBytes([long]$zeit); $n = New-Object byte[] (66 + 2 * $Name.Length); (Get-Zahl $Eltern 6 -Klein).CopyTo($n, 0); $n[6] = 1; $n[64] = $Name.Length; $n[65] = 1; [Text.Encoding]::Unicode.GetBytes($Name).CopyTo($n, 66)
        $r = Join-Teile (New-Teil 0x10 (Join-Teile $z8 $z8 $z8 $z8 (New-Object byte[] 16))) (New-Teil 0x30 $n) $Daten ([byte[]](255, 255, 255, 255))
        $p = 64KB + $Nr * 1024; [Text.Encoding]::ASCII.GetBytes('FILE').CopyTo($v, $p); $v[$p + 4] = 48; $v[$p + 6] = 3; $v[$p + 16] = 1; $v[$p + 20] = 56; $v[$p + 22] = $Art; $r.CopyTo($v, $p + 56); $v[$p + 48] = 1; $v[$p + 510] = 1; $v[$p + 1022] = 1
    }
    $v = New-Object byte[] (2MB); [Text.Encoding]::ASCII.GetBytes('NTFS    ').CopyTo($v, 3); $v[12] = 2; $v[13] = 8; $v[48] = 16; $v[64] = 0xF6
    $gross = Get-Zufall 200000; $heil = Get-Zufall 30000; $weg = Get-Zufall 20000; $gross.CopyTo($v, 8 * 65536); $heil.CopyTo($v, 16 * 65536); $weg.CopyTo($v, 20 * 65536)
    Set-Eintrag 0 '$MFT' 5 1 (New-Lauf 16 32 131072); Set-Eintrag 5 '.' 5 3 @(); Set-Eintrag 6 '$Bitmap' 5 1 (New-Lauf 48 1 64)
    Set-Eintrag 24 'Bilder' 5 3 @(); Set-Eintrag 25 'klein.txt' 24 1 (New-Teil 0x80 ([Text.Encoding]::ASCII.GetBytes('Hallo Welt'))); Set-Eintrag 26 'gross.jpg' 24 1 (New-Lauf 128 49 200000); Set-Eintrag 27 'heil.bin' 5 1 (New-Lauf 256 8 30000)
    Set-Eintrag 28 'weg.bin' 24 0 (New-Lauf 320 5 20000); Set-Eintrag 90 'spaet.txt' 5 1 (New-Teil 0x80 ([Text.Encoding]::ASCII.GetBytes('erst nach dem Nachlesen')))
    foreach ($c in @(0) + (16..48) + (128..176) + (256..263)) { $j = 48 * 4096 + [math]::Floor($c / 8); $v[$j] = $v[$j] -bor (1 -shl ($c % 8)) }
    $k1 = New-Object byte[] 32; for ($i = 0; $i -lt 32; $i++) { $k1[$i] = 1 }; $k0 = [byte[]]$k1.Clone(); $k0[2] = 2; $k0[10] = 2; $v0 = [byte[]]$v.Clone(); foreach ($i in 2, 10) { [Array]::Clear($v0, $i * 65536, 65536) }
    $holen = "$PSScriptRoot\dateien-herausholen.ps1"; [void](New-Item -ItemType Directory "$t\n"); [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v0); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k0)
    [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\h"); $st = Get-Content "$t\h_Status.txt" -Raw; $g = "$t\h\Bilder\gross.jpg"
    Test-Punkt 'Vorhandene Dateien: Name, Ordner, Datum, Inhalt' ((Get-Summe ([IO.File]::ReadAllBytes("$t\h\heil.bin"))) -eq (Get-Summe $heil) -and [IO.File]::ReadAllText("$t\h\Bilder\klein.txt") -eq 'Hallo Welt' -and (Get-Item "$t\h\heil.bin").LastWriteTimeUtc.ToFileTimeUtc() -eq $zeit)
    Test-Punkt 'Datei mit Luecke steht in der Problemliste' ((Get-Content "$t\h_Probleme.csv" -Raw) -match 'gross\.jpg;200000;65536' -and (Test-Path "$t\h_Luecken.txt"))
    Test-Punkt 'Luecke im Verzeichnis wird gemeldet' ($st -match 'ACHTUNG: rund 64 Verzeichniseintraege')
    [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\h"); Test-Punkt 'Wiederholen ohne Neues aendert nichts' ((Get-Content "$t\h_Status.txt" -Raw) -match 'schon vorhanden 3, Schreibfehler 0' -and (Get-Content "$t\h_Probleme.csv" -Raw) -match 'gross\.jpg')
    [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k1)
    [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\h"); $st = Get-Content "$t\h_Status.txt" -Raw
    Test-Punkt 'Nach dem Nachlesen wird die Datei repariert' ((Get-Summe ([IO.File]::ReadAllBytes($g))) -eq (Get-Summe $gross) -and $st -match 'verbessert: 1' -and $st -match 'Schreibfehler 0' -and $st -notmatch 'ACHTUNG' -and (Test-Path "$t\h\spaet.txt"))
    [void](& $holen -Abbildordner "$t\n" -Partition 1 -Geloescht -Ziel "$t\d"); Test-Punkt 'Geloeschte Datei' ((Test-Path "$t\d\Bilder\weg.bin") -and (Get-Summe ([IO.File]::ReadAllBytes("$t\d\Bilder\weg.bin"))) -eq (Get-Summe $weg) -and (Test-Path "$t\n\P1_RestKarte.bin"))
    # Schaeden, die erst im Verzeichnis stecken: teilweise nachgelesener Block, zu kurze Laufliste, verlorene Ordner mit gleichen Dateinamen
    $teil = [byte[]]$v.Clone(); [Array]::Clear($teil, 10 * 65536 + 4096, 4096); $k4 = [byte[]]$k1.Clone(); $k4[10] = 4
    [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v0); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k0); [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\p")
    [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $teil); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k4); [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\p")
    $soll = [byte[]]$gross.Clone(); [Array]::Clear($soll, 131072 + 4096, 4096); Test-Punkt 'Teilweise Nachgelesenes kommt in die Datei' ((Get-Summe ([IO.File]::ReadAllBytes("$t\p\Bilder\gross.jpg"))) -eq (Get-Summe $soll) -and (Get-Content "$t\p_Probleme.csv" -Raw) -match 'gross\.jpg')
    $ganz = [byte[]]$v.Clone(); Set-Eintrag 27 'heil.bin' 5 1 (New-Lauf 256 4 30000)
    $eins = [Text.Encoding]::ASCII.GetBytes('Bild eins'); $zwei = [Text.Encoding]::ASCII.GetBytes('Bild zwei'); Set-Eintrag 29 'IMG_1.jpg' 100 1 (New-Teil 0x80 $eins); Set-Eintrag 30 'IMG_1.jpg' 101 1 (New-Teil 0x80 $zwei)
    [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k1); [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\q"); $pr = Get-Content "$t\q_Probleme.csv" -Raw
    Test-Punkt 'Gleiche Namen aus verlorenen Ordnern bleiben getrennt' ([IO.File]::ReadAllText("$t\q\_Ordner unbekannt\100\IMG_1.jpg") -eq 'Bild eins' -and [IO.File]::ReadAllText("$t\q\_Ordner unbekannt\101\IMG_1.jpg") -eq 'Bild zwei')
    [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $ganz); [void](& $holen -Abbildordner "$t\n" -Partition 1 -Ziel "$t\q")
    Test-Punkt 'Zu kurze Laufliste wird gemeldet und spaeter repariert' ($pr -match 'heil\.bin.*Laufliste zu kurz' -and (Get-Summe ([IO.File]::ReadAllBytes("$t\q\heil.bin"))) -eq (Get-Summe $heil))
    $k5 = [byte[]]$k1.Clone(); $k5[20] = 2; Set-Eintrag 28 'weg.bin' 24 0 (New-Lauf 320 17 69000); $lang = Get-Zufall 69000; $lang.CopyTo($v, 20 * 65536); [Array]::Clear($v, 20 * 65536, 65536); [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k5)
    [void](& $holen -Abbildordner "$t\n" -Partition 1 -Geloescht -Ziel "$t\e"); Test-Punkt 'Geloeschte Datei mit Luecke wird getrennt gespeichert' ((Test-Path "$t\e (mit Luecken)\Bilder\weg.bin") -and -not (Test-Path "$t\e\Bilder\weg.bin"))
    $k5[0] = 2; [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k5); $anf = (& $holen -Abbildordner "$t\n" -Partition 1 -NurListe) -join ' '; [Array]::Clear($v, 3, 8); [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v); $anf2 = (& $holen -Abbildordner "$t\n" -Partition 1 -NurListe) -join ' '
    Test-Punkt 'Ungelesener Anfang gilt nicht als "kein NTFS"' ($anf2 -match '^ANFANG NICHT GELESEN'); [IO.File]::WriteAllBytes("$t\n\P1_Karte.bin", $k1)
    $aus = (& $holen -Abbildordner "$t\a" -Partition 1 -NurListe) -join ' '; [Text.Encoding]::ASCII.GetBytes('-FVE-FS-').CopyTo($v, 3); [IO.File]::WriteAllBytes("$t\n\P1_Abbild.img", $v); $bl = (& $holen -Abbildordner "$t\n" -Partition 1 -NurListe) -join ' '
    Test-Punkt 'Verstaendliche Meldung ohne NTFS und bei BitLocker' ($aus -match '^KEIN NTFS' -and $bl -match '^BITLOCKER')
    if ($alle) { 'ALLE TESTS BESTANDEN' } else { 'ES GAB FEHLER, diese Programme nicht verwenden.'; exit 1 }
} finally { Remove-Item -LiteralPath $t -Recurse -Force }
