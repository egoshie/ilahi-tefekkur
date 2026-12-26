import unittest

from android_release import check_signers, check_config, digest, PACKAGE


class IdentityTests(unittest.TestCase):
    def test_two_builds_require_exact_same_certificate(self):
        pins = {"SHA-1": "AB"*20, "SHA-256": "CD"*32}
        report = "\n".join(f"Signer #1 certificate {alg} digest: {value.lower()}" for alg, value in pins.items())
        check_signers(report, pins)
        check_signers(report + '\nVerified using v3 scheme: true', pins)
        for other in (report.replace('cd','00'), report.replace('ab','01'),
                      report+"\n"+report, report+"\nAndroid Debug", ''):
            with self.assertRaises(ValueError):
                check_signers(other, pins)

    def test_oauth_match(self):
        pin = digest(':'.join(['aa']*20),40)
        info = dict(android_client_info=dict(package_name=PACKAGE), mobilesdk_app_id="test")
        config = dict(project_info=dict(project_id="fixture",project_number="100"),
                      client=[dict(client_info=info, oauth_client=[])])
        for kind in [3,1]:
            with self.assertRaises(ValueError):
                check_config(config, config, pin)
            config["client"][0]["oauth_client"].append(
                dict(client_id="stub.apps.googleusercontent.com",client_type=kind,
                     android_info=dict(package_name=PACKAGE,certificate_hash=pin)))
        check_config(config, config, pin)
        with self.assertRaises(ValueError):
            check_config(config, config, 'B'*40)

