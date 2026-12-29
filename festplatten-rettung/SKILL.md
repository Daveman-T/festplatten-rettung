---
name: festplatten-rettung
license: PolyForm-Noncommercial-1.0.0
description: Führt Laien unter Windows Schritt für Schritt durch die Datenrettung von einer defekten oder formatierten Festplatte - prüfen, als Abbild auf eine gesunde Platte sichern, Dateien daraus wiederherstellen. Verwende diesen Skill immer, wenn jemand Daten von einer kaputten, langsamen, hängenden, nicht mehr lesbaren, als RAW gemeldeten oder versehentlich formatierten Festplatte, externen USB-Platte oder SSD retten will, wenn Kopieren mit E/A-Fehlern oder CRC-Fehlern abbricht, wenn Windows die Platte "reparieren" oder formatieren will oder wenn gelöschte Dateien zurückgeholt werden sollen, auch wenn das Wort Datenrettung nicht fällt. Also use for English requests about failing hard drives, disk imaging, bad sectors or recovering files on Windows. Nicht für normale Backups gesunder Platten oder vergessene Passwörter.
compatibility: Windows 10/11 mit PowerShell 5.1, Administratorrechte zum Lesen der defekten Platte, eine zweite gesunde NTFS-Platte mit genug freiem Platz
---

# Festplatten-Rettung unter Windows

Stand der Erprobung: Eine frühere Fassung wurde bei einer echten Rettung eingesetzt, diese allgemeine Fassung mit künstlichen Testplatten und an Abbildern geprüft. Sag das dem Nutzer, bevor er sich auf die Programme verlässt (im Notfall unten ist es unwichtig).

## Worum es geht

Eine defekte Platte kann jederzeit ganz ausfallen, und jeder Lesevorgang belastet sie. Daraus folgt fast alles hier:

- **Erst sichern, dann retten.** Die Daten kommen einmal als Abbild auf eine gesunde Platte. Alles Weitere (Dateien herausholen, suchen, auswerten) läuft nur noch auf dem Abbild.
- **Nichts auf die defekte Platte schreiben.** Kein `chkdsk`, kein Formatieren, kein "Reparieren", auch wenn Windows es anbietet. Das kann genau die Verzeichnisse zerstören, die man noch braucht.
- **Das Leichte zuerst.** Gesunde, belegte Bereiche zuerst holen, beschädigte Stellen zuletzt. Wer sich an einem Defekt festbeißt, verliert womöglich alles andere.
- **Ehrlich bleiben.** Sag, was gesichert ist, was fehlt und was nur vermutet wird. Versprich keine Dateien, die noch nicht geöffnet oder geprüft wurden.

## Notfall zuerst: Klackert, schleift oder piept die Platte selbst?

Dasselbe gilt, wenn sie nass wurde oder nach einem Sturz nicht mehr normal läuft. Hier endet der Ablauf: **Kein Programm starten, auch nicht `platten-anzeigen.ps1`.** Jedes weitere Anlaufen kann die Oberfläche zerstören. Sag in einer einzigen Antwort alles, was sofort nötig ist:

- USB-Kabel und, falls vorhanden, Netzteil abziehen. Fragt Windows nach Formatieren oder Reparieren: abbrechen.
- Nicht wieder anschließen, nicht öffnen, nicht schütteln, nicht ins Gefrierfach. Trocken und gepolstert aufbewahren, eine nasse Platte nicht selbst trocknen oder einschalten.
- Ein Datenrettungslabor ist der richtige Weg. Dort Sturz, Geräusch und bisherige Versuche ehrlich nennen und vorher schriftlich klären: Kosten der Untersuchung und der Rettung, Kosten ohne Erfolg, Versand. Nenne kein bestimmtes Labor als geprüft.
- In Ruhe nach anderen Kopien suchen: alte Handys, Speicherkarten, Cloud, Chats, Familie. Das geht ohne die Platte.

