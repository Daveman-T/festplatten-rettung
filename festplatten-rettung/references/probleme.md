# Probleme und Deutung

## Dateien im Zielordner

| Datei | Bedeutung |
|---|---|
| `P1_Abbild.img` | Abbild der Partition. Nicht gelesene Stellen und Nullen belegen keinen Platz, die angezeigte Größe täuscht also. |
| `P1_Karte.bin` | Zustand je 64-KB-Block: 0 offen, 1 gesichert, 2 und 3 Lesefehler, 4 teilweise gelesen, 5 und 6 vorerst übersprungen. Ohne sie ist das Abbild nicht fortsetzbar. |
| `P1_Status.txt` | Fortschritt. Am Ende steht `LAEUFT`, `WARTET` oder `ERGEBNIS: …`. |
| `P1_Abbruch.txt` | Grund, falls ein Schritt abgebrochen wurde. |
| `P1_STOPP.txt` | Selbst anlegen, um anzuhalten. Vor dem Fortsetzen wieder löschen. Solange sie da ist, werden weitere Schritte dieser Partition übersprungen. |
| `Quelle.txt` | Modell und Größe der Platte. Verhindert, dass versehentlich eine andere Platte in dasselbe Abbild geschrieben wird. |

## Platte hängt nach ein paar Minuten

Oft liest nicht das Programm zu viel, sondern Windows versucht laufend, eine defekte Partition einzubinden. Zeichen dafür sind viele Meldungen `disk 7`, `disk 153`, `Ntfs 50` oder `UASPStor 129` im Systemprotokoll, auch wenn gerade nichts kopiert wird. Abhilfe: `-Ruhigstellen`.

Rückgängig machen, in einer PowerShell als Administrator (`<Nr>` vorher mit `platten-anzeigen.ps1` prüfen):

```powershell
Set-Disk -Number <Nr> -IsOffline $false
```

```powershell
Set-Disk -Number <Nr> -IsReadOnly $false
```

Bei einer defekten Platte ist es besser, beides so zu lassen.

## Platte wird gar nicht mehr erkannt

1. Ist sie auch nicht zu hören: Netzteil, Steckdose und Kabel prüfen.
2. Strom und USB abziehen, eine Minute warten, andere USB-Buchse direkt am Rechner nehmen, dann den Strom einschalten.
3. Adapter samt Netzteil gegen einen nachweislich funktionierenden tauschen. Hängt der an der Zielplatte, vorher alle Programme beenden und den Rechner mit `shutdown /s /t 0` ganz herunterfahren. Fragt Windows danach nach Formatieren, abbrechen: Manche Adapter sprechen Platten anders an, zurücktauschen genügt.
4. Läuft die Platte immer wieder an und wird auch am zweiten Adapter nicht erkannt, ist sie selbst defekt. Strom abziehen und aufhören. Fehlt noch Wichtiges, bleibt das Labor.

Nach jedem Umstecken zuerst prüfen, ob auf der Zielplatte alles da ist (Anzahl, Größe, Stichproben).

## Sehr langsam

- Unter 1 MB/s mit steigender Fehlerzahl: Die Platte wiederholt jeden Lesevorgang intern. Mit der Stopp-Datei anhalten und erst andere Bereiche holen.
- Gleichmäßig 30 bis 40 MB/s: vermutlich USB 2.0. Anderen Anschluss oder anderes Kabel versuchen, aber nicht während eines Laufs umstecken.
- Schon bei gesunden Bereichen starke Schwankungen: Netzteil und Kabel prüfen, bevor man der Platte die Schuld gibt.

## Häufige Fehlercodes

| Code | Bedeutung |
|---|---|
| 5 | Zugriff verweigert: nicht als Administrator gestartet |
| 21 | Gerät nicht bereit |
| 23 | Defekte Stelle (Prüfsummenfehler) |
| 121 | Zeitüberschreitung: Die Platte antwortet an dieser Stelle zu langsam |
| 51 (Meldung `disk 51` im Systemprotokoll) | Schreiben fehlgeschlagen, oft nach Abziehen im laufenden Betrieb: Zielplatte prüfen |
| 1117 | E/A-Gerätefehler: Die Platte hat sich meist aufgehängt |

## Grenzen der Programme

- Herausholen mit Namen geht nur bei NTFS, ohne BitLocker. Mit EFS verschlüsselte Dateien werden nur im Bericht markiert.
- Bei gelöschten Dateien, deren Verzeichniseintrag die Lage nicht mehr enthält, ist die Größe 0. Sie fehlen im Ergebnis.
- "Gespeichert" heißt nicht "geprüft": Bei gelöschten Dateien kann der Platz inzwischen von einer anderen, ebenfalls gelöschten Datei benutzt worden sein. Wichtige Dateien immer öffnen.
- Nach einem Ausfall wird die Platte über das Modell wiedergefunden. Sind zwei Platten gleichen Modells angeschlossen, bricht das Programm ab. Dann eine abstecken oder `-Modell` genauer angeben.
