# Kickbox-Skillkurve

Ein lokales Dashboard, das meine Kickbox-Trainings direkt aus dem Apple-Kalender liest und daraus eine Lernkurve macht: Wie weit bin ich, wie schnell komme ich voran, und was bringt ein anderer Wochenplan?

![Dashboard mit Beispieldaten](docs/screenshot.png)
*Screenshot mit erfundenen Beispieldaten aus `beispiel/`.*

## Was es zeigt

- **Skill-Stand** nach einem Modell der drei Lernphasen (kognitiv → assoziativ → autonom), berechnet aus gewichteten Trainingsstunden. Sparring zählt doppelt, weil es dem Kampf am nächsten kommt.
- **Prognose**: Wo stehe ich in einem Jahr, wenn ich weitermache wie bisher, nach dem aktuellen Plan oder nach einem anspruchsvolleren Plan?
- **Wochenziel, Serie und Gewohnheit**, Krankheitszeiten zählen nicht als Pause.
- **Wochenplan** mit Basics, All Levels und Sparring im Vergleich.

## Wie es funktioniert

| Datei | Aufgabe |
|---|---|
| `kickbox-sync.sh` | Liest per AppleScript alle Termine mit „Kickbox“ oder „Boxen“ im Titel aus dem Kalender und schreibt `kickbox-data.js` |
| `Kickbox-Skillkurve.html` | Das Dashboard, eine einzelne HTML-Datei ohne Abhängigkeiten |
| `kickbox-server.py` | Kleiner lokaler Server (nur 127.0.0.1), damit der Knopf „Kalender aktualisieren“ den Sync starten kann |
| `Kickbox.command` | Doppelklick: Server starten und Dashboard öffnen |

Der Kalender ist die einzige Quelle. Eingetragen wird nichts von Hand, optional reicht „RPE 7“ oder „Sparring“ in der Terminnotiz.

## Ausprobieren

```sh
cp beispiel/kickbox-data.js .      # Beispieldaten
open Kickbox-Skillkurve.html
```

Mit eigenen Daten (macOS, Kalenderzugriff fürs Terminal erlauben):

```sh
./kickbox-sync.sh 2026-09-01       # Startdatum
```

Eigene Startwerte, Krankheitszeiten oder ein Körpergewicht gehören in `kickbox.local.sh` neben dem Skript. Die Datei überschreibt die Voreinstellungen und bleibt wie die Kalenderdaten außerhalb des Repos.