Lehnt der Nutzer das Labor ab, etwa wegen der Kosten: Die Platte abgeschaltet aufheben, so bleibt die Chance für später am besten erhalten. Hilf nicht dabei, eine klackernde Platte weiter auszulesen, sondern erkläre, dass das die Chancen des Labors zerstören kann.

Liegt ein Sturz länger zurück und lief die Platte danach normal und ohne Geräusche, geht es unten weiter, aber mit Hinweis auf das Risiko.

## Zuerst klären

1. **Wem gehört die Platte?** Hilf nur dem Eigentümer oder jemandem mit dessen Erlaubnis. Hat er es schon gesagt ("meine Platte"), nicht noch einmal fragen. Dateinamen und Inhalte sind privat: nur so weit ansehen, wie es die Rettung braucht, und nichts davon ins Netz geben.
2. **Geräusche, Nässe oder Sturz?** Wenn der Nutzer dazu nichts gesagt hat, frag danach (siehe Notfall).
3. **Sind die Daten unersetzlich?** Dann nenne das Labor als sicherste Möglichkeit, bevor es losgeht. Die Entscheidung trifft der Nutzer. Hat er entschieden, nicht immer wieder davon anfangen.
4. **SSD mit gelöschten oder formatierten Daten?** Durch TRIM sind sie meist endgültig weg. Das vorher sagen.
5. **Verschlüsselt (BitLocker)?** Zu erkennen am Schloss-Symbol im Explorer oder daran, dass Windows beim Anstecken ein Kennwort verlangt. Das Abbild lässt sich sichern, die Dateien aber erst mit dem Wiederherstellungsschlüssel lesen. Die Programme hier können das nicht.
6. **Gibt es eine gesunde Zielplatte** mit NTFS und mehr freiem Platz als belegte Daten auf der defekten? Fürs Abbild plus herausgeholte Dateien rund das Doppelte der **belegten** Daten einplanen, für alte und gelöschte Dateien mehr. Nach Schritt 3 mit der echten Menge nachrechnen. Reicht der Platz nicht, vorher sagen.

**Es gibt schon ein Abbild?** Dann entfallen die Schritte 1, 3, 4 und 7. Prüfe aber zuerst in `P1_Status.txt`, wie viel gesichert ist: Wurde nur das Verzeichnis oder nur Belegtes gelesen, fehlen gerade alte und gelöschte Daten, dann die Platte noch einmal anschließen und Schritt 5. Sonst weiter mit dem Selbsttest (Schritt 2) und Schritt 6. Liegt neben dem Abbild keine `P1_Karte.bin`, stammt es aus einem anderen Programm und passt nicht zu diesen Skripten.

## Ablauf

`<Skill>` steht für den vollen Pfad dieses Skill-Ordners, `X:` für die neue Platte. Immer volle Pfade verwenden. Alle Programme liegen in `scripts/`. Lies vor dem ersten Einsatz den Kommentar am Anfang des jeweiligen Programms.

### 1. Platten sicher unterscheiden

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<Skill>\scripts\platten-anzeigen.ps1" -ZielLaufwerk X
```

Das Programm ändert nichts. `-ZielLaufwerk` zeigt Dateisystem und freien Platz der neuen Platte, gib dort nie den Buchstaben der defekten an. Ist unklar, welcher Buchstabe zur neuen gehört, den Zusatz beim ersten Mal weglassen. Nenne dem Nutzer Modell und Größe der defekten und der neuen Platte und lass ihn bestätigen, welche welche ist. Verlass dich nicht auf Laufwerksbuchstaben, Nummern oder Seriennummern: Buchstaben und Nummern ändern sich beim Neuanstecken, und manche USB-Adapter melden für jede Platte dieselbe Seriennummer. "Healthy" bei Windows bedeutet nicht, dass die Platte gesund ist, die gemeldeten Lesefehler sind aussagekräftiger. Die Plattennummer in alten Meldungen kann inzwischen zu einer anderen Platte gehören.

Muss die neue Platte erst formatiert werden, dann nur nach ausdrücklicher Bestätigung mit Modell und Größe. Am sichersten ist es, die defekte Platte dabei abzustecken.

### 2. Programm testen

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<Skill>\scripts\selbsttest.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "<Skill>\scripts\selbsttest-dateien.ps1"
```

