# Prueft platte-sichern.ps1 mit kuenstlichen Platten samt simulierten Defekten. Beruehrt keine echte Platte, dauert unter einer Minute.
$ErrorActionPreference = 'Stop'
$t = Join-Path ([IO.Path]::GetTempPath()) ('rettungstest-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $t); $sicher = Join-Path $PSScriptRoot 'platte-sichern.ps1'; $sha = [Security.Cryptography.SHA256]::Create(); $alle = $true
function Test-Punkt([string]$Name, [bool]$Ok) { if (-not $Ok) { $script:alle = $false }; "{0,-6} {1}" -f $(if ($Ok) { 'OK' } else { 'FEHLER' }), $Name }
function Get-Summe([byte[]]$B, [int]$Ab, [int]$Laenge) { [BitConverter]::ToString($sha.ComputeHash($B, $Ab, $Laenge)) }
function Test-Karte([string]$Ordner, [int[]]$Soll) { $k = [IO.File]::ReadAllBytes("$t\$Ordner\P1_Karte.bin"); (@(0..($k.Length - 1) | Where-Object { $k[$_] -ne 0 }) -join ',') -eq ($Soll -join ',') }
try {
    $basis = 1MB; $groesse = 60MB + 8192   # absichtlich kein Vielfaches von 64 KB
    $q = New-Object byte[] (72MB); (New-Object Random 7).NextBytes($q); [Array]::Clear($q, 0, 1MB)
    [Text.Encoding]::ASCII.GetBytes('EFI PART').CopyTo($q, 512); [BitConverter]::GetBytes([long]2).CopyTo($q, 584); [BitConverter]::GetBytes([int]128).CopyTo($q, 592); [BitConverter]::GetBytes([int]128).CopyTo($q, 596)
    # Partition 2 steht absichtlich zuerst in der Tabelle
    $q[1024] = 1; [BitConverter]::GetBytes([long](64MB / 512)).CopyTo($q, 1056); [BitConverter]::GetBytes([long](68MB / 512 - 1)).CopyTo($q, 1064)
    $q[1152] = 1; [BitConverter]::GetBytes([long]($basis / 512)).CopyTo($q, 1184); [BitConverter]::GetBytes([long](($basis + $groesse) / 512 - 1)).CopyTo($q, 1192)
    [Array]::Clear($q, $basis + 20MB, 2MB); [IO.File]::WriteAllBytes("$t\gpt.bin", $q)
    $defekt = @([long](10MB + 4096), [long]8192, [long]30MB, [long]1MB, [long](60MB + 4096), [long]4096)
    $soll = New-Object byte[] $groesse; [Array]::Copy($q, $basis, $soll, 0, $groesse); for ($i = 0; $i -lt $defekt.Count; $i += 2) { [Array]::Clear($soll, [int]$defekt[$i], [int]$defekt[$i + 1]) }

    # Anhalten, fortsetzen mit Ausfall, fein nachlesen: am Ende duerfen nur die Defekte fehlen
    [void](New-Item -ItemType Directory "$t\a"); [IO.File]::WriteAllText("$t\a\P1_STOPP.txt", '')
    & $sicher -TestQuelle "$t\gpt.bin" -TestDefekt $defekt -Ziel "$t\a" -Auftrag '1:Grob' 6>$null
    Test-Punkt 'Stopp-Datei haelt an' ((Get-Content "$t\a\P1_Status.txt" -Raw) -match 'ANGEHALTEN')
    Remove-Item "$t\a\P1_STOPP.txt"
    & $sicher -TestQuelle "$t\gpt.bin" -TestDefekt $defekt -TestAusfall 25MB -Ziel "$t\a" -Auftrag '1:Grob,1:Fein,2:Grob' 6>$null
    $ist = [IO.File]::ReadAllBytes("$t\a\P1_Abbild.img")
    Test-Punkt 'Inhalt nach Ausfall und Feinlesen' ($ist.Length -eq $groesse -and (Get-Summe $ist 0 $groesse) -eq (Get-Summe $soll 0 $groesse))
    $p2 = [IO.File]::ReadAllBytes("$t\a\P2_Abbild.img"); Test-Punkt 'Partitionen nach Lage sortiert' ($p2.Length -eq 4MB -and (Get-Summe $p2 0 4MB) -eq (Get-Summe $q 64MB 4MB))

    # Ganze Platte (Partition 0), Stichproben, einzelner Bereich
    & $sicher -TestQuelle "$t\gpt.bin" -Ziel "$t\g" -Auftrag '0:Grob' 6>$null
    Test-Punkt 'Ganze Platte' ((Get-Summe ([IO.File]::ReadAllBytes("$t\g\P0_Abbild.img")) 0 72MB) -eq (Get-Summe $q 0 72MB))
    & $sicher -TestQuelle "$t\gpt.bin" -Ziel "$t\s" -Auftrag '1:Stichprobe' 6>$null
    $k = [IO.File]::ReadAllBytes("$t\s\P1_Karte.bin"); Test-Punkt 'Stichproben' ($k[64] -eq 1 -and $k[79] -eq 1 -and $k[80] -eq 0 -and $k[128] -eq 1)
    & $sicher -TestQuelle "$t\gpt.bin" -TestDefekt $defekt -Ziel "$t\r" -Auftrag '1:0.015625-0.03125' 6>$null
    Test-Punkt 'Einzelner Bereich' (Test-Karte 'r' (@(0..15) + @(256..511)))

    # Zu langsame Reststellen werden aufgegeben, der naechste Auftrag laeuft weiter
    & $sicher -TestQuelle "$t\gpt.bin" -TestDefekt $defekt -Ziel "$t\l" -GeduldMinuten 0 -Auftrag '1:Fein,2:Grob' 6>$null
    Test-Punkt 'Aufgeben bei zu langsamen Reststellen' ((Get-Content "$t\l\P1_Status.txt" -Raw) -match 'zu langsam' -and (Get-Content "$t\l\P2_Status.txt" -Raw) -match 'FERTIG')

    # MBR mit einer primaeren und einer logischen Partition
    $m = New-Object byte[] (12MB); (New-Object Random 9).NextBytes($m); [Array]::Clear($m, 0, 1MB); $m[510] = 0x55; $m[511] = 0xAA
    $m[450] = 7; [BitConverter]::GetBytes([uint32]2048).CopyTo($m, 454); [BitConverter]::GetBytes([uint32](4MB / 512)).CopyTo($m, 458)
    $m[466] = 15; [BitConverter]::GetBytes([uint32](6MB / 512)).CopyTo($m, 470); [BitConverter]::GetBytes([uint32](6MB / 512)).CopyTo($m, 474)
    [Array]::Clear($m, 6MB, 512); $m[6MB + 510] = 0x55; $m[6MB + 511] = 0xAA; $m[6MB + 450] = 7; [BitConverter]::GetBytes([uint32]2048).CopyTo($m, 6MB + 454); [BitConverter]::GetBytes([uint32](3MB / 512)).CopyTo($m, 6MB + 458)
    [IO.File]::WriteAllBytes("$t\mbr.bin", $m); & $sicher -TestQuelle "$t\mbr.bin" -Ziel "$t\m" -Auftrag '1:Grob,2:Grob' 6>$null
    $m1 = [IO.File]::ReadAllBytes("$t\m\P1_Abbild.img"); $m2 = [IO.File]::ReadAllBytes("$t\m\P2_Abbild.img")
    Test-Punkt 'MBR mit logischem Laufwerk' ($m1.Length -eq 4MB -and $m2.Length -eq 3MB -and (Get-Summe $m1 0 4MB) -eq (Get-Summe $m 1MB 4MB) -and (Get-Summe $m2 0 3MB) -eq (Get-Summe $m 7MB 3MB))

    # NTFS: Inhaltsverzeichnis bei 32 und 48 MB, Belegungskarte bei 56 MB, belegt sind Cluster 0-15, 8192-8447 und 10000-10099
    [Text.Encoding]::ASCII.GetBytes('NTFS    ').CopyTo($q, $basis + 3); $q[$basis + 11] = 0; $q[$basis + 12] = 2; $q[$basis + 13] = 8; [BitConverter]::GetBytes([long]8192).CopyTo($q, $basis + 48); $q[$basis + 64] = 0xF6
    $r = $basis + 32MB; [Array]::Clear($q, $r, 8192); [Text.Encoding]::ASCII.GetBytes('FILE').CopyTo($q, $r); $q[$r + 4] = 48; $q[$r + 6] = 3; $q[$r + 48] = 1; $q[$r + 510] = 1; $q[$r + 1022] = 1; $q[$r + 20] = 56
    $q[$r + 56] = 0x80; $q[$r + 60] = 80; $q[$r + 64] = 1; $q[$r + 88] = 64; $r6 = $r + 6144; [Array]::Copy($q, $r, $q, $r6, 1024)
    ([byte[]](0x22, 0, 1, 0, 0x20, 0x22, 0, 2, 0, 0x10, 0)).CopyTo($q, $r + 120); ([byte[]](0x21, 1, 0, 0x38, 0)).CopyTo($q, $r6 + 120)
    foreach ($x in $r, $r6) { for ($i = 0; $i -lt 4; $i++) { $q[$x + 136 + $i] = 0xFF } }
    $bm = $basis + 56MB; [Array]::Clear($q, $bm, 4096); foreach ($c in (0..15) + (8192..8447) + (10000..10099)) { $j = $bm + [math]::Floor($c / 8); $q[$j] = $q[$j] -bor (1 -shl ($c % 8)) }
    [IO.File]::WriteAllBytes("$t\ntfs.bin", $q); $verz = @(0..15) + @(512..527) + @(768..799) + @(896)
    & $sicher -TestQuelle "$t\ntfs.bin" -Ziel "$t\v" -Auftrag '1:Verzeichnis' 6>$null; Test-Punkt 'NTFS: nur Inhaltsverzeichnis' (Test-Karte 'v' $verz)
    & $sicher -TestQuelle "$t\ntfs.bin" -TestAusfall (10000 * 4096) -Ziel "$t\b" -Auftrag '1:Belegt' 6>$null; Test-Punkt 'NTFS: nur belegte Bereiche' (Test-Karte 'b' (@(0..15) + @(512..527) + @(625..631) + @(768..799) + @(896)))
    & $sicher -TestQuelle "$t\ntfs.bin" -TestDefekt ([long](49MB + 4096)), ([long]4096) -Ziel "$t\u" -Auftrag '1:Verzeichnis' 6>$null
    Test-Punkt 'Defekt im Verzeichnis wird gemeldet' ((Get-Content "$t\u\P1_Status.txt" -Raw) -match 'VERZEICHNIS UNVOLLSTAENDIG: 64 KB' -and (Get-Content "$t\v\P1_Status.txt" -Raw) -match 'VERZEICHNIS FERTIG')
    & $sicher -TestQuelle "$t\ntfs.bin" -TestDefekt ([long]32MB), ([long]4096) -Ziel "$t\w" -Auftrag '1:Verzeichnis' 6>$null
    Test-Punkt 'Unlesbarer Verzeichnisanfang wird gemeldet' ((Get-Content "$t\w\P1_Status.txt" -Raw) -match 'VERZEICHNIS NICHT LESBAR')

    & $sicher -TestQuelle "$t\ntfs.bin" -TestDefekt ([long]56MB), ([long]4096) -Ziel "$t\k" -Auftrag '1:Belegt' 6>$null; $k = [IO.File]::ReadAllBytes("$t\k\P1_Karte.bin")
    Test-Punkt 'Unlesbare Belegungskarte: alles lesen statt aufgeben' ((Get-Content "$t\k\P1_Status.txt" -Raw) -match 'BELEGTE BEREICHE FERTIG' -and $k[896] -eq 4 -and @($k | Where-Object { $_ -ne 1 }).Count -eq 1)

    # Aufhaenger mitten beim Nachlesen in 4 KB: Der Block darf danach nicht als defekt abgehakt sein
    & $sicher -TestQuelle "$t\gpt.bin" -TestDefekt $defekt -TestAusfall (10MB + 16384) -Ziel "$t\x" -Auftrag '1:Fein' 6>$null; $ist = [IO.File]::ReadAllBytes("$t\x\P1_Abbild.img")
    Test-Punkt 'Aufhaenger beim Feinlesen kostet keine Daten' ((Get-Summe $ist 0 $groesse) -eq (Get-Summe $soll 0 $groesse))

    # Fehlende Partition: sofort abbrechen statt eine Stunde warten, der naechste Auftrag laeuft weiter
    $uhr = [Diagnostics.Stopwatch]::StartNew(); & $sicher -TestQuelle "$t\gpt.bin" -Ziel "$t\n" -Auftrag '7:Grob,2:Grob' 6>$null
    Test-Punkt 'Fehlende Partition wird sofort gemeldet' ($uhr.Elapsed.TotalSeconds -lt 9 -and (Get-Content "$t\n\P7_Abbruch.txt" -Raw) -match 'nicht gefunden' -and (Get-Content "$t\n\P7_Status.txt" -Raw) -match 'ERGEBNIS: ABGEBROCHEN' -and (Get-Content "$t\n\P2_Status.txt" -Raw) -match 'FERTIG')
    # USB-Adapter teilen den Namen in Hersteller (8 Zeichen) und Produkt
    Test-Punkt 'Modellname wird erkannt' ([Imager]::Passt('ABC WD40 XYZ-1', 'abc wd40 xyz') -and [Imager]::Passt('ABCDEFGH IJK-1', 'ABCDEFGHIJK') -and [Imager]::Passt('Marke   Modell 5', 'Marke Modell 5') -and -not [Imager]::Passt('Marke Modell 5', 'Modell 6') -and -not [Imager]::Passt('Marke', ' '))
    if ($alle) { 'ALLE TESTS BESTANDEN' } else { 'ES GAB FEHLER, das Programm nicht an einer echten Platte verwenden.'; exit 1 }
} finally { Remove-Item -LiteralPath $t -Recurse -Force }
