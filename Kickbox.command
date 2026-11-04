#!/bin/bash
# Doppelklick: startet den lokalen Helfer (falls nötig) und öffnet das Dashboard.
# Der Button „Kalender aktualisieren“ funktioniert nur über diesen Weg.
DIR="$(cd "$(dirname "$0")" && pwd)"
URL="http://127.0.0.1:8765/"

if ! curl -fs --max-time 1 "${URL}ping" >/dev/null 2>&1; then
  nohup python3 "$DIR/kickbox-server.py" >/dev/null 2>&1 &
  for _ in $(seq 1 30); do
    curl -fs --max-time 1 "${URL}ping" >/dev/null 2>&1 && break
    sleep 0.2
  done
fi

open "$URL"
echo "Dashboard geöffnet. Dieses Fenster kannst du schließen."
