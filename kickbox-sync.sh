#!/bin/bash
# kickbox-sync.sh
# Liest deine Kickbox-Trainings aus dem Apple-Kalender, schreibt sie nach
# kickbox-data.js und öffnet Kickbox-Skillkurve.html aus diesem Ordner.
# Die Seite lädt die Daten selbst, kein Einfügen nötig.
# Für die Online-Version (claude.ai):  ./kickbox-sync.sh --online
# Dann liegt der Export in der Zwischenablage, dort mit ⌘V einfügen.
#
# Einmalig:  chmod +x kickbox-sync.sh
# Nutzung:   ./kickbox-sync.sh              (ab dem Startdatum unten)
#            ./kickbox-sync.sh 2026-09-11   (anderes Startdatum)
#
# Beim ersten Lauf fragt macOS, ob das Terminal auf deine Kalender zugreifen
# darf. Erlauben (Vollzugriff), sonst kann nichts gelesen werden.

ONLINE_URL=""                                     # Online-Dashboard
BASE_SESSIONS=0                                # Startwert: Einheiten vor SINCE
BASE_HOURS=0                                   # Startwert: Stunden vor SINCE
WEEKLY_GOAL=4                                  # Wochenziel: Einheiten pro Woche
# Wochenpläne: Kurse pro Woche. Der erste ist der aktuelle Plan.
PLANS='[{"name":"Plan jetzt","basics":3,"all":1,"sparring":0},{"name":"Perspektive","basics":1,"all":2,"sparring":1}]'
SPAR_MIN_ALL=15                                # Sparring-Minuten in einem All-Levels-Kurs
SPAR_MIN_BASIC=5                               # Touch-Sparring-Minuten in einem Basics-Kurs (Schnitt)
# Krank oder verletzt: zählt im Dashboard als entschuldigt (keine verpasste Woche).
# Entweder hier eintragen oder einen Termin "Krank" bzw. "Verletzt" in den Kalender legen.
ABSENCES='[]'
ABSENCE_PATTERN="krank|verletzt|erkältet"     # Stichwörter für Krank-Termine im Kalender
SPAR_WEIGHT=2                                  # So stark zählt eine Sparring-Minute für die Skill-Kurve (1 = wie jede andere)
BODY_KG=75                                     # Körpergewicht für die Kalorien-Schätzung
#
# Optional in der Notiz eines Termins:
#   "RPE 7"     wie anstrengend (0–10), am besten 10 Minuten nach dem Training
#   "Sparring"  markiert einen reinen Sparring-Kurs (geht auch im Titel)

# Eigene Werte (Startwerte, Krankheitszeiten, Online-Link) in kickbox.local.sh
# neben diesem Skript überschreiben die Voreinstellungen oben. Die Datei bleibt lokal.
SCRIPT_HOME="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SCRIPT_HOME/kickbox.local.sh" ] && . "$SCRIPT_HOME/kickbox.local.sh"

MODE="local"
if [ "${1:-}" = "--online" ]; then MODE="online"; shift; fi
SINCE="${1:-2026-09-11}"                       # ab hier steht jede Einheit im Kalender
PATTERN="${KICKBOX_PATTERN:-kickbox|boxen}"    # Stichwörter im Titel, Groß/Klein egal
DEFAULT_MIN=75                                 # Dauer für ganztägige Einträge (1 h 15)

set -u

if [[ ! "$SINCE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "Startdatum bitte als JJJJ-MM-TT angeben, z. B. 2026-09-11."
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$SCRIPT_DIR/kickbox-export.json"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------------------
# Kalender über EventKit lesen (zählt Serientermine korrekt einzeln)
# ---------------------------------------------------------------------------
cat > "$WORK/export.swift" <<'SWIFT'
import Foundation
import EventKit

final class Flag: @unchecked Sendable { var ok = false }

let args = CommandLine.arguments
let sinceStr = args[1]
let pattern = args[2]
let defaultMin = Int(args[3]) ?? 75
let absPattern = args.count > 4 ? args[4] : "krank|verletzt"
let absRe = try? NSRegularExpression(pattern: absPattern, options: [.caseInsensitive])
var absences: [[String: Any]] = []
var absSeen = Set<String>()

func formatter(_ f: String) -> DateFormatter {
    let d = DateFormatter()
    d.locale = Locale(identifier: "en_US_POSIX")
    d.timeZone = TimeZone.current
    d.dateFormat = f
    return d
}
let dayF = formatter("yyyy-MM-dd")
let timeF = formatter("HH:mm")

guard let start = dayF.date(from: sinceStr) else {
    fputs("Ungültiges Startdatum.\n", stderr); exit(3)
}
guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
    fputs("Ungültiges Suchmuster.\n", stderr); exit(3)
}
let now = Date()
let rpeRe = try! NSRegularExpression(pattern: "\\bRPE\\s*[:=]?\\s*(\\d{1,2}(?:[.,]\\d)?)", options: [.caseInsensitive])

let store = EKEventStore()
let flag = Flag()
let sem = DispatchSemaphore(value: 0)
if #available(macOS 14.0, *) {
    store.requestFullAccessToEvents { ok, _ in flag.ok = ok; sem.signal() }
} else {
    store.requestAccess(to: .event) { ok, _ in flag.ok = ok; sem.signal() }
}
sem.wait()
guard flag.ok else { exit(2) }

