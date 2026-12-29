---
name: festplatten-rettung
license: PolyForm-Noncommercial-1.0.0
description: Führt Laien unter Windows Schritt für Schritt durch die Datenrettung von einer defekten oder formatierten Festplatte - prüfen, als Abbild auf eine gesunde Platte sichern, Dateien daraus wiederherstellen. Verwende diesen Skill immer, wenn jemand Daten von einer kaputten, langsamen, hängenden, nicht mehr lesbaren, als RAW gemeldeten oder versehentlich formatierten Festplatte, externen USB-Platte oder SSD retten will, wenn Kopieren mit E/A-Fehlern oder CRC-Fehlern abbricht, wenn Windows die Platte "reparieren" oder formatieren will oder wenn gelöschte Dateien zurückgeholt werden sollen, auch wenn das Wort Datenrettung nicht fällt. Also use for English requests about failing hard drives, disk imaging, bad sectors or recovering files on Windows. Nicht für normale Backups gesunder Platten oder vergessene Passwörter.
compatibility: Windows 10/11 mit PowerShell 5.1, Administratorrechte zum Lesen der defekten Platte, eine zweite gesunde NTFS-Platte mit genug freiem Platz
---

# Festplatten-Rettung unter Windows

Stand der Erprobung: Eine frühere Fassung wurde bei einer echten Rettung eingesetzt, diese allgemeine Fassung mit künstlichen Testplatten und an Abbildern geprüft. Sag das dem Nutzer, bevor er sich darauf verlässt.

## Worum es geht

Eine defekte Platte kann jederzeit ganz ausfallen, und jeder Lesevorgang belastet sie. Daraus folgt fast alles hier:

- **Erst sichern, dann retten.** Die Daten kommen einmal als Abbild auf eine gesunde Platte. Alles Weitere (Dateien herausholen, suchen, auswerten) läuft nur noch auf dem Abbild.
- **Nichts auf die defekte Platte schreiben.** Kein `chkdsk`, kein Formatieren, kein "Reparieren", auch wenn Windows es anbietet. Das kann genau die Verzeichnisse zerstören, die man noch braucht.
- **Das Leichte zuerst.** Gesunde, belegte Bereiche zuerst holen, beschädigte Stellen zuletzt. Wer sich an einem Defekt festbeißt, verliert womöglich alles andere.
- **Ehrlich bleiben.** Sag, was gesichert ist, was fehlt und was nur vermutet wird. Versprich keine Dateien, die noch nicht geöffnet oder geprüft wurden.

## Zuerst klären

1. **Wem gehört die Platte?** Hilf nur dem Eigentümer oder jemandem mit dessen Erlaubnis. Dateinamen und Inhalte sind privat: nur so weit ansehen, wie es die Rettung braucht, und nichts davon ins Netz geben.
2. **Klackert, schleift oder piept die Platte selbst, wurde sie nass oder ist sie gefallen?** Dann sofort vom Strom trennen und zu einem Datenrettungslabor raten. Weiterlesen kann die Oberfläche zerstören.
3. **Sind die Daten unersetzlich?** Dann nenne das Labor als sicherste Möglichkeit, bevor es losgeht. Die Entscheidung trifft der Nutzer. Hat er entschieden, nicht immer wieder davon anfangen.
4. **SSD mit gelöschten oder formatierten Daten?** Durch TRIM sind sie meist endgültig weg. Das vorher sagen.
5. **Verschlüsselt (BitLocker)?** Das Abbild lässt sich sichern, die Dateien aber erst mit dem Wiederherstellungsschlüssel lesen. Die Programme hier können das nicht.
6. **Gibt es eine gesunde Zielplatte** mit NTFS und mehr freiem Platz als belegte Daten auf der defekten? Fürs Abbild plus herausgeholte Dateien rund das Doppelte einplanen.

## Ablauf

Alle Programme liegen in `scripts/`. Lies vor dem ersten Einsatz den Kommentar am Anfang des jeweiligen Programms.

