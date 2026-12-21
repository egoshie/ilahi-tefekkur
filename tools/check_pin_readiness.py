"""Pre-signing gate. Consume only the public, non-personal readiness response."""
import json
import sys
import os
import re
from pathlib import Path


# The server contract is versioned independently from the iOS binary.
BACKEND_RELEASE = '199.99.99'
IOS_BUILD = '200.0'


def ready(response):
    return (isinstance(response, dict)
            and response.get('capability') == 's2s-v2'
            and response.get('game_id') == '800527360'
            and response.get('placement') == 'BP_Rewarded_iOS'
            and response.get('phase') == 'live'
            and response.get('verified_pair') is True
            and response.get('build') == BACKEND_RELEASE)


def pilot_allowed(sha, env):
    return (bool(re.fullmatch("[a-f0-9]{40}", sha))
            and env.get("GITHUB_EVENT_NAME") == "workflow_dispatch"
            and env.get("GITHUB_REPOSITORY") == "egoshie/ilahi-tefekkur"
            and env.get("GITHUB_REF") == "refs/heads/feature/crystal-99.99.99-adaptive"
            and env.get("GITHUB_SHA") == sha)


if __name__ == '__main__':
    if sys.argv[1:2] == ["--ios-build"]:
        if (sys.argv[2:] != [IOS_BUILD] or
                f"version: 1.0.0+{IOS_BUILD}" not in Path("pubspec.yaml").read_text().splitlines()):
            raise SystemExit("iOS build mismatch")
    elif len(sys.argv) > 1:
        if (len(sys.argv) != 3 or sys.argv[1] != "--pilot"
                or not pilot_allowed(sys.argv[2], os.environ)):
            raise SystemExit("TestFlight pilot authorization did not match this run.")
        if "version: 1.0.0+199.99.99" not in Path("pubspec.yaml").read_text().splitlines():
            raise SystemExit("Pilot version mismatch.")
        print("TestFlight pilot only. No live verification claimed.")
        sys.exit(0)
    try:
        payload = json.loads(sys.stdin.buffer.read(2049))
    except (ValueError, UnicodeError):
        raise SystemExit("No valid pin readiness record.") from None
    if not ready(payload):
        raise SystemExit("No verified pair of Unity deliveries on the live profile.")
    print("Pin delivery gate passed.")