var rows: [[String: Any]] = []
var seen = Set<String>()
var cursor = start
while cursor < now {
    let chunkEnd = min(Calendar.current.date(byAdding: .day, value: 365, to: cursor)!, now)
    let pred = store.predicateForEvents(withStart: cursor, end: chunkEnd, calendars: nil)
    for ev in store.events(matching: pred) {
        let title = (ev.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(title.startIndex..., in: title)
        if let ar = absRe, ar.firstMatch(in: title, options: [], range: range) != nil,
           let s = ev.startDate, let e = ev.endDate, s < now {
            // Ganztägige Termine enden um 0 Uhr am Folgetag
            let last = ev.isAllDay ? e.addingTimeInterval(-1) : e
            let item = ["from": dayF.string(from: max(s, start)), "to": dayF.string(from: min(last, now)), "why": title]
            let key = item["from"]! + item["to"]!
            if !absSeen.contains(key) { absSeen.insert(key); absences.append(item) }
            continue
        }
        guard re.firstMatch(in: title, options: [], range: range) != nil else { continue }
        guard let s = ev.startDate, let e = ev.endDate else { continue }
        guard s >= start, s >= cursor, s < chunkEnd else { continue }
        let finished = ev.isAllDay ? s <= now : e <= now
        guard finished else { continue }
        var mins = Int((e.timeIntervalSince(s) / 60).rounded())
        if ev.isAllDay || mins <= 0 || mins > 240 { mins = defaultMin }
        let key = "\(Int(s.timeIntervalSince1970))|\(title.lowercased())"
        if seen.contains(key) { continue }
        seen.insert(key)
        var row: [String: Any] = ["d": dayF.string(from: s), "t": timeF.string(from: s), "m": mins, "title": title]
        let notes = ev.notes ?? ""
        let nr = NSRange(notes.startIndex..., in: notes)
        if let mt = rpeRe.firstMatch(in: notes, options: [], range: nr), let r = Range(mt.range(at: 1), in: notes),
           let v = Double(notes[r].replacingOccurrences(of: ",", with: ".")), v >= 0, v <= 10 {
            row["r"] = v
        }
        if (title + " " + notes).lowercased().contains("sparring") { row["sp"] = true }
        rows.append(row)
    }
    cursor = chunkEnd
}
rows.sort { (($0["d"] as! String) + ($0["t"] as! String)) < (($1["d"] as! String) + ($1["t"] as! String)) }

let out: [String: Any] = [
    "kind": "kickbox-export", "v": 1, "source": "Apple Kalender",
    "since": sinceStr, "pattern": pattern,
    "exportedAt": ISO8601DateFormatter().string(from: now),
    "sessions": rows,
    "absences": absences,
]
let data = try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
FileHandle.standardOutput.write(data)
let total = rows.reduce(0) { $0 + ($1["m"] as! Int) }
fputs("\(rows.count) Einheiten, \(String(format: "%.1f", Double(total) / 60)) h seit \(sinceStr)\n", stderr)
SWIFT

# ---------------------------------------------------------------------------
# Export ausführen. Klappt das nicht, bricht das Skript ab und lässt die
# bisherigen Daten unverändert.
# ---------------------------------------------------------------------------
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Es fehlen die Xcode Command Line Tools. Installieren mit:  xcode-select --install"
  echo "Nichts geändert."
  exit 1
fi

echo "Lese Kalender …"
JSON="$(swift "$WORK/export.swift" "$SINCE" "$PATTERN" "$DEFAULT_MIN" "$ABSENCE_PATTERN")"
RC=$?
if [ $RC -eq 2 ]; then
  echo "Kein Kalenderzugriff für das Programm, das dieses Skript startet."
  echo "Freigeben unter: Systemeinstellungen › Datenschutz & Sicherheit › Kalender › Terminal (Vollzugriff)."
  echo "Nichts geändert."
  exit 1
elif [ $RC -ne 0 ] || [ -z "$JSON" ]; then
  echo "Export fehlgeschlagen. Nichts geändert."
  exit 1
fi

printf '%s' "$JSON" > "$OUT"
DATA="$SCRIPT_DIR/kickbox-data.js"
{
  printf '// Automatisch erzeugt von kickbox-sync.sh. Nicht von Hand bearbeiten.\n'
  printf 'window.KICKBOX_DATA = {base: {sessions: %s, hours: %s}, config: {goal: %s, kg: %s, plans: %s, spar: {all: %s, basics: %s, weight: %s}}, absences: %s, export: ' "$BASE_SESSIONS" "$BASE_HOURS" "$WEEKLY_GOAL" "$BODY_KG" "$PLANS" "$SPAR_MIN_ALL" "$SPAR_MIN_BASIC" "$SPAR_WEIGHT" "$ABSENCES"
  printf '%s' "$JSON"
  printf '};\n'
} > "$DATA"
echo "Daten geschrieben: $DATA"

if [ "$MODE" = "online" ]; then
  printf '%s' "$JSON" | pbcopy
  echo "In die Zwischenablage kopiert."
  [ -z "${KICKBOX_NO_OPEN:-}" ] && open "$ONLINE_URL" && echo "Online-Dashboard geöffnet: ins Feld klicken und ⌘V drücken."
else
  if [ -z "${KICKBOX_NO_OPEN:-}" ]; then
    if curl -fs --max-time 1 "http://127.0.0.1:8765/ping" >/dev/null 2>&1; then
      open "http://127.0.0.1:8765/"
    else
      open "$SCRIPT_DIR/Kickbox-Skillkurve.html"
    fi
    echo "Dashboard geöffnet."
  fi
fi
exit 0
