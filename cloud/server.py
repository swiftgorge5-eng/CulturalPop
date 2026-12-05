"""Standalone demonstration host; uses the same validation and MaaS adapter as the app.

No APIG or FunctionGraph SDK/account is required. Not an automatic cloud provisioner.
"""
import argparse
import getpass
import hmac
import json
import os
from pathlib import Path
import secrets
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

from cloud import index

ROOT = Path(__file__).resolve().parents[1]
SAMPLES = {"road.jpg", "menu.jpg", "grill.jpg", "plate.jpg", "toy.jpg", "empty.jpg", "fortune.jpg"}


class DemoServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address, *, token, live=False, max_calls=10):
        self.token, self.live, self.max_calls = token, live, max_calls
        self.calls = 0
        self.call_lock = threading.Lock()
        self.model_slot = threading.BoundedSemaphore(1)
        super().__init__(address, DemoHandler)


class DemoHandler(BaseHTTPRequestHandler):
    # No request bodies, image data, tokens or request URLs in access logs.
    def log_message(self, *_args):
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(35)

    def send_bytes(self, status, body, kind="application/json; charset=utf-8"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'self'; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; script-src 'self'; frame-ancestors 'self'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(body)

    def send_json(self, status, payload):
        self.send_bytes(status, json.dumps(payload, ensure_ascii=False).encode())

    def authorized(self):
        auth = self.headers.get_all("Authorization", [])
        return len(auth) == 1 and hmac.compare_digest(
            auth[0].encode(), ("Bearer " + self.server.token).encode())

    def do_GET(self):
        path = urlsplit(self.path).path
        static = {"/": ("web/index.html", "text/html; charset=utf-8"),
                  "/app.js": ("web/app.js", "text/javascript; charset=utf-8"),
                  "/privacy": ("web/privacy.html", "text/html; charset=utf-8")}
        if path in static:
            filename, kind = static[path]
            return self.send_bytes(200, (ROOT / filename).read_bytes(), kind)
        if path.startswith("/samples/") and path.removeprefix("/samples/") in SAMPLES:
            return self.send_bytes(200, (ROOT / "tests/fixtures" / path.removeprefix("/samples/")).read_bytes(), "image/jpeg")
        if path == "/config":
            return self.send_json(200, {"live": self.server.live, "consentVersion": index.CATALOG["version"],
                                        "remainingCalls": max(0, self.server.max_calls-self.server.calls)})
        if path == "/v1/verification":
            if not self.authorized():
                return self.send_json(401, {"status": "access_token_required"})
            result = index.handler({"httpMethod": "GET", "path": "/healthz"}, None)
            return self.send_json(200, {
                "live": self.server.live,
                "providerConfigured": result["statusCode"] == 200,
                "catalogSource": index.CATALOG_SOURCE,
                "catalogVersion": index.CATALOG["version"],
            })
        if path == "/healthz":
            result = index.handler({"httpMethod": "GET", "path": path}, None)
            return self.send_bytes(result["statusCode"], result["body"].encode())
        return self.send_json(404, {"status": "not_found"})

    def do_POST(self):
        self.close_connection = True
        if urlsplit(self.path).path != "/v1/analyze":
            return self.send_json(404, {"status": "not_found"})
        if not self.authorized():
            return self.send_json(401, {"status": "access_token_required"})
        if not self.server.live or not index.configured_key(None):
            return self.send_json(503, {"status": "cloud_disabled"})
        if self.headers.get("Transfer-Encoding") or len(self.headers.get_all("Content-Length", [])) != 1:
            return self.send_json(400, {"status": "invalid_length"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            return self.send_json(400, {"status": "invalid_length"})
        if not 1 <= length <= index.MAX_BODY:
            return self.send_json(413, {"status": "body_too_large"})
        if self.headers.get_content_type() != "application/json":
            return self.send_json(415, {"status": "json_required"})
        try:
            raw = self.rfile.read(length)
            if len(raw) != length:
                raise ValueError()
            event = {"httpMethod": "POST", "path": "/v1/analyze", "body": raw.decode("utf-8")}
            index.parse_request(event)  # Reject invalid photos before using the live request budget.
        except PermissionError:
            return self.send_json(403, {"status": "consent_required"})
        except (ValueError, UnicodeError, RecursionError):
            return self.send_json(400, {"status": "invalid_photo"})
        if not self.server.model_slot.acquire(blocking=False):
            return self.send_json(429, {"status": "busy"})
        try:
            with self.server.call_lock:
                if self.server.calls >= self.server.max_calls:
                    return self.send_json(429, {"status": "session_limit_reached"})
                self.server.calls += 1
            result = index.handler(event, None)
            return self.send_bytes(result["statusCode"], result["body"].encode())
        finally:
            self.server.model_slot.release()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--live", action="store_true", help="Enable real MaaS calls, potentially billable")
    parser.add_argument("--max-live-calls", type=int, default=10)
    parser.add_argument("--service", action="store_true",
                        help="Noninteractive hosting; require configured secrets, never print them")
    args = parser.parse_args()
    if args.max_live_calls < 1:
        parser.error("--max-live-calls must be positive")
    # An inherited environment flag cannot accidentally enable paid calls in preview mode.
    os.environ["CULTURALPOP_CLOUD_ENABLED"] = "true" if args.live else "false"
    if args.live and not os.environ.get("MAAS_API_KEY"):
        if args.service:
            parser.error("Configure MAAS_API_KEY in the server secret store")
        os.environ["MAAS_API_KEY"] = getpass.getpass("MaaS API Key (hidden; server memory only): ").strip()
    if args.live and not index.configured_key(None):
        parser.error("A valid MaaS API Key is required for --live")
    token = os.environ.get("CULTURALPOP_ACCESS_TOKEN")
    if args.service and not token:
        parser.error("Configure CULTURALPOP_ACCESS_TOKEN in the server secret store")
    token = token or secrets.token_urlsafe(32)
    if len(token) < 24 or not token.isascii() or any(ch.isspace() for ch in token):
        parser.error("Access token must be at least 24 ASCII characters, without whitespace")
    with DemoServer((args.host, args.port), token=token, live=args.live, max_calls=args.max_live_calls) as server:
        print(f"Demo: http://{args.host}:{server.server_port}/", flush=True)
        print("Mode: real MaaS (may incur charges)" if args.live else "Mode: preview only; no MaaS requests", flush=True)
        if not args.service:
            print(f"Demo access token (NOT the MaaS key): {token}", flush=True)
        print("Public deployment: put this service behind your existing HTTPS reverse proxy; do not expose port 8000 directly.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