### 1. Platten sicher unterscheiden

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\platten-anzeigen.ps1
```

Das Programm ändert nichts. Nenne dem Nutzer Modell und Größe der defekten und der neuen Platte und lass ihn bestätigen, welche welche ist. Verlass dich nicht auf Laufwerksbuchstaben, Nummern oder Seriennummern: Buchstaben und Nummern ändern sich beim Neuanstecken, und manche USB-Adapter melden für jede Platte dieselbe Seriennummer. "Healthy" bei Windows bedeutet nicht, dass die Platte gesund ist, die gemeldeten Lesefehler sind aussagekräftiger.

Muss die neue Platte erst formatiert werden, dann nur nach ausdrücklicher Bestätigung mit Modell und Größe. Am sichersten ist es, die defekte Platte dabei abzustecken.

### 2. Programm testen

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\selbsttest.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\selbsttest-dateien.ps1
```

Beide dauern zusammen unter einer Minute und berühren keine echte Platte. Der erste prüft das Sichern, der zweite das Wiederherstellen alter Dateien. Schlägt ein Test fehl, die betroffenen Programme nicht verwenden.

### 3. Verzeichnis lesen

Zuerst nur das Inhaltsverzeichnis jeder Partition. Das dauert Minuten, belastet kaum und zeigt, was überhaupt da ist. Der Nutzer startet das Programm selbst und bestätigt die Administrator-Abfrage:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -NoExit -ExecutionPolicy Bypass -File "<Skill>\scripts\platte-sichern.ps1" -Modell "<Modell>" -Ziel "<X:\Abbild>" -Ruhigstellen -Auftrag 1:Verzeichnis,2:Verzeichnis'
```

`-Ruhigstellen` setzt die Platte in Windows auf offline und schreibgeschützt. Windows versucht sonst ständig, defekte Partitionen einzubinden, und das kann die Platte zum Hängen bringen. Erkläre vorher, dass die Laufwerke dadurch aus dem Explorer verschwinden und wie man es rückgängig macht (siehe `references/probleme.md`).

Danach zählen, ohne etwas zu schreiben:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\dateien-herausholen.ps1 -Abbildordner X:\Abbild -Partition 1 -NurListe
```

In diesem Stadium zählen fast alle Dateien als "nicht gelesen". Das ist normal, denn bisher ist nur das Verzeichnis da.

### 4. Vorhandene Dateien sichern

`Belegt` liest nur, was laut Verzeichnis benutzt ist. Gesunde Partitionen zuerst, die mit Defekten zuletzt, und Stichproben im freien Bereich gleich mit anhängen:

`-Auftrag 3:Belegt,2:Belegt,3:Stichprobe,2:Stichprobe,1:Stichprobe,1:Belegt`

- Ist die Partition nicht NTFS oder das Verzeichnis nicht lesbar: `1:Grob`, später `1:Fein`.
- Fehlt die Partitionstabelle: ganze Platte mit `0:Grob`. Danach helfen Werkzeuge wie TestDisk am Abbild weiter.
- Den Fortschritt zeigt `P<Nr>_Status.txt` im Zielordner. Diese Datei lesen, nicht die Platte abfragen, denn Abfragen können minutenlang hängen.

### 5. Freie Bereiche beurteilen

Nur nötig, wenn Dateien fehlen, gelöscht wurden oder die Platte formatiert war. Sind Stichproben leer (nur Nullen), lohnt sich der Bereich nicht. Enthalten sie Daten, den Bereich gezielt holen, zum Beispiel `1:3.5-560` (in GB). Zwischen zwei Stichproben können kleine Reste liegen, `Dicht` prüft genauer.

### 6. Dateien herausholen

Ab hier kann die defekte Platte abgesteckt werden.

