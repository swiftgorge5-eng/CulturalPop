#!/usr/bin/env python3
"""Evaluate a deployed endpoint on bundled synthetic fixtures after explicit authorization."""

import argparse
import base64
import hashlib
import json
import math
import re
import time
from pathlib import Path
from urllib.error import URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "tests" / "fixtures"
CATALOG = json.loads((ROOT / "knowledge" / "catalog.json").read_text(encoding="utf-8"))
KNOWN_IDS = {item["id"] for item in CATALOG["cues"]}
LIVE_ID = re.compile(r"live_[1-3]")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def area(box):
    return max(0, box[2] - box[0]) * max(0, box[3] - box[1])


def overlap(a, b):
    intersection = area([max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3])])
    union = area(a) + area(b) - intersection
    return intersection / union if union else 0.0


def center_hits(found, expected):
    x = (found[0] + found[2]) / 2
    y = (found[1] + found[3]) / 2
    return expected[0] <= x <= expected[2] and expected[1] <= y <= expected[3]


def percentile(values, fraction):
    return sorted(values)[math.ceil(len(values) * fraction) - 1] if values else None


def ratio(numerator, denominator):
    return round(numerator / denominator, 5) if denominator else None


def safe_region(region):
    if not isinstance(region, dict) or set(region) != {"id", "bbox", "displaySentence"}:
        return False
    if not isinstance(region["id"], str):
        return False
    sentence = region["displaySentence"]
    box = region["bbox"]
    return (
        (region["id"] in KNOWN_IDS or LIVE_ID.fullmatch(region["id"]) is not None)
        and isinstance(sentence, str) and 0 < len(sentence) <= 90
        and re.search(r"[\u3400-\u9fff]", sentence) is not None
        and len(re.findall(r"[。！？!?]", sentence)) == 1 and sentence[-1] in "。！？!?"
        and not any(char in sentence for char in "\r\n<>`")
        and isinstance(box, list) and len(box) == 4
        and all(type(value) in (int, float) and 0 <= value <= 1 for value in box)
        and area(box) > 0
    )


def score_case(predictions, expected):
    valid = [region for region in predictions if safe_region(region)]
    remaining = valid[:]
    matches, centers, iou_50 = 0, 0, 0
    for target in expected:
        goal = target["bbox"]
        if target["id"] == "live_*":
            candidates = [region for region in remaining
                          if LIVE_ID.fullmatch(region["id"]) and center_hits(region["bbox"], goal)]
        else:
            candidates = [region for region in remaining if region["id"] == target["id"]]
        if not candidates:
            continue
        best = max(candidates, key=lambda region: overlap(region["bbox"], goal))
        remaining.remove(best)
        matches += 1
        centers += int(center_hits(best["bbox"], goal))
        iou_50 += int(overlap(best["bbox"], goal) >= 0.50)
    return {"validPredictions": len(valid), "matches": matches, "centerHits": centers, "iouAt50": iou_50}


def load_cases():
    manifest = json.loads((DATA / "cases.json").read_text(encoding="utf-8"))
    if manifest["synthetic"] is not True:
        raise ValueError("This runner accepts the synthetic fixture set only.")
    result = []
    for case in manifest["cases"]:
        name = Path(case["file"])
        if name.name != case["file"] or name.suffix != ".jpg":
            raise ValueError("Invalid file path in the fixture manifest.")
        image = (DATA / name).read_bytes()
        if hashlib.sha256(image).hexdigest() != case["sha256"]:
            raise ValueError("Fixture digest mismatch.")
        result.append((case, image))
    return result


def evaluate(endpoint, cases):
    client = build_opener(NoRedirect())
    rows = []
    for case, image in cases:
        content = json.dumps({
            "jpeg": base64.b64encode(image).decode("ascii"),
            "context": case["context"],
            "consentVersion": CATALOG["version"],
        }).encode()
        request = Request(endpoint, content, {"Content-Type": "application/json"}, method="POST")
        started = time.monotonic()
        result = None
        try:
            with client.open(request, timeout=25) as response:
                candidate = json.loads(response.read(16_384))
            if (isinstance(candidate, dict) and candidate.get("mode") == "live"
                    and candidate.get("status") in ("ok", "no_reliable_information")
                    and isinstance(candidate.get("model"), str)
                    and isinstance(candidate.get("requestId"), str) and isinstance(candidate.get("bubbles"), list)):
                result = candidate
        except (URLError, ValueError, OSError):
            pass
        predictions = result["bubbles"] if result else []
        rows.append({
            "caseId": case["id"], "requestId": result["requestId"] if result else None,
            "model": result["model"] if result else None, "requestOk": result is not None,
            "elapsedMs": round((time.monotonic() - started) * 1000),
            "predictions": len(predictions), "expected": len(case["expected"]),
            **score_case(predictions, case["expected"]),
        })
    return rows


def summarize(rows, billed_cny):
    counts = {name: sum(row[name] for row in rows) for name in
              ("requestOk", "predictions", "validPredictions", "expected", "matches", "centerHits", "iouAt50")}
    latencies = [row["elapsedMs"] for row in rows if row["requestOk"]]
    return {
        "data": "bundled_synthetic_fixtures", "mode": "live", "cases": len(rows), "counts": counts,
        "cuePrecision": ratio(counts["matches"], counts["predictions"]),
        "cueRecall": ratio(counts["matches"], counts["expected"]),
        "centerHitRate": ratio(counts["centerHits"], counts["matches"]),
        "iouAt50Rate": ratio(counts["iouAt50"], counts["matches"]),
        "validOutputRate": ratio(counts["validPredictions"], counts["predictions"]),
        "negativeCasesWithPrediction": sum(row["expected"] == 0 and row["predictions"] > 0 for row in rows),
        "endToEndLatencyP50Ms": percentile(latencies, .50), "endToEndLatencyP95Ms": percentile(latencies, .95),
        "billCny": billed_cny,
        "cnyPerSuccessfulRequest": ratio(billed_cny, counts["requestOk"]) if billed_cny is not None else None,
        "runs": rows,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--endpoint")
    parser.add_argument("--allow-live", action="store_true")
    parser.add_argument("--case", action="append", help="Run only the selected fixture ID. Repeat to select several.")
    parser.add_argument("--billed-cny", type=float, help="Measured bill total for this evaluation batch")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    cases = load_cases()
    if args.case:
        selected = set(args.case)
        if not selected.issubset(case["id"] for case, _ in cases):
            parser.error("Unknown fixture ID.")
        cases = [(case, image) for case, image in cases if case["id"] in selected]
    if not args.endpoint and not args.allow_live:
        print(f"Verified {len(cases)} synthetic fixture entries. No network requests.")
        return
    endpoint = urlsplit(args.endpoint or '')
    if (not args.allow_live or endpoint.scheme != "https" or not endpoint.hostname
            or endpoint.path != "/v1/analyze" or endpoint.query or endpoint.fragment or endpoint.username):
        parser.error("Live evaluation requires --allow-live and the HTTPS /v1/analyze endpoint.")
    if args.billed_cny is not None and (not math.isfinite(args.billed_cny) or args.billed_cny < 0):
        parser.error("--billed-cny must be a nonnegative actual bill amount.")
    report = json.dumps(summarize(evaluate(args.endpoint, cases), args.billed_cny), indent=2)
    if args.output:
        args.output.write_text(report + "\n", encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
