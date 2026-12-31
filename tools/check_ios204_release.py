"""Validate live HTTPS responses. Pipe the pin JSON into check_pin_readiness."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

BASE = "https://185.246.113.16.nip.io"
REF = "refs/heads/feature/crystal-204-dua-rewarded"
REPO = "egoshie/ilahi-tefekkur"


def deferred(env, source):
    wanted = env.get("IOS204_DEFERRED_S2S_SHA", "")
    if env.get("PILOT_SHA"):
        raise ValueError("The historical pin pilot cannot authorize iOS 204.")
    if not wanted:
        return False
    if (not re.fullmatch("[0-9a-f]{40}", wanted)
            or env.get("GITHUB_SHA") != wanted
            or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch"
            or env.get("GITHUB_REPOSITORY") != REPO
            or env.get("GITHUB_REF") != REF
            or re.findall(r"^version:.*$", source, re.M) != ["version: 1.0.0+204"]):
        raise ValueError("Deferred S2S does not match this release.")
    return True


def ios205(env, source):
    sha = env.get("IOS205_SHA", "")
    mode = env.get("IOS205_SHARING_OFF", "false")
    if (not re.fullmatch("[0-9a-f]{40}", sha)
            or env.get("GITHUB_SHA") != sha
            or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch"
            or env.get("GITHUB_REPOSITORY") != REPO
            or env.get("GITHUB_REF") != "refs/heads/feature/crystal-205-ios-accounts"
            or env.get("PILOT_SHA") or env.get("IOS204_DEFERRED_S2S_SHA")
            or mode not in ("true", "false")
            or re.findall(r"^version:.*$", source, re.M) != ["version: 1.0.0+205"]):
        raise ValueError("Wrong iOS 205 signing scope")
    return mode == "true"


def ios206(env, source):
    sha = env.get("IOS206_SHA", "")
    mode = env.get("IOS206_SHARING_OFF", "false")
    if (not re.fullmatch("[0-9a-f]{40}", sha)
            or env.get("GITHUB_SHA") != sha
            or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch"
            or env.get("GITHUB_REPOSITORY") != REPO
            or env.get("GITHUB_REF") != "refs/heads/feature/crystal-206-ios-community"
            or env.get("PILOT_SHA") or env.get("IOS204_DEFERRED_S2S_SHA")
            or mode not in ("true", "false")
            or re.findall(r"^version:.*$", source, re.M) != ["version: 1.0.0+206"]):
        raise ValueError("Wrong iOS 206 signing scope")
    return mode == "true"


def ios207(env, source):
    sha = env.get("IOS207_SHA", "")
    mode = env.get("IOS207_SHARING_OFF", "false")
    if (not re.fullmatch("[0-9a-f]{40}", sha)
            or env.get("GITHUB_SHA") != sha
            or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch"
            or env.get("GITHUB_REPOSITORY") != REPO
            or env.get("GITHUB_REF") != "refs/heads/feature/crystal-207-ios-community"
            or env.get("PILOT_SHA") or env.get("IOS204_DEFERRED_S2S_SHA")
            or mode != "false"
            or re.findall(r"^version:.*$", source, re.M) != ["version: 1.0.0+207"]):
        raise ValueError("Wrong iOS 207 signing scope")
    return mode == "true"


def ios208(env, source):
    sha = env.get("IOS208_SHA", "")
    mode = env.get("IOS208_SHARING_OFF", "false")
    if (not re.fullmatch("[0-9a-f]{40}", sha)
            or env.get("GITHUB_SHA") != sha
            or env.get("GITHUB_EVENT_NAME") != "workflow_dispatch"
            or env.get("GITHUB_REPOSITORY") != REPO
            or env.get("GITHUB_REF") != "refs/heads/feature/crystal-208-ios-comments"
            or env.get("PILOT_SHA") or env.get("IOS204_DEFERRED_S2S_SHA")
            or mode != "false"
            or re.findall(r"^version:.*$", source, re.M) != ["version: 1.0.0+208"]):
        raise ValueError("Wrong iOS 208 signing scope")
    return mode == "true"


def unique(pairs):
    data = {}
    for k, v in pairs:
        if k in data:
            raise ValueError("Duplicate JSON field")
        data[k] = v
    return data


def parse(body, status, media):
    if status != "200" or media.split(";")[0].lower().strip() != "application/json":
        raise ValueError("Unexpected HTTP response")
    if len(body) > 2048:
        raise ValueError("Oversize response")
    data = json.loads(body.decode("utf-8"), object_pairs_hook=unique,
                      parse_constant=reject_constant)
    if not isinstance(data, dict):
        raise ValueError("Expected an object")
    return data


def reject_constant(_):
    raise ValueError("Invalid JSON number")


def fetch(path):
    # -q first ignores user curlrc. Do not follow redirects or retry on error.
    result = subprocess.run([
        "curl", "-q", "--proto", "=https", "--silent", "--show-error",
        "--max-time", "12", "--max-filesize", "2048", "--max-redirs", "0",
        "--header", "X-Huzur-Platform: ios", "--header", "Cache-Control: no-cache, no-store",
        "--write-out", "\n%{http_code}\n%{content_type}", BASE + path,
    ], stdout=subprocess.PIPE, check=True, timeout=16)
    body, status, media = result.stdout.rsplit(b"\n", 2)
    return parse(body, status.decode("ascii"), media.decode("ascii"))


def check(waiting, read=fetch, *, live_only=False):
    health = read("/health")
    if health.get("status") != "ok" or health.get("database") != "ok":
        raise ValueError("Service or database not healthy")
    pin = read("/v1/dua/pins/readiness")
    share = read("/v1/dua/sharing/readiness")
    if share.get("purpose") != "share-v1" or share.get("platform") != "ios":
        raise ValueError("Unexpected iOS sharing contract")
    if live_only and share.get("phase") != "live":
        raise ValueError("207 requires iOS sharing live")
    if waiting:
        if share.get("phase") != "off" or share.get("ready") is not False:
            raise ValueError("Deferred test requires explicit off and ready=false")
    elif share.get("phase") not in ("pilot", "live") or share.get("ready") is not True:
        raise ValueError("Normal signing requires an active iOS sharing pilot or release")
    return pin


if __name__ == "__main__":
    try:
        scope = {(): deferred, ("--ios-build", "205"): ios205, ("--ios-build", "206"): ios206, ("--ios-build", "207"): ios207, ("--ios-build", "208"): ios208}.get(tuple(sys.argv[1:]))
        if scope is None:
            raise ValueError("Unknown signing scope")
        mode = scope(os.environ, Path("pubspec.yaml").read_text())
        if scope in (ios206, ios207, ios208):
            accounts = fetch("/v1/ios/readiness")
            if accounts.get("purpose") != "ios-accounts-v1" or accounts.get("ready") is not True:
                raise ValueError("iOS email service is not configured")
        pin = check(mode, live_only=scope in (ios207, ios208))
    except (ValueError, subprocess.SubprocessError, OSError) as exc:
        raise SystemExit("iOS readiness failed: " + type(exc).__name__) from None
    print("iOS sharing explicitly off" if mode else "iOS sharing enabled", file=sys.stderr)
    print(json.dumps(pin, allow_nan=False))
