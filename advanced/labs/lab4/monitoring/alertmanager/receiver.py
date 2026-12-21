"""Учебный получатель уведомлений Alertmanager: печатает каждое уведомление в журнал контейнера."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for a in body.get("alerts", []):
            print(f"[{a['status'].upper():8}] {a['labels'].get('alertname')}: "
                  f"{a.get('annotations', {}).get('summary', '')}", flush=True)
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


print("alert-receiver слушает :5001", flush=True)
HTTPServer(("0.0.0.0", 5001), Handler).serve_forever()
