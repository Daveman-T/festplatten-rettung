# Prueft altdaten-suchen.ps1, altdateien-herausholen.ps1 und inhalt-pruefen.ps1 an einem kuenstlichen Abbild. Beruehrt keine echte Platte.
$ErrorActionPreference = 'Stop'
$t = Join-Path ([IO.Path]::GetTempPath()) ('rettungstest-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory "$t\a"); $sha = [Security.Cryptography.SHA256]::Create(); $alle = $true; $zufall = New-Object Random 5
function Test-Punkt([string]$Name, [bool]$Ok) { if (-not $Ok) { $script:alle = $false }; "{0,-6} {1}" -f $(if ($Ok) { 'OK' } else { 'FEHLER' }), $Name }
function Get-Summe([byte[]]$B) { [BitConverter]::ToString($sha.ComputeHash($B)) }
function Get-Zufall([int]$N) { $b = New-Object byte[] $N; $zufall.NextBytes($b); for ($i = 0; $i -lt $N; $i++) { if ($b[$i] -eq 255) { $b[$i] = 1 } }; , $b }
function Get-Zahl([long]$Wert, [int]$Bytes, [switch]$Klein) { $b = New-Object byte[] $Bytes; for ($i = 0; $i -lt $Bytes; $i++) { $k = if ($Klein) { $i } else { $Bytes - 1 - $i }; $b[$k] = [byte](($Wert -shr (8 * $i)) -band 255) }; , $b }
function Join-Teile { $m = New-Object IO.MemoryStream; foreach ($x in $args) { [byte[]]$y = if ($x -is [string]) { [Text.Encoding]::ASCII.GetBytes($x) } else { $x }; $m.Write($y, 0, $y.Length) }; , $m.ToArray() }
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
    if ($alle) { 'ALLE TESTS BESTANDEN' } else { 'ES GAB FEHLER, diese Programme nicht verwenden.'; exit 1 }
} finally { Remove-Item -LiteralPath $t -Recurse -Force }
