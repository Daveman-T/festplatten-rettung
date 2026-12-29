# Festplatten-Rettung: ein Skill für Claude

Claude führt dich mit diesem Skill Schritt für Schritt durch die Datenrettung von einer defekten oder versehentlich formatierten Festplatte unter Windows. Du brauchst kein Fachwissen, nur etwas Geduld und eine zweite, gesunde Festplatte.

*English summary: a Claude skill (instructions and output in German) that images a failing drive on Windows with resumable, read-only PowerShell scripts, then recovers existing, deleted and pre-format files from the image. No downloads, no dependencies beyond Windows PowerShell 5.1.*

> **Achtung:** Jeder Leseversuch kann eine defekte Platte weiter beschädigen. Klackert oder schleift sie, wurde sie nass oder ist sie gefallen, dann zieh sofort den Strom ab. Sind die Daten unersetzlich, ist ein Datenrettungslabor der sicherste Weg.

## Was der Skill kann

- **Sichern:** kopiert die Platte als Abbild auf eine gesunde Platte, erst die belegten und gut lesbaren Bereiche, zuletzt die schwierigen Stellen. Unterbrechungen sind kein Problem, es geht an derselben Stelle weiter.
- **Vorhandene Dateien herausholen:** mit Namen, Ordnern und Datum (NTFS).
- **Gelöschte Dateien herausholen:** soweit ihr Platz noch nicht überschrieben wurde (NTFS).
- **Alte Dateien nach einer Formatierung finden:** Videos, Bilder, Musik, Dokumente und mehr, manchmal sogar mit dem ursprünglichen Namen.
- **Ergebnisse prüfen:** sortiert gelöschte Dateien aus, deren Inhalt nicht mehr zur Dateiart passt.

Auf die defekte Platte wird nichts geschrieben. Alle Programme liegen als lesbarer Quelltext bei und laden nichts aus dem Internet.

## Was du brauchst

- Windows 10 oder 11
- Claude mit Zugriff auf deinen Rechner, zum Beispiel Claude Code
- Administratorrechte, um die defekte Platte zu lesen
- eine gesunde Platte mit NTFS und genug freiem Platz, am besten doppelt so viel wie die belegten Daten

## Installieren

1. Lade dieses Projekt über **Code → Download ZIP** herunter und entpacke es.
2. Kopiere den Ordner `festplatten-rettung` nach `%USERPROFILE%\.claude\skills\`.
3. Starte Claude neu und schreib zum Beispiel: „Meine externe Festplatte ist kaputt, hilf mir, die Daten zu retten.“

## Grenzen

- Namen und Ordner lassen sich nur bei NTFS wiederherstellen. Mit BitLocker verschlüsselte Platten werden nicht unterstützt.
- Bei SSDs sind gelöschte Daten meist endgültig weg.
- Alte Dateien ohne Verzeichniseintrag werden nur vollständig, wenn sie an einem Stück auf der Platte lagen.
- Ein gültiger Aufbau heißt nicht, dass sich eine Datei fehlerfrei öffnen lässt. Wichtige Dateien immer selbst ansehen.
- Der Skill ist jung: Eine frühere Fassung wurde bei einer echten Rettung eingesetzt. Diese allgemeine Fassung ist mit künstlichen Testplatten und an Abbildern geprüft, aber noch nicht an vielen verschiedenen Platten.

## Selbst testen

Die Tests prüfen das Sichern samt simulierten Defekten und Ausfällen sowie das Herausholen vorhandener, gelöschter und alter Dateien. Sie legen nur vorübergehend Dateien im Temp-Ordner an und berühren keine echte Platte:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File festplatten-rettung\scripts\selbsttest.ps1
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File festplatten-rettung\scripts\selbsttest-dateien.ps1
```

## Datenschutz

Rette nur Platten, die dir gehören oder für die du die Erlaubnis hast. Die Programme arbeiten nur auf deinem Rechner. Claude selbst ist ein Online-Dienst: Was Claude beim Helfen liest, etwa Dateinamen und Statusmeldungen, wird dorthin übertragen. Stell keine Dateilisten oder Protokolle mit privaten Angaben in öffentliche Fehlermeldungen.

## Haftungsausschluss

Die Nutzung erfolgt auf eigene Gefahr. Es gibt keine Zusage, dass Daten gerettet werden können, und keine Gewährleistung oder Haftung für Datenverlust oder Schäden, soweit das gesetzlich zulässig ist. Dies ist kein offizielles Produkt von Anthropic.

## Lizenz

**Privat kostenlos, gewerblich nur mit Erlaubnis.** Es gilt die [PolyForm Noncommercial License 1.0.0](LICENSE). Kurz erklärt:

- **Erlaubt:** Du darfst den Skill für nicht gewerbliche Zwecke kostenlos nutzen, verändern und weitergeben, zum Beispiel für deine eigene Platte oder die eines Freundes. Auch gemeinnützige Organisationen, Schulen, öffentliche Forschungseinrichtungen und Behörden dürfen ihn nutzen.
- **Nur mit Erlaubnis:** jede gewerbliche Nutzung, zum Beispiel der Verkauf des Skills oder bezahlte Datenrettung damit. Frag dazu bitte vorher über die Issues dieses Projekts an, aber ohne private Angaben.
- **Beim Weitergeben:** Gib die Dateien `LICENSE` und `NOTICE` mit.

Diese Erklärung ist nur eine Hilfe. Verbindlich ist der englische Lizenztext.
