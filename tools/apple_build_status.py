"""Read-only App Store Connect check, scoped to the iOS app, release and build."""
import base64
import re
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def b64url(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b"=")


def raw_signature(der):
    # ES256 uses two 32-byte integers. OpenSSL produces a short DER sequence.
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ValueError("Invalid P-256 signature")
    index = 2
    result = b""
    for _ in range(2):
        if index + 2 > len(der) or der[index] != 2:
            raise ValueError("Expected DER integer")
        size = der[index + 1]
        index += 2
        number = der[index:index + size]
        if not 1 <= size <= 33 or len(number) != size or number[0] & 128:
            raise ValueError("Invalid DER integer")
        result += int.from_bytes(number, "big").to_bytes(32, "big")
        index += size
    if index != len(der):
        raise ValueError("Invalid trailing data")
    return result


def bearer(key):
    now = int(time.time())
    header = {"alg": "ES256", "kid": os.environ["APPSTORE_API_KEY_ID"], "typ": "JWT"}
    payload = {"iss": os.environ["APPSTORE_API_ISSUER_ID"], "iat": now - 5,
               "exp": now + 300, "aud": "appstoreconnect-v1"}
    data = b".".join(b64url(json.dumps(item, separators=(",", ":")).encode())
                     for item in (header, payload))
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(key)],
                         input=data, stdout=subprocess.PIPE, check=True).stdout
    return (data + b"." + b64url(raw_signature(sig))).decode("ascii")


def document(key, collection, fields, *, version="v1", single=False):
    url = f"https://api.appstoreconnect.apple.com/{version}/{collection}"
    if fields:
        url += "?" + urllib.parse.urlencode(fields)
    for attempt in range(3):
        request = urllib.request.Request(url)
        request.add_unredirected_header("Authorization", "Bearer " + bearer(key))
        try:
            with urllib.request.urlopen(request, timeout=25) as response:
                if response.status != 200 or response.url != url:
                    raise SystemExit("Unexpected App Store Connect response")
                data = json.load(response)
                if not isinstance(data.get("data"), dict if single else list):
                    raise SystemExit("Invalid App Store Connect response")
                return data
        except urllib.error.HTTPError as error:
            if error.code not in {408, 429, 500, 502, 503, 504} or attempt == 2:
                raise SystemExit(f"App Store Connect {collection} HTTP {error.code}") from None
        except (urllib.error.URLError, TimeoutError):
            if attempt == 2:
                raise SystemExit("App Store Connect did not respond") from None
        time.sleep(5 * (attempt + 1))


def get(key, collection, fields):
    return document(key, collection, fields)["data"]


def related(data, row, name):
    link = row.get("relationships", {}).get(name, {}).get("data") or {}
    return next((item for item in data.get("included", []) if
                 item["type"] == link.get("type") and item["id"] == link.get("id")), None)


def build_number(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9]{1,4}(?:\.[0-9]{1,2}){0,2}", value):
        raise SystemExit("Unverified CFBundleVersion format")
    parts = tuple(map(int, value.split(".")))
    if not parts[0]:
        raise SystemExit("Non-positive CFBundleVersion")
    return parts + (0,) * (3 - len(parts))


def guard_order(page, key, release, build, uploads=False):
    candidate = build_number(build)
    # Check both build and delivery history. Never follow a URL
    # from the API with authorization outside this collection/app.
    for row in page["data"]:
        attrs = row["attributes"]
        if uploads:
            train = {"version": attrs.get("cfBundleShortVersionString"),
                     "platform": attrs.get("platform")}
            number = attrs.get("cfBundleVersion")
        else:
            train = (related(page, row, "preReleaseVersion") or {}).get("attributes", {})
            number = attrs.get("version")
        if not train.get("platform") or not train.get("version") or not number:
            raise SystemExit("Incomplete build history; upload blocked")
        if train["platform"] == "IOS" and train["version"] == release:
            if build_number(number) >= candidate:
                raise SystemExit(f"Blocked duplicate or lower build {build}; Apple iOS {release}: {number}")
    if page.get("links", {}).get("next"):
        raise SystemExit("Incomplete build history (additional pages); upload blocked")