Beide dauern zusammen unter einer Minute und berühren keine echte Platte. Der erste prüft das Sichern, der zweite das Herausholen vorhandener, gelöschter und alter Dateien. Schlägt ein Test fehl, die betroffenen Programme nicht verwenden.

### 3. Verzeichnis lesen

Zuerst nur das Inhaltsverzeichnis jeder Partition. Das dauert Minuten, belastet kaum und zeigt, was überhaupt da ist. Der Nutzer startet das Programm selbst: Startmenü öffnen, "PowerShell" tippen, "Windows PowerShell" öffnen, die ganze Zeile einfügen, Enter drücken und die Windows-Abfrage mit "Ja" bestätigen. Setze vorher alle Pfade und den Namen fertig ein:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -NoExit -ExecutionPolicy Bypass -File "<Skill>\scripts\platte-sichern.ps1" -Modell "<Modell>" -Ziel "<X:\Abbild>" -Ruhigstellen -Auftrag 1:Verzeichnis'
```

- `<Modell>` ist der Name aus Schritt 1 oder ein eindeutiger Teil davon.
- Bei mehreren Partitionen alle mit Komma anhängen: `1:Verzeichnis,2:Verzeichnis`. 1 ist die vorderste auf der Platte, auch kleine Systempartitionen zählen mit. Nur Partitionen nennen, die `platten-anzeigen.ps1` zeigt.

`-Ruhigstellen` setzt die Platte in Windows auf offline und schreibgeschützt. Windows versucht sonst ständig, defekte Partitionen einzubinden, und das kann die Platte zum Hängen bringen. Erkläre vorher, dass die Laufwerke dadurch aus dem Explorer verschwinden und wie man es rückgängig macht (siehe `references/probleme.md`).

Lies danach `X:\Abbild\P1_Status.txt`. `VERZEICHNIS FERTIG` heißt lückenlos gelesen. Bei `VERZEICHNIS UNVOLLSTAENDIG` steht dahinter, was fehlt. Bei der Dateiliste fehlen womöglich Dateien, ohne dass sie irgendwo auftauchen: Sag das dem Nutzer. `Belegt` versucht diese Stellen später noch einmal genauer. Bei `VERZEICHNIS NICHT LESBAR` oder "Belegungskarte nicht gefunden" stattdessen `1:Grob`, später `1:Fein`. Dann zählen, ohne etwas zu schreiben:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<Skill>\scripts\dateien-herausholen.ps1" -Abbildordner "X:\Abbild" -Partition 1 -NurListe
```

In diesem Stadium zählen fast alle Dateien als "nicht gelesen". Das ist normal, denn bisher ist nur das Verzeichnis da. Vergleiche jetzt die Datenmenge mit dem freien Platz.

### 4. Vorhandene Dateien sichern

`Belegt` liest nur, was laut Verzeichnis benutzt ist. Der Befehl ist derselbe wie in Schritt 3, nur mit anderem Auftrag. Gib ihn dem Nutzer wieder vollständig:

```powershell
Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -NoExit -ExecutionPolicy Bypass -File "<Skill>\scripts\platte-sichern.ps1" -Modell "<Modell>" -Ziel "<X:\Abbild>" -Ruhigstellen -Auftrag 1:Belegt'
```

Bei mehreren Partitionen gesunde zuerst, die mit Defekten zuletzt: `3:Belegt,2:Belegt,1:Belegt`. Nur wenn Dateien fehlen, gelöscht wurden oder die Platte formatiert war, Stichproben im freien Bereich vor der defekten Partition einfügen: `2:Belegt,2:Stichprobe,1:Stichprobe,1:Belegt`.

