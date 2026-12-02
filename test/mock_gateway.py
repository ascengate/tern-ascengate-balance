#!/usr/bin/env python3
"""Mock Ascengate gateway for checking the widget in a live Tern.

    python3 test/mock_gateway.py [PORT] [DIR]       # defaults: 8799, /tmp/ascg-mock

Valid key: `testkey`. Write a mode name into DIR/mode to switch the answer
(read on every request, default `ok`):

    ok     200, no key limit            neg    200, negative available_usd
    limit  200, key limit below balance zero   200, available_usd "0.00"
    401    authentication_error         403    permission_error

"Gateway down" is killing this process. Each request is appended to DIR/log
as `PATH key=KEY`.
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8799
DIR = sys.argv[2] if len(sys.argv) > 2 else "/tmp/ascg-mock"
os.makedirs(DIR, exist_ok=True)

OK = {"balance_usd": "20.00", "pending_usd": "0.0057", "available_usd": "19.9943", "key_remaining_usd": None}
MODES = {
    "ok": (200, OK),
    "limit": (200, {**OK, "key_remaining_usd": "0.50"}),
    "neg": (200, {"balance_usd": "1.00", "pending_usd": "1.0031", "available_usd": "-0.0031", "key_remaining_usd": None}),
    "zero": (200, {"balance_usd": "0.00", "pending_usd": "0.00", "available_usd": "0.00", "key_remaining_usd": None}),
    "401": (401, {"type": "error", "error": {"type": "authentication_error", "message": "Неверный ключ."}}),
    "403": (403, {"type": "error", "error": {"type": "permission_error", "message": "Аккаунт заблокирован."}}),
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        key = self.headers.get("x-api-key")
        with open(os.path.join(DIR, "log"), "a") as log:
            log.write(f"{self.path} key={key}\n")
        try:
            with open(os.path.join(DIR, "mode")) as f:
                mode = f.read().strip() or "ok"
        except FileNotFoundError:
            mode = "ok"
        status, body = MODES["401"] if key != "testkey" else MODES.get(mode, MODES["ok"])
        raw = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