def history(key, collection, fields):
    """Use only the opaque cursor. Rebuild the request from the original app scope."""
    rows, included, seen = [], [], set()
    params = dict(fields)
    for _ in range(100):
        page = document(key, collection, params)
        rows.extend(page["data"])
        included.extend(page.get("included", []))
        link = (page.get("links") or {}).get("next")
        if not link:
            total = page.get("meta", {}).get("paging", {}).get("total")
            ids = [row["id"] for row in rows if row.get("id")]
            if (total is not None and total != len(rows)) or len(ids) != len(set(ids)):
                raise SystemExit("Apple history changed or is incomplete; upload blocked")
            print("Apple history", collection.split("/")[-1], len(rows), "rows,", len(seen)+1, "pages")
            return {"data": rows, "included": included}
        target = urllib.parse.urlsplit(link)
        cursors = urllib.parse.parse_qs(target.query).get("cursor", [])
        if (target.scheme != "https" or target.netloc != "api.appstoreconnect.apple.com"
                or target.path != "/v1/" + collection or target.fragment
                or len(cursors) != 1 or len(cursors[0]) > 4096 or cursors[0] in seen):
            raise SystemExit("Invalid Apple pagination; upload blocked")
        seen.add(cursors[0])
        params = {**fields, "cursor": cursors[0]}
    raise SystemExit("Incomplete Apple pagination; upload blocked")


def recent(key, app, release, build, *, verify_order=False):
    # Apple may return no results for a compound preReleaseVersion filter.
    # Verify the exact release through the actual relationship instead.
    data = history(key, "builds", {"filter[app]": app, "sort": "-uploadedDate",
                                     "include": "preReleaseVersion,buildBetaDetail", "limit": 100})
    if verify_order:
        guard_order(data, key, release, build)
    matches = []
    for index, row in enumerate(data["data"]):
        attrs = row["attributes"]
        pre = (related(data, row, "preReleaseVersion") or {}).get("attributes", {})
        if index == 0 or attrs["version"] == build:
            print("Apple build", pre.get("platform"), pre.get("version"), attrs["version"],
                  attrs.get("processingState"), attrs.get("uploadedDate"), flush=True)
        if attrs["version"] != build:
            continue
        if not pre.get("platform") or not pre.get("version"):
            raise SystemExit("Missing Apple release relationship")
        if pre["platform"] == "IOS" and pre["version"] == release:
            beta = (related(data, row, "buildBetaDetail") or {}).get("attributes", {})
            encryption = attrs.get("usesNonExemptEncryption")
            print("Apple usesNonExemptEncryption", encryption if type(encryption) is bool else "not reported",
                  "expired", attrs.get("expired"), flush=True)
            print("TestFlight internal", beta.get("internalBuildState"),
                  "external", beta.get("externalBuildState"), flush=True)
            if not verify_order and row.get("id") and attrs.get("processingState") == "VALID":
                try:
                    groups = history(key, "builds/" + row["id"] + "/betaGroups",
                                     {"fields[betaGroups]": "isInternalGroup", "limit": 100})["data"]
                    print("TestFlight assigned groups", len(groups), "internal",
                          sum(g["attributes"].get("isInternalGroup") is True for g in groups))
                except SystemExit:
                    print("TestFlight group membership could not be read")
            matches.append(row)
    if matches:
        return matches
    # A delivery can exist before Apple has indexed a build. Do not upload again.
    delivery = history(key, "apps/" + app + "/buildUploads",
                        {"sort": "-uploadedDate", "include": "build", "limit": 50})
    if verify_order:
        guard_order(delivery, key, release, build, True)
    for index, row in enumerate(delivery["data"]):
        attrs = row["attributes"]
        version, number = attrs.get("cfBundleShortVersionString"), attrs.get("cfBundleVersion")
        status = attrs.get("state") or {}
        if index == 0 or number == build:
            print("Apple delivery", attrs.get("platform"), version, number,
                  status.get("state"), attrs.get("uploadedDate"), flush=True)
        if (attrs.get("platform"), version, number) != ("IOS", release, build):
            continue
        if status.get("state") == "FAILED":
            print("Delivery errors", [item.get("code") for item in status.get("errors", [])])
            raise SystemExit("Apple rejected delivery. Inspect App Store Connect before retrying.")
        attached = related(delivery, row, "build")
        if attached:
            return [attached]
        return [{"attributes": {"version": build, "processingState": "PROCESSING"}}]
    return []