1. Vorhandene Dateien: `dateien-herausholen.ps1 -Abbildordner … -Partition 1 -Ziel "X:\Gerettet\1"`
2. Gelöschte Dateien mit Namen: zusätzlich `-Geloescht` und ein eigener Zielordner. Teilweise überschriebene landen getrennt unter `(beschaedigt)`.
   Danach `inhalt-pruefen.ps1 -Ordner …` laufen lassen, zuerst ohne, dann mit `-Verschieben`. Der Platz gelöschter Dateien wird oft mehrfach benutzt, deshalb kann ein guter Teil fremden Inhalt haben. Das Programm verschiebt nur, es löscht nichts.
3. Alte Dateien ohne Verzeichniseintrag, vor allem nach einer Formatierung:
   - Bei NTFS muss Schritt 2 mindestens einmal ohne `-Muster` gelaufen sein (`-NurListe` genügt). Er schreibt `P1_RestKarte.bin`, damit bekannte Dateien nicht doppelt auftauchen.
   - `altdaten-suchen.ps1 -Abbildordner … -Partition 1` listet Dateianfänge und alte Ordnerlisten. Das liest den ganzen gesicherten Bereich und kann Stunden dauern, bei Bedarf mit `-VonGB`/`-BisGB` eingrenzen.
   - `altdateien-herausholen.ps1 -Abbildordner … -Partition 1 -NurListe` zeigt, was zu holen ist. Dann mit `-Ziel` speichern. Vorher freien Platz prüfen.

Die Länge einer alten Datei ergibt sich aus ihrem Aufbau, der Name aus alten Ordnerlisten mit genau gleicher Größe. Ist der Name nicht eindeutig, bleibt sie "ohne Namen". Lücken und vermutliche Schäden landen in eigenen Unterordnern. Erkannt werden avi, mp4/mov, mkv, mpg/vob, flv, ts, jpg, png, gif, psd, mp3, wav, pdf, zip und neue Office-Dateien, alte Office-Dateien, exe/dll und 7z. Für andere Arten (etwa RAW-Fotos) kann PhotoRec am Abbild helfen, den Download aber erst mit dem Nutzer absprechen.

Lass diese Läufe nacheinander laufen, nicht gleichzeitig: Alle lesen und schreiben auf derselben Zielplatte.

Zuerst mit `-Muster` an wenigen Dateien testen und sie öffnen oder mit einer vorhandenen Kopie vergleichen, dann alles.

### 7. Schwierige Stellen nachlesen

Erst wenn alles andere sicher ist: denselben Auftrag erneut starten oder `Fein` nehmen. Zähe Stellen können über eine Minute je MB brauchen, rechne das vorher hoch und nenne dem Nutzer eine ehrliche Zeit. Das Programm gibt nach 20 Minuten ohne nennenswerten Fortschritt auf (`-GeduldMinuten`). Mach das tagsüber, wenn jemand die Platte neu anstecken kann. Danach das Herausholen wiederholen, fertige Dateien werden übersprungen.

### 8. Abschluss

Berichte: wie viele Dateien und GB gerettet sind, welche beschädigt sind (`*_Probleme.csv`), was verloren ist. Lass den Nutzer Stichproben öffnen. Abbilder erst löschen, wenn der Eigentümer zufrieden ist, und nur nach Bestätigung. Die defekte Platte bis dahin aufheben und nicht weiterverwenden.

## So sprichst du mit dem Nutzer

Viele haben Angst um ihre Daten und wenig Technikwissen. Gib immer nur den nächsten Handgriff, sage wie lange es ungefähr dauert und woran er erkennt, dass etwas schiefläuft. Vor langen Läufen:

- Netzteil an, Deckel offen, Programmfenster offen lassen und nicht hineinklicken (ein Klick kann es anhalten).
- Ein kurzer Ton vom Computer heißt: Die Platte antwortet nicht. Strom der defekten Platte trennen, 30 Sekunden warten, wieder anstecken. Es geht von selbst weiter, das Programm wartet bis zu 12 Stunden.
- Klackern oder Schleifen von der Platte heißt: sofort vom Strom trennen und nicht weitermachen.

Lies `references/probleme.md`, wenn etwas hängt, abbricht, unerwartet langsam ist oder du die Statusangaben deuten musst.
