import base64
import io
import json
import os
import unittest
from contextlib import redirect_stdout
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError

from PIL import Image

from cloud import index


def with_photo(context="auto", *, consent="2026-12-02", orientation=1):
    exif = Image.Exif()
    exif[271] = "example camera"
    exif[274] = orientation
    buffer = io.BytesIO()
    Image.new("RGB", (128, 72), "white").save(buffer, "JPEG", exif=exif)
    payload = {"jpeg": base64.b64encode(buffer.getvalue()).decode("ascii"), "context": context, "consentVersion": consent}
    return {"path": "/v1/analyze", "httpMethod": "POST", "body": json.dumps(payload)}


def prediction(cue="us_ped_xing", text="PED XING", box=None, visual="", *,
               region=None, evidence="有一块清楚标出用语的牌子", sentence="这个标记让开车的人留心过街的行人。"):
    return {"cueId": cue, "observedText": text, "visualCue": visual, "evidence": evidence,
            "sentence": sentence, "context": region or index.CUES.get(cue, {"context": "jp"})["context"],
            "box": box if box is not None else [150, 240, 580, 425]}


def provider_response(regions=None, finish_reason="stop", content=None):
    if content is None:
        content = json.dumps({"regions": regions})
    return json.dumps({"id": "maas-test-001", "model": index.MODEL_NAME, "choices": [
        {"finish_reason": finish_reason, "message": {"content": content}}
    ], "usage": {"prompt_tokens": 523, "completion_tokens": 91, "total_tokens": 614}}).encode()


def response_body(response):
    return json.loads(response["body"])