def check(key, bundle, release, build, mode):
    build_number(build)
    apps = get(key, "apps", {"filter[bundleId]": bundle, "limit": 2})
    if len(apps) != 1 or apps[0]["attributes"]["bundleId"] != bundle:
        raise SystemExit("Cannot identify the App Store Connect app")
    if mode == "before" and build == "207":
        # Read only. Never alter a review submission or other release here.
        try:
            page = document(key, "apps/" + apps[0]["id"] + "/appStoreVersions",
                            {"filter[platform]": "IOS", "limit": 10, "include": "build"})
            for row in page["data"]:
                attrs = row["attributes"]
                attached = (related(page,row,"build") or {}).get("attributes", {})
                print("Apple review", attrs.get("versionString"),
                      attrs.get("appStoreState") or attrs.get("appVersionState"),
                      "build", attached.get("version"), flush=True)
        except SystemExit:
            print("Apple review state unavailable", flush=True)
    filters = {"filter[app]": apps[0]["id"], "filter[version]": build,
               "filter[preReleaseVersion.version]": release,
               "filter[preReleaseVersion.platform]": "IOS", "limit": 2}
    for attempt in range(31):
        builds = [] if mode == "status" else get(key, "builds", filters)
        if not builds:
            builds = recent(key, apps[0]["id"], release, build, verify_order=mode == "before")
        if len(builds) > 1 or (builds and builds[0]["attributes"]["version"] != build):
            raise SystemExit("Ambiguous Apple build result")
        state = builds[0]["attributes"]["processingState"] if builds else "NOT_VISIBLE"
        if state not in {"VALID", "PROCESSING", "INVALID", "FAILED", "NOT_VISIBLE"}:
            raise SystemExit("Unknown Apple build state")
        print(f"Apple iOS {release} ({build}) {mode}: {state}", flush=True)
        if mode == "before":
            if builds:
                raise SystemExit("Build number already exists. Refusing duplicate upload.")
            return
        if state == "VALID":
            if builds[0]["attributes"].get("expired") is True:
                raise SystemExit("Apple build is expired")
            return
        if state in {"INVALID", "FAILED"}:
            raise SystemExit("Apple processing failed. Do not resubmit this build number.")
        if mode == "status":
            raise SystemExit("Apple processing not confirmed. No upload attempted.")
        if attempt < 30:
            time.sleep(20)
    raise SystemExit("Upload sent. Processing unconfirmed. Check Apple before any retry.")


