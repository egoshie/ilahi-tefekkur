import base64
import io
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

import apple_build_status as apple


class BuildTests(unittest.TestCase):
    def test_signature_is_raw_es256(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(
                os.environ, APPSTORE_API_KEY_ID='dummy', APPSTORE_API_ISSUER_ID='dummy'):
            key = Path(tmp) / 'test.p8'
            subprocess.run(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey',
                            '-noout', '-out', str(key)], check=True)
            parts = apple.bearer(key).split('.')
            self.assertEqual(len(parts), 3)
            self.assertEqual(len(base64.urlsafe_b64decode(parts[2] + '==')), 64)
            with self.assertRaises(ValueError):
                apple.raw_signature(b'')

    def query(self, phase, *states):
        apps = [{'id': '1', 'attributes': {'bundleId': 'app'}}]
        builds = [[{'attributes': {'version': '29.9', 'processingState': state}}]
                  if state else [] for state in states]
        with patch.object(apple, 'get', side_effect=[apps, *builds]) as get, \
                patch.object(apple.time, 'sleep'), redirect_stdout(io.StringIO()):
            apple.check(None, 'app', '1.0.0', '29.9', phase)
            self.assertEqual(get.call_count, len(states) + 1)
            self.assertEqual(get.call_args.args[2], {
                'filter[app]': '1', 'filter[preReleaseVersion.platform]': 'IOS',
                'filter[preReleaseVersion.version]': '1.0.0',
                'filter[version]': '29.9', 'limit': 2})

    def test_duplicates_never_reach_upload(self):
        self.query('before', None)
        for state in ['VALID', 'PROCESSING', 'INVALID', 'FAILED']:
            with self.assertRaisesRegex(SystemExit, 'duplicate'):
                self.query('before', state)

    def test_accept_only_processed_valid_build(self):
        self.query('after', None, 'PROCESSING', 'VALID')
        with self.assertRaisesRegex(SystemExit, 'processing failed'):
            self.query('after', 'INVALID')
        with self.assertRaisesRegex(SystemExit, 'unconfirmed'):
            self.query('after', *(['PROCESSING'] * 31))
