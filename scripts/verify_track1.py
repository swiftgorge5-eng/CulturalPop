"""Verify a deployed demo; no billable model call without --call-live."""
import argparse
import base64
import json
import os
from pathlib import Path
import time
from urllib.parse import urlsplit
from urllib.request import build_opener, HTTPRedirectHandler, Request

ROOT = Path(__file__).resolve().parents[1]


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def base_url(value, local=False):
    parsed = urlsplit(value)
    loopback = local and parsed.scheme == "http" and parsed.hostname in {"127.0.0.1", "::1", "localhost"}
    if (not parsed.hostname or parsed.username is not None or parsed.password is not None
            or parsed.query or parsed.fragment or parsed.path not in ("", "/")
            or not (parsed.scheme == "https" or loopback)):
        raise ValueError("Use the HTTPS origin with no path or credentials; HTTP is loopback-test only.")
    return value.rstrip("/")


def verify(origin, token, require_rds=False, call_live=False):
    opener = build_opener(NoRedirect())

    def get(path, *, secret=False, payload=None):
        headers = {"Authorization": "Bearer " + token} if secret else {}
        data = None
        if payload is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(payload).encode()
        with opener.open(Request(origin + path, data=data, headers=headers), timeout=50) as reply:
            content = reply.read(400_001)
            if len(content) > 400_000:
                raise ValueError("Unexpected response size.")
            return reply.headers.get_content_type(), content

    _, html = get("/")
    if b"/app.js" not in html:
        raise ValueError("Expected the CulturalPop demo homepage.")
    for path, mime in (("/app.js", "javascript"), ("/privacy", "html"), ("/samples/fortune.jpg", "jpeg")):
        if mime not in get(path)[0]:
            raise ValueError("Unexpected asset type for " + path)
    info = json.loads(get("/v1/verification", secret=True)[1])
    source, version = info.get("catalogSource"), info.get("catalogVersion")
    if source not in {"local", "rds"} or not isinstance(version, str) or not version:
        raise ValueError("Missing verified catalog source/version.")
    if require_rds and source != "rds":
        raise ValueError("Server loaded local JSON, not RDS.")
    result = {"demoAssets": "reachable", "catalogSource": source, "catalogVersion": version,
              "providerConfigured": info.get("providerConfigured") is True, "realCallPerformed": False}
    if not call_live:
        return result
    if info.get("live") is not True or info.get("providerConfigured") is not True:
        raise ValueError("Live MaaS is not configured; no request sent.")
    image = (ROOT / "tests/fixtures/fortune.jpg").read_bytes()
    start = time.monotonic()
    outcome = json.loads(get("/v1/analyze", secret=True, payload={
        "jpeg": base64.b64encode(image).decode("ascii"), "context": "jp", "consentVersion": version,
    })[1])
    if (outcome.get("mode") != "live" or not outcome.get("requestId") or not outcome.get("model")
            or outcome.get("status") not in {"ok", "no_reliable_information"}):
        raise ValueError("Request was sent, but a valid live result was not verified.")
    result.update(realCallPerformed=True, requestId=outcome["requestId"], model=outcome["model"],
                  result=outcome["status"], bubbles=len(outcome.get("bubbles", [])),
                  clientElapsedMs=round((time.monotonic() - start) * 1000))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("origin")
    parser.add_argument("--loopback-test", action="store_true")
    parser.add_argument("--require-rds", action="store_true")
    parser.add_argument("--call-live", action="store_true",
                        help="Send one potentially billable request with a bundled synthetic JPEG")
    args = parser.parse_args()
    try:
        origin = base_url(args.origin, args.loopback_test)
        token = os.getenv("CULTURALPOP_ACCESS_TOKEN", "")
        if len(token) < 24 or not token.isascii() or any(ch.isspace() for ch in token):
            raise ValueError("Configure the demo access token via the environment (not the MaaS Key).")
        if args.call_live and args.loopback_test:
            raise ValueError("Use a deployed HTTPS origin for a live evidence request.")
        print(json.dumps(verify(origin, token, args.require_rds, args.call_live), ensure_ascii=False))
    except (ValueError, OSError) as error:
        parser.exit(1, f"Verification failed: {error}\n")


if __name__ == "__main__":
    main()
