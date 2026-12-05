import io
import json
import threading
import unittest
from contextlib import redirect_stdout
from http.client import HTTPConnection
from unittest.mock import patch

from cloud import index
from cloud.server import DemoServer
from test_cloud import with_photo, prediction


class ServerTests(unittest.TestCase):
    def setUp(self):
        self.server = DemoServer(('127.0.0.1', 0), token='test-demo-token-with-24-chars', max_calls=1)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()

    def request(self, method, path, body=None, auth=True):
        connection = HTTPConnection(*self.server.server_address, timeout=5)
        headers = {'Content-Type': 'application/json'}
        if auth:
            headers['Authorization'] = 'Bearer ' + self.server.token
        connection.request(method, path, body=body, headers=headers)
        response = connection.getresponse()
        result = (response.status, response.read())
        connection.close()
        return result

    def test_preview_never_calls_provider_and_does_not_expose_local_files(self):
        with patch.object(index, 'call_maas') as model:
            self.assertEqual(self.request('GET', '/')[0], 200)
            self.assertEqual(self.request('GET', '/samples/road.jpg')[0], 200)
            self.assertEqual(self.request('GET', '/samples/../cloud/index.py')[0], 404)
            self.assertEqual(self.request('POST', '/v1/analyze', with_photo()['body'])[0], 503)
            model.assert_not_called()

    def test_auth_invalid_consent_live_budget_and_real_response_envelope(self):
        self.server.live = True
        result = index.ModelResult({'regions': [prediction()]}, index.MODEL_NAME, 'http-test', {})
        with patch.object(index, 'configured_key', return_value='test-provider-key'), \
             patch.object(index, 'call_maas', return_value=result) as model, redirect_stdout(io.StringIO()):
            self.assertEqual(self.request('POST', '/v1/analyze', with_photo()['body'], auth=False)[0], 401)
            self.assertEqual(self.request('POST', '/v1/analyze', with_photo(consent='bad')['body'])[0], 403)
            self.assertEqual(self.server.calls, 0)
            status, raw = self.request('POST', '/v1/analyze', with_photo()['body'])
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(raw)['mode'], 'live')
            self.assertEqual(json.loads(raw)['bubbles'][0]['id'], 'us_ped_xing')
            self.assertEqual(self.request('POST', '/v1/analyze', with_photo()['body'])[0], 429)
            model.assert_called_once()

    def test_length_cap_and_wrong_content_type(self):
        self.server.live = True
        with patch.object(index, 'configured_key', return_value='test-provider-key'), patch.object(index, 'call_maas') as model:
            connection = HTTPConnection(*self.server.server_address, timeout=5)
            connection.putrequest('POST', '/v1/analyze')
            connection.putheader('Authorization', 'Bearer ' + self.server.token)
            connection.putheader('Content-Type', 'application/json')
            connection.putheader('Content-Length', str(index.MAX_BODY+1))
            connection.endheaders()
            response = connection.getresponse()
            self.assertEqual(response.status, 413)
            response.read()
            connection.close()
            connection = HTTPConnection(*self.server.server_address, timeout=5)
            connection.request('POST', '/v1/analyze', b'{}', {'Authorization': 'Bearer ' + self.server.token, 'Content-Type': 'text/plain'})
            response = connection.getresponse()
            self.assertEqual(response.status, 415)
            response.read()
            connection.close()
            model.assert_not_called()
