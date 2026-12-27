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
    def test_numeric_order_and_scoped_delivery(self):
        self.assertEqual(apple.build_number("99.9"), apple.build_number("99.09.0"))
        self.assertLess(apple.build_number("99.99.99"), apple.build_number("100.0.2"))
        self.assertGreater(apple.build_number("2.10"), apple.build_number("2.9"))
        for bad in ("", "1.a", "1.2.3.4", "0.0.1", "9..1"):
            with self.assertRaises(SystemExit):
                apple.build_number(bad)
        attrs = dict(platform="IOS", cfBundleShortVersionString="1.0.0", cfBundleVersion="100.0.2")
        data = {"data": [{"attributes": attrs}]}
        with self.assertRaisesRegex(SystemExit, "lower"):
            apple.guard_order(data, None, "1.0.0", "99.99.99", True)
        apple.guard_order(data, None, "1.0.1", "99.99.99", True)
        attrs["platform"] = "MAC_OS"
        apple.guard_order(data, None, "1.0.0", "99.99.99", True)

    def test_adaptive_candidate_requires_complete_older_apple_history(self):
        attrs = dict(platform="IOS", cfBundleShortVersionString="1.0.0",
                     cfBundleVersion="100.0.2")
        page = {"data": [{"attributes": attrs}]}
        apple.guard_order(page, None, "1.0.0", "100.0.3", uploads=True)
        with self.assertRaisesRegex(SystemExit, "additional pages"):
            apple.guard_order({**page, "links": {"next": "more"}}, None,
                              "1.0.0", "100.0.3", uploads=True)
        for prior in ("100.0.3", "100.0.4"):
            attrs["cfBundleVersion"] = prior
            with self.assertRaisesRegex(SystemExit, "duplicate or lower"):
                apple.guard_order(page, None, "1.0.0", "100.0.3", uploads=True)

    def test_final_candidate_order(self):
        attrs = dict(platform="IOS", cfBundleShortVersionString="1.0.0",
                     cfBundleVersion="100.0.3")
        history = {"data": [{"attributes": attrs}]}
        apple.guard_order(history, None, "1.0.0", "199.99.99", uploads=True)
        for previous in ("199.99.99", "200.0"):
            attrs["cfBundleVersion"] = previous
            with self.assertRaisesRegex(SystemExit, "duplicate or lower"):
                apple.guard_order(history, None, "1.0.0", "199.99.99", uploads=True)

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
        with patch.object(apple, 'recent', return_value=[]), patch.object(apple, 'get', side_effect=[apps, *builds]) as get, \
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

    def test_read_only_lookup_uses_linked_platform_and_release(self):
        row = {'attributes': {'version': '29.9', 'processingState': 'VALID'},
               'relationships': {'preReleaseVersion': {'data': {'type': 'preReleaseVersions', 'id': 'v'}}}}
        related = {'type': 'preReleaseVersions', 'id': 'v',
                   'attributes': {'version': '1.0.0', 'platform': 'IOS'}}
        data = {'data': [row], 'included': [related]}
        with patch.object(apple, 'document', side_effect=[data, data, {'data': []}]), redirect_stdout(io.StringIO()):
            self.assertEqual(apple.recent(None, '1', '1.0.0', '29.9'), [row])
            related['attributes']['platform'] = 'MAC_OS'
            self.assertEqual(apple.recent(None, '1', '1.0.0', '29.9'), [])

    def test_pending_delivery_blocks_duplicate_even_without_build(self):
        upload = {'attributes': {'platform': 'IOS', 'cfBundleShortVersionString': '1.0.0',
                                 'cfBundleVersion': '29.9', 'state': {'state': 'PROCESSING'}}}
        apps = {'data': [{'id': '1', 'attributes': {'bundleId': 'app'}}]}
        with patch.object(apple, 'document', side_effect=[apps, {'data': []}, {'data': []}, {'data': [upload]}]), \
                redirect_stdout(io.StringIO()), self.assertRaisesRegex(SystemExit, 'duplicate'):
            apple.check(None, 'app', '1.0.0', '29.9', 'before')

    def test_catalog_reads_only_configured_products_and_reports_coverage(self):
        prefix = "com.ilahi.tefekkur."
        def rows(key, path, params):
            if path == "apps":
                return [{"id": "1", "attributes": {"bundleId": "app"}}]
            if path.endswith("subscriptionGroups"):
                return [{"id": "2"}]
            if path.endswith("subscriptions"):
                return [{"id": i, "attributes": {"productId": prefix + i, "state": "READY_TO_SUBMIT",
                                                 "subscriptionPeriod": term}}
                        for i, term in (("annual", "ONE_YEAR"), ("monthly", "ONE_MONTH"))]
            if path.endswith("inAppPurchasesV2"):
                return [{"id": "3", "attributes": {"productId": prefix + "lifetime_access",
                         "state": "READY_TO_SUBMIT", "inAppPurchaseType": "NON_CONSUMABLE"}}]
            return [{"attributes": {}, "relationships": {"territory": {"data": {"id": "TUR"}}}}]

        def record(key, path, params, version, single=False):
            if path.endswith("Localizations"):
                self.assertFalse(single)
                self.assertEqual(version, "v1" if path.startswith("subscriptions/") else "v2")
                return {"data":[{"attributes":{"locale":"tr","description":"Reklamsız Dua Bırak"}}]}
            self.assertTrue(single)
            if path.endswith("iapPriceSchedule"):
                return {"data": {"id": "prices"}}
            return {"data": {"relationships": {"availableTerritories": {
                "meta": {"paging": {"total": 175}}, "data": [{"id": "USA"}]}}}}

        output = io.StringIO()
        with patch.object(apple, 'get', rows), patch.object(apple, 'document', record), redirect_stdout(output):
            apple.catalog(None, "app")
        self.assertEqual(output.getvalue().count("TUR unconfirmed"), 3)
        self.assertEqual(output.getvalue().count("TUR True"), 3)
        self.assertEqual(output.getvalue().count("prayer mention True ad-free mention True"), 3)
        self.assertNotIn("Reklamsız Dua Bırak",output.getvalue())

    def test_cursor_history_checks_later_builds_without_following_remote_url(self):
        resource = "apps/1/buildUploads"
        link = "https://api.appstoreconnect.apple.com/v1/" + resource + "?cursor=x%2By&limit=2"
        first = {"data": [], "links": {"next": link}}
        last = {"data": [{"attributes": {"platform": "IOS", "cfBundleShortVersionString": "1.0.0",
                                         "cfBundleVersion": "200.0"}}]}
        with patch.object(apple, "document", side_effect=[first, last]) as request:
            data = apple.history(None, resource, {"limit": 50})
            self.assertEqual(request.call_args.args, (None, resource, {"limit": 50, "cursor": "x+y"}))
            with self.assertRaisesRegex(SystemExit, "duplicate"):
                apple.guard_order(data, None, "1.0.0", "200.0", True)
        for url in (link, link.replace("apple.com", "example.org"), link.replace("apps/1", "apps/2")):
            page = {"data": [], "links": {"next": url}}
            with patch.object(apple, "document", return_value=page), self.assertRaises(SystemExit):
                apple.history(None, resource, {})
        with patch.object(apple, "document", return_value={"data": [], "meta": {"paging": {"total": 1}}}):
            with self.assertRaises(SystemExit):
                apple.history(None, resource, {})