- Ist die Partition nicht NTFS oder das Verzeichnis nicht lesbar: `1:Grob`, später `1:Fein`.
- Fehlt die Partitionstabelle: ganze Platte mit `0:Grob`. Danach helfen Werkzeuge wie TestDisk am Abbild weiter.
- Den Fortschritt zeigt `P<Nr>_Status.txt` im Zielordner. `ERGEBNIS: ABGEBROCHEN` nennt den Grund eines Abbruchs. Hat das Programm keine Statusdatei angelegt, lass dir den Text im Fenster nennen (meist fehlen Administratorrechte). Nur diese Datei lesen, nicht die Platte abfragen, denn Abfragen können minutenlang hängen.

### 5. Freie Bereiche beurteilen

Nur nötig, wenn Dateien fehlen, gelöscht wurden oder die Platte formatiert war. Sind Stichproben leer (nur Nullen), lohnt sich der Bereich nicht. Enthalten sie Daten, den Bereich gezielt holen, zum Beispiel `1:3.5-560` (in GB). Zwischen zwei Stichproben können kleine Reste liegen, `Dicht` prüft genauer.

### 6. Dateien herausholen

Ab hier kann die defekte Platte abgesteckt werden.

1. Vorhandene Dateien:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<Skill>\scripts\dateien-herausholen.ps1" -Abbildordner "X:\Abbild" -Partition 1 -Ziel "X:\Gerettet\1"
   ```

   Neben dem Zielordner (nicht darin) entstehen `X:\Gerettet\1_Status.txt` und `1_Probleme.csv`. Dateien mit Lücken liegen zwischen den guten, nur die Problemliste nennt sie. Steht im Status `ACHTUNG`, gib das weiter. Meldet das Programm `KEIN NTFS`, ist das nach einer Formatierung oder bei FAT/exFAT normal: Punkt 2 überspringen, weiter mit Punkt 3. Bei `ANFANG NICHT GELESEN` erst nachlesen, sonst gehen Namen und Ordner unnötig verloren.
2. Gelöschte Dateien mit Namen: zusätzlich `-Geloescht` und ein eigener Zielordner. Teilweise überschriebene landen getrennt unter `(beschaedigt)`, solche mit unlesbaren Stellen unter `(mit Luecken)`.
   Danach `inhalt-pruefen.ps1 -Ordner …` laufen lassen, zuerst ohne, dann mit `-Verschieben`. Der Platz gelöschter Dateien wird oft mehrfach benutzt, deshalb kann ein guter Teil fremden Inhalt haben. Das Programm verschiebt nur, es löscht nichts.
3. Alte Dateien ohne Verzeichniseintrag, vor allem nach einer Formatierung:
   - Ist die Partition NTFS, muss vorher einmal `dateien-herausholen.ps1 -Abbildordner … -Partition 1 -Geloescht -NurListe` ohne `-Muster` gelaufen sein. Das schreibt `P1_RestKarte.bin`, damit bekannte Dateien nicht doppelt auftauchen. Wurde danach noch etwas nachgelesen, wiederholen, sonst werden neue Stellen übersehen. Bei `KEIN NTFS` entfällt das.
   - `altdaten-suchen.ps1 -Abbildordner … -Partition 1` listet Dateianfänge und alte Ordnerlisten. Das liest den ganzen gesicherten Bereich und kann Stunden dauern, bei Bedarf mit `-VonGB`/`-BisGB` eingrenzen.
   - `altdateien-herausholen.ps1 -Abbildordner … -Partition 1 -NurListe` zeigt, was zu holen ist. Dann mit `-Ziel` speichern. Vorher freien Platz prüfen. Ergebnis je Datei: `<Ziel>_Liste.csv`.

Die Länge einer alten Datei ergibt sich aus ihrem Aufbau, der Name aus alten Ordnerlisten mit genau gleicher Größe. Ist der Name nicht eindeutig, bleibt sie "ohne Namen", mögliche Namen stehen in der Liste. Die Zahl in "ohne Namen 012.3456 GB.jpg" ist die Lage auf der Platte, nicht die Größe: Erkläre das. Lücken und vermutliche Schäden landen in eigenen Unterordnern. Erkannt werden avi, mp4/mov, mkv, mpg/vob, flv, ts, jpg, png, gif, psd, mp3, wav, pdf, zip und neue Office-Dateien, alte Office-Dateien, exe/dll und 7z. Für andere Arten (etwa RAW-Fotos) kann PhotoRec am Abbild helfen, den Download aber erst mit dem Nutzer absprechen.

Lass diese Läufe nacheinander laufen, nicht gleichzeitig: Alle lesen und schreiben auf derselben Zielplatte.

Zuerst an wenigen Dateien testen und sie öffnen lassen, dann alles: bei `dateien-herausholen.ps1` mit `-Muster "^Bilder.Urlaub"` (regulärer Ausdruck auf den Pfad, Punkt statt Backslash), bei `altdateien-herausholen.ps1` mit `-VonGB`/`-BisGB`. Für den Test einen eigenen Zielordner nehmen.

"Aufbau vollständig" und "Anfang passt" heißen nur, dass die Datei wie ihre Art aussieht. Ob sie sich öffnen lässt, zeigt erst das Öffnen. Sag das, bevor der Nutzer sich freut.

### 7. Schwierige Stellen nachlesen

Erst wenn alles andere sicher ist. `Belegt` versucht schwierige Stellen am Ende schon selbst. Denselben Auftrag erneut zu starten lohnt sich, wenn der Status `ANGEHALTEN` meldet oder noch etwas offen ist. Nach `BELEGTE BEREICHE FERTIG` wurde alles Belegte versucht, `Fein` holt dann nur noch den Rest der Partition. Stellen mit dem Zustand "teilweise/defekt" werden nicht noch einmal versucht.

Zähe Stellen können über eine Minute je MB brauchen, rechne das vorher hoch und nenne dem Nutzer eine ehrliche Zeit. Das Programm gibt nach 20 Minuten ohne nennenswerten Fortschritt auf (weniger als 20 MB). Bei sehr zähen Stellen ist das zu streng: Will der Nutzer es bewusst weiter versuchen, zum Beispiel `-GeduldMinuten 240` in den Befehl aufnehmen. Mach das tagsüber, wenn jemand die Platte neu anstecken kann. Danach das Herausholen mit **demselben** `-Ziel` wiederholen: Fertige Dateien werden übersprungen, lückenhafte neu geschrieben. Das Programm merkt sich die Lücken in `<Ziel>_Luecken.txt`, diese Datei nicht löschen. Bei alten Dateien landet die vollständige Fassung im normalen Ordner, die lückenhafte bleibt zusätzlich unter `(mit Luecken)` liegen.

### 8. Abschluss

Berichte: wie viele Dateien und GB gerettet sind, welche beschädigt sind (`*_Probleme.csv`, bei alten Dateien `*_Liste.csv`), was verloren ist. Lass den Nutzer Stichproben öffnen und rate zu einer zweiten Kopie der wichtigen Dateien. Abbilder erst löschen, wenn der Eigentümer zufrieden ist, und nur nach Bestätigung. Die defekte Platte bis dahin aufheben und nicht weiterverwenden.

## So sprichst du mit dem Nutzer

Viele haben Angst um ihre Daten und wenig Technikwissen. Gib immer nur den nächsten Handgriff (Ausnahme: der Notfall oben), sage wie lange es ungefähr dauert und woran er erkennt, dass etwas schiefläuft. Vor langen Läufen:

- Laptop ans Ladekabel und aufgeklappt lassen, Programmfenster offen lassen und nicht hineinklicken (ein Klick kann es anhalten).
- Ein kurzer Ton vom Computer heißt: Die Platte antwortet nicht. USB-Kabel der **defekten** Platte ziehen (und das Netzteil, falls sie eins hat), 30 Sekunden warten, wieder anstecken. Die Zielplatte dabei nicht anfassen. Es geht von selbst weiter, das Programm wartet bis zu 12 Stunden.
- Klackern oder Schleifen von der Platte heißt: sofort abziehen, nicht wieder anstecken, weiter beim Notfall oben.

Lies `references/probleme.md`, wenn etwas hängt, abbricht, unerwartet langsam ist oder du die Statusangaben deuten musst.
