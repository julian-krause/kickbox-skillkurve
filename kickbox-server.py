#!/usr/bin/env python3
"""Kleiner lokaler Helfer für das Kickbox-Dashboard.

Liefert das Dashboard unter http://127.0.0.1:8765 aus. Ein Klick auf
„Kalender aktualisieren“ ruft POST /sync auf, das startet kickbox-sync.sh.
Läuft nur auf diesem Rechner (127.0.0.1) und nimmt /sync nur von der eigenen
Seite an.
"""
import http.server
import json
import os
import subprocess
import threading

HOST, PORT = "127.0.0.1", 8765
DIR = os.path.dirname(os.path.abspath(__file__))
FILES = {
    "/": ("Kickbox-Skillkurve.html", "text/html; charset=utf-8"),
    "/Kickbox-Skillkurve.html": ("Kickbox-Skillkurve.html", "text/html; charset=utf-8"),
    "/kickbox-data.js": ("kickbox-data.js", "text/javascript; charset=utf-8"),
}
ALLOWED_ORIGINS = {f"http://{HOST}:{PORT}", f"http://localhost:{PORT}"}
sync_lock = threading.Lock()


class Handler(http.server.BaseHTTPRequestHandler):
    def send(self, code, body, ctype):
        data = body if isinstance(body, bytes) else body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/ping":
            return self.send(200, "ok", "text/plain")
        entry = FILES.get(path)
        if not entry:
            return self.send(404, "Nicht gefunden", "text/plain; charset=utf-8")
        try:
            with open(os.path.join(DIR, entry[0]), "rb") as f:
                return self.send(200, f.read(), entry[1])
        except FileNotFoundError:
            if entry[0] == "kickbox-data.js":
                return self.send(200, "// noch keine Daten\n", entry[1])
            return self.send(404, "Nicht gefunden", "text/plain; charset=utf-8")

    def do_POST(self):
        if self.path != "/sync":
            return self.send(404, "Nicht gefunden", "text/plain; charset=utf-8")
        # Schutz: nur die eigene Seite darf den Sync starten.
        if self.headers.get("Origin") not in ALLOWED_ORIGINS or self.headers.get("X-Kickbox") != "1":
            return self.send(403, "Nicht erlaubt", "text/plain; charset=utf-8")
        if not sync_lock.acquire(blocking=False):
            return self.reply(False, "Läuft schon …")
        try:
            env = dict(os.environ, KICKBOX_NO_OPEN="1")
            p = subprocess.run(["/bin/bash", os.path.join(DIR, "kickbox-sync.sh")],
                               cwd=DIR, env=env, capture_output=True, text=True, timeout=300)
            out = (p.stdout + p.stderr).strip()
            self.reply(p.returncode == 0, out)
        except subprocess.TimeoutExpired:
            self.reply(False, "Zeitüberschreitung beim Lesen des Kalenders.")
        finally:
            sync_lock.release()

    def reply(self, ok, output):
        self.send(200, json.dumps({"ok": ok, "output": output}), "application/json")

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    print(f"Kickbox-Dashboard läuft auf http://{HOST}:{PORT}")
    http.server.ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
