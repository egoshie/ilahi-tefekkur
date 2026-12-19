"""Pre-signing gate. Consume only the public, non-personal readiness response."""
import json
import sys


def ready(response):
    return (isinstance(response, dict)
            and response.get('capability') == 's2s-v2'
            and response.get('game_id') == '800527360'
            and response.get('placement') == 'BP_Rewarded_iOS'
            and response.get('phase') == 'live'
            and response.get('verified_pair') is True
            and response.get('build') == '199.99.99')


if __name__ == '__main__':
    try:
        payload = json.loads(sys.stdin.buffer.read(2049))
    except (ValueError, UnicodeError):
        raise SystemExit("No valid pin readiness record.") from None
    if not ready(payload):
        raise SystemExit("No verified pair of Unity deliveries on the live profile.")
    print("Pin delivery gate passed.")
