"""Validate Firebase release inputs and the signer without printing credentials."""
import base64
from hashlib import sha1, sha256
import json
import os
from pathlib import Path
import re
import sys

PACKAGE = 'com.ilahi.tefekkur'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(value, length):
    value = value.strip().replace(':', '').upper()
    require(re.fullmatch('[0-9A-F]{%d}' % length, value), 'Invalid certificate fingerprint')
    return value


def check_config(original, release, fingerprint):
    for field in ('project_id', 'project_number'):
        require(original['project_info'][field] == release['project_info'][field],
                'Unexpected Firebase project')

    def app(config):
        clients = [c for c in config['client']
                   if c['client_info']['android_client_info']['package_name'] == PACKAGE]
        require(len(clients) == 1, 'Missing or duplicate Android app')
        return clients[0]

    client = app(release)
    require(app(original)['client_info']['mobilesdk_app_id'] == client['client_info']['mobilesdk_app_id'],
            'Wrong Firebase application')
    oauth = [row for row in client.get('oauth_client', [])
             if row.get('client_id', '').endswith('.apps.googleusercontent.com')]
    require(any(row.get('client_type') == 3 for row in oauth), 'Missing Web OAuth client')
    require(any(row.get('client_type') == 1 and
                row['android_info']['package_name'] == PACKAGE and
                digest(row['android_info']['certificate_hash'], 40) == fingerprint
                for row in oauth), 'Missing Android OAuth client for this signing certificate')


def check_signers(report, expected):
    require('android debug' not in report.lower(), 'Debug certificate')
    for algorithm, pin in expected.items():
        values = re.findall(r'^Signer #\d+ certificate ' + algorithm + r' digest: ([0-9A-Fa-f]+)$',
                            report, re.MULTILINE)
        require(len(values) == 1 and digest(values[0], len(pin)) == pin, 'Signer changed')


PINS = {
    'SHA-1': 'F88510F1ECF6A84BA38E9136AB33D04E86608C33',
    'SHA-256': 'D44BE1B2389AA831F2552A264E06D522006DF7438C7E1802BF0B543D75DC52B6'
}


def main():
    expected = {'SHA-1': digest(os.environ['SHA1'], 40), 'SHA-256': digest(os.environ['SHA256'], 64)}
    require(expected == PINS, 'Certificate pins do not match the approved direct APK signer')
    if sys.argv[1] == 'config':
        path = Path('android/app/google-services.json')
        original = json.loads(path.read_bytes())
        incoming = os.getenv('CONFIG_B64')
        require(incoming, 'Missing ANDROID_GOOGLE_SERVICES_JSON_BASE64')
        data = base64.b64decode(''.join(incoming.split()), validate=True)
        check_config(original, json.loads(data), expected['SHA-1'])
        path.write_bytes(data)
        return
    if sys.argv[1] == 'cert':
        der = Path(sys.argv[2]).read_bytes()
        require(sha256(der).hexdigest().upper() == expected['SHA-256'] and
                sha1(der).hexdigest().upper() == expected['SHA-1'], 'Keystore certificate changed')
    elif sys.argv[1] == 'apk':
        check_signers(Path(sys.argv[2]).read_text(), expected)
        for name, value in expected.items():
            print(name, ':'.join(re.findall('..', value)))
    else:
        raise ValueError('Unknown operation')


if __name__ == '__main__':
    main()