def catalog(key, bundle):
    """Read product metadata only. Never feed ASC prices to the app or change a price."""
    apps = get(key, "apps", {"filter[bundleId]": bundle, "limit": 2})
    if len(apps) != 1 or apps[0]["attributes"]["bundleId"] != bundle:
        raise SystemExit("Cannot identify the App Store Connect app")
    app = "apps/" + apps[0]["id"]
    prefix = "com.ilahi.tefekkur."
    targets = {prefix + suffix for suffix in ("monthly", "annual", "lifetime_access")}
    found = set()
    errors = []

    def inspect(row, group=None):
        attrs = row["attributes"]
        pid = attrs["productId"]
        if pid not in targets:
            return
        found.add(pid)
        kind = attrs.get("subscriptionPeriod") or attrs.get("inAppPurchaseType")
        print("Product", pid, kind, attrs["state"], "group", group, flush=True)
        sub = group is not None
        route = ("subscriptions/" if sub else "inAppPurchases/") + row["id"]
        api = "v1" if sub else "v2"
        # Audit current public copy without logging descriptions, receipts or customer data.
        # The current text cannot establish historical entitlements.
        relation = "subscriptionLocalizations" if sub else "inAppPurchaseLocalizations"
        try:
            texts = document(key, route + "/" + relation, {"limit": 100}, version=api)
            if texts.get("links", {}).get("next"):
                raise SystemExit("Product metadata has additional pages")
            for localized in texts["data"]:
                info = localized["attributes"]
                language = info.get("locale", "")
                if not re.fullmatch(r"[A-Za-z-]{2,16}", language):
                    raise SystemExit("Unexpected product locale")
                body = " ".join(str(info.get(k, "")) for k in ("description", "name")).casefold()
                print("Product wording", pid, language, "prayer mention",
                      any(term in body for term in ("dua", "prayer", "دعاء", "أدعية")),
                      "ad-free mention", any(term in body for term in
                      ("reklamsız", "ad-free", "ad free", "without ads", "بدون إعلانات")))
        except SystemExit as exc:
            errors.append(str(exc))
        availability = "subscriptionAvailability" if sub else "inAppPurchaseAvailability"
        try:
            avail = document(key, route + "/" + availability,
                             {"include": "availableTerritories", "limit[availableTerritories]": 50},
                             version=api, single=True)["data"]
            regions = avail["relationships"]["availableTerritories"]
            codes = {item["id"] for item in regions["data"]}
            count = regions.get("meta", {}).get("paging", {}).get("total")
            turkey = "yes" if "TUR" in codes else "no" if count == len(codes) else "unconfirmed"
            print("Sale territories", pid, "total", count, "included", len(codes), "TUR", turkey, flush=True)
        except SystemExit as exc:
            errors.append(str(exc))
        try:
            if sub:
                routes = [route + "/prices"]
            else:
                schedule = document(key, route + "/iapPriceSchedule", {}, version=api, single=True)["data"]
                routes = ["inAppPurchasePriceSchedules/" + schedule["id"] + "/" + part
                          for part in ("manualPrices", "automaticPrices")]
            from datetime import datetime, timezone
            today = datetime.now(timezone.utc).date().isoformat()
            active = set()
            for price_route in routes:
                prices = get(key, price_route, {"include": "territory", "limit": 200})
                for price in prices:
                    attr = price["attributes"]
                    if ((attr.get("startDate") or today) <= today and
                            (not attr.get("endDate") or attr["endDate"] > today)):
                        active.add(price["relationships"]["territory"]["data"]["id"])
            print("Active price territories", pid, len(active), "TUR", "TUR" in active, flush=True)
        except SystemExit as exc:
            errors.append(str(exc))

    for index, group in enumerate(get(key, app + "/subscriptionGroups", {"limit": 200}), 1):
        for sub in get(key, "subscriptionGroups/" + group["id"] + "/subscriptions", {"limit": 200}):
            inspect(sub, index)
    for item in get(key, app + "/inAppPurchasesV2", {"limit": 200}):
        inspect(item)
    if found != targets:
        errors.append("Missing products " + ", ".join(sorted(targets - found)))
    if errors:
        raise SystemExit("Incomplete Apple catalog check. " + " | ".join(errors))


if __name__ == "__main__":
    if sys.argv[1] == "catalog":
        catalog(Path(sys.argv[2]), os.environ["APP_BUNDLE_ID"])
        sys.exit(0)
    phase, private_key, marketing_version, number = sys.argv[1:]
    if phase not in {"before", "after", "status"}:
        raise SystemExit("Expected before, after or status")
    check(Path(private_key), os.environ["APP_BUNDLE_ID"], marketing_version, number, phase)