class CloudTests(unittest.TestCase):
    def test_proxy_decodes_functiongraph_envelope(self):
        request = with_photo()
        request["body"] = base64.b64encode(request["body"].encode()).decode()
        request["isBase64Encoded"] = True
        jpeg, context = index.parse_request(request)
        self.assertEqual(context, "auto")
        with Image.open(io.BytesIO(base64.b64decode(jpeg))) as image:
            self.assertEqual(image.size, (128, 72))
            self.assertFalse(image.getexif())

    def test_original_orientation_cannot_shift_returned_bubbles(self):
        with self.assertRaises(index.InvalidPhoto):
            index.parse_request(with_photo(orientation=6))

    def test_consent_required_before_provider_call(self):
        client = MagicMock()
        response = index.analyze(with_photo(consent=""), client)
        self.assertEqual(response["statusCode"], 403)
        client.assert_not_called()

    def test_non_jpeg_cannot_reach_provider(self):
        request = with_photo()
        request["body"] = json.dumps({"jpeg": "VVVVVVVVVVVV", "context": "auto", "consentVersion": "2026-12-02"})
        client = MagicMock()
        self.assertEqual(index.analyze(request, client)["statusCode"], 400)
        client.assert_not_called()

    def test_uncertain_or_forged_evidence_is_filtered(self):
        values = [
            prediction("au_barbie", "BARBIE"),
            prediction("au_barbie", "BARBIES BBQ"),
            prediction("jp_temizu", "fake observation", visual="basin_and_ladle_at_shrine"),
            prediction("unknown"),
            {"box": [32, 44, 150, 200], "displaySentence": "这是模型的说法。"},
            prediction(box=[True, 0, 30, 90]),
            prediction(box=[100, 200, 1200, 400]),
            prediction(box=[100, 200, 48, 400]),
        ]
        for entry in values:
            self.assertEqual(index.ground_prediction({"regions": [entry]}, "au"), [])
        self.assertEqual(index.ground_prediction({"regions": [prediction()]}, "jp"), [])

    def test_temizu_requires_context_and_two_visible_cues(self):
        candidate = prediction("jp_temizu", "", visual="basin_and_ladle_at_shrine")
        self.assertEqual(index.ground_prediction({"regions": [candidate]}, "auto"), [])
        self.assertEqual(index.ground_prediction({"regions": [prediction("jp_temizu", "")]}, "jp"), [])
        self.assertEqual(index.ground_prediction({"regions": [candidate]}, "jp")[0]["id"], "jp_temizu")

    def test_duplicate_regions_visual_overlap_and_cap(self):
        first = prediction()
        second = prediction("jp_otoshi", "お通し")
        output = index.ground_prediction({"regions": [first, first, second]}, "auto")
        self.assertEqual(len(output), 1)
        self.assertFalse("observedText" in output[0])

    def test_real_adapter_request_and_grounded_response_share_trace(self):
        upstream = MagicMock()
        reader = upstream.open.return_value.__enter__.return_value
        reader.read.return_value = provider_response([prediction()])
        with patch.object(index, "build_opener", return_value=upstream), patch.dict(os.environ, {
            "CULTURALPOP_CLOUD_ENABLED": "true", "MAAS_API_KEY": "unit-test-token",
        }, clear=True), redirect_stdout(io.StringIO()) as log:
            response = index.handler(with_photo(), None)
        self.assertEqual(response["statusCode"], 200)
        body = response_body(response)
        self.assertEqual(body["mode"], "live")
        self.assertEqual(body["bubbles"][0]["displaySentence"], prediction()["sentence"])
        self.assertNotEqual(body["bubbles"][0]["displaySentence"], index.CUES["us_ped_xing"]["sentence"])
        self.assertEqual(body["model"], index.MODEL_NAME)
        self.assertEqual(json.loads(log.getvalue())["providerCompletionId"], "maas-test-001")
        self.assertEqual(json.loads(log.getvalue())["usage"]["total_tokens"], 614)
        self.assertEqual(json.loads(log.getvalue())["requestId"], body["requestId"])
        self.assertNotIn("unit-test-token", log.getvalue())
        request = upstream.open.call_args.args[0]
        sent = json.loads(request.data)
        self.assertEqual(request.full_url, "https://api.modelarts-maas.com/v2/chat/completions")
        self.assertEqual(sent["model"], "deepseek-v4.1-flash-1017")
        self.assertEqual(sent["thinking"], {"type": "disabled"})
        self.assertEqual(sent["max_completion_tokens"], 720)
        self.assertTrue(sent["messages"][1]["content"][1]["image_url"]["url"].startswith("data:image/jpeg;base64,"))

    def test_unreliable_result_returns_zero_bubbles(self):
        with redirect_stdout(io.StringIO()):
            response = index.analyze(with_photo(), lambda jpeg, context: index.ModelResult({"regions": []}, index.MODEL_NAME, "test-empty", {}))
        self.assertEqual((response["statusCode"], response_body(response)["status"]), (200, "no_reliable_information"))
        self.assertEqual(response_body(response)["bubbles"], [])

    def test_no_credentials_uses_real_failure_path_without_network(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(index, "build_opener") as opener, redirect_stdout(io.StringIO()):
            response = index.handler(with_photo(), None)
        self.assertEqual(response["statusCode"], 503)
        self.assertEqual(response_body(response)["status"], "error")
        opener.assert_not_called()

    def test_uncatalogued_explanation_reaches_client_and_evidence_stays_private(self):
        item = prediction(None, "おみくじ", evidence="写有おみくじ的牌子和小纸签",
                          sentence="日本一些神社里，人们把写着运势的小纸签叫おみくじ。")
        result = index.ModelResult({"regions": [item]}, index.MODEL_NAME, "test-novel", {})
        with redirect_stdout(io.StringIO()) as log:
            response = index.analyze(with_photo("jp"), lambda jpeg, context: result)
        bubbles = response_body(response)["bubbles"]
        self.assertEqual(bubbles, [{"id": "live_1", "bbox": [.15, .24, .58, .425],
                                   "displaySentence": item["sentence"]}])
        self.assertNotIn(item["evidence"], response["body"])
        self.assertNotIn(item["sentence"], log.getvalue())

    def test_mismatched_context_and_novel_label_cannot_skip_catalog_rules(self):
        barbie = prediction(None, "BARBIE BBQ", region="au", sentence="这里指的是烧烤聚会。")
        self.assertEqual(index.ground_prediction({"regions": [barbie]}, "auto"), [])
        self.assertEqual(index.ground_prediction({"regions": [barbie]}, "jp"), [])
        self.assertEqual(index.ground_prediction({"regions": [prediction("au_barbie", "BARBIE BBQ")]}, "auto"), [])

    def test_output_safety_rejects_empty_evidence_and_unsafe_copy(self):
        for item in (
            prediction(None, "おみくじ", evidence=" "),
            prediction(None, "おみくじ", evidence="电话写着 123456789"),
            prediction(None, "おみくじ", sentence="打开 https://example.org。"),
            prediction(None, "おみくじ", sentence="去看它。第二句。"),
            prediction(None, "おみくじ", sentence="你必须跑过去。"),
        ):
            self.assertEqual(index.ground_prediction({"regions": [item]}, "jp"), [])

    def test_encrypted_functiongraph_context_is_used_for_auth(self):
        runtime = MagicMock()
        runtime.getUserData.return_value = "runtime-only-test-key"
        upstream = MagicMock()
        upstream.open.return_value.__enter__.return_value.read.return_value = provider_response([])
        with patch.object(index, "build_opener", return_value=upstream), patch.dict(os.environ, {
            "CULTURALPOP_CLOUD_ENABLED": "true",
        }, clear=True), redirect_stdout(io.StringIO()) as log:
            response = index.handler(with_photo(), runtime)
        runtime.getUserData.assert_called_once_with("MAAS_API_KEY")
        self.assertEqual(response["statusCode"], 200)
        self.assertEqual(upstream.open.call_args.args[0].get_header("Authorization"), "Bearer runtime-only-test-key")
        self.assertNotIn("runtime-only-test-key", log.getvalue())

    def test_malformed_truncated_or_quota_failures_are_service_failures(self):
        upstream = MagicMock()
        for value, expected in (
            (provider_response([], finish_reason="length"), "model_incomplete"),
            (provider_response([], content="bad JSON"), "model_output_shape"),
            (provider_response(None), "model_output_shape"),
        ):
            upstream.open.return_value.__enter__.return_value.read.return_value = value
            with patch.object(index, "build_opener", return_value=upstream), patch.dict(os.environ, {
                "CULTURALPOP_CLOUD_ENABLED": "true", "MAAS_API_KEY": "unit-test-token",
            }, clear=True), redirect_stdout(io.StringIO()) as log:
                response = index.handler(with_photo(), None)
            self.assertEqual(response["statusCode"], 503)
            self.assertEqual(json.loads(log.getvalue())["stage"], expected)
        upstream.open.side_effect = HTTPError(index.DEFAULT_ENDPOINT, 429, "rate limited", {}, None)
        with patch.object(index, "build_opener", return_value=upstream), patch.dict(os.environ, {
            "CULTURALPOP_CLOUD_ENABLED": "true", "MAAS_API_KEY": "unit-test-token",
        }, clear=True), redirect_stdout(io.StringIO()) as log:
            response = index.handler(with_photo(), None)
        self.assertEqual(response["statusCode"], 503)
        self.assertEqual(json.loads(log.getvalue())["providerHttpStatus"], 429)

    def test_route_and_method_matching(self):
        self.assertEqual(index.handler({"httpMethod": "GET", "path": "/v1/analyze"}, None)["statusCode"], 405)
        self.assertEqual(index.handler({"httpMethod": "POST", "path": "/"}, None)["statusCode"], 404)


if __name__ == "__main__":
    unittest.main()
