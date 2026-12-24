#!/usr/bin/env python3
"""Raise the app's version before an Xcode Cloud build when Apple has closed it.

Xcode Cloud raises the build number by itself, but not the version (MARKETING_VERSION in the
Xcode project). Once Apple approves a version, that version takes no more builds, and the
upload is refused (ITMS-90186 / ITMS-90062). Before the build, this finds which versions Apple
has already approved or released, and if the project's version is one of them (or older), it
raises it in this build's checkout to the next patch version above the newest closed one.
Nothing is committed back; the repo keeps its own number.

Where it looks, best first:
  1. App Store Connect, when the workflow has these secret environment variables:
     ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY (the .p8 file's text; a "Developer" key is
     enough). This also sees versions that are approved but not released yet.
  2. Otherwise Apple's public App Store lookup, which only sees the version that is live.
It never fails a build: with no network or any error it keeps the version and says why.
Set CI_SKIP_VERSION_BUMP=1 in the workflow's environment to turn it off.

This is the same check as Cryptile's ci_scripts/next_version.py, for apps whose versions live
in project.pbxproj rather than an XcodeGen project.yml.

  python3 ci_scripts/next_version.py path/to/App.xcodeproj/project.pbxproj
"""
import base64, json, os, re, subprocess, sys, tempfile, time, urllib.parse

# App Store version states after which the version takes no new builds.
CLOSED = {
    "ACCEPTED", "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE",
    "PROCESSING_FOR_APP_STORE", "PROCESSING_FOR_DISTRIBUTION",
    "READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "PREORDER_READY_FOR_SALE",
    "REPLACED_WITH_NEW_VERSION", "DEVELOPER_REMOVED_FROM_SALE", "REMOVED_FROM_SALE",
}

# Xcode Cloud's CI_PRODUCT_PLATFORM -> App Store Connect platform.
PLATFORMS = {"iOS": "IOS", "macOS": "MAC_OS", "tvOS": "TV_OS", "visionOS": "VISION_OS", "watchOS": "IOS"}

VERSION_SETTING = re.compile(r'(MARKETING_VERSION = )"?([^";]*)"?;')
BUNDLE_SETTING = re.compile(r'PRODUCT_BUNDLE_IDENTIFIER = "?([^";]*)"?;')


def log(msg):
    print("next_version: " + msg)


def parse(v):
    """'1.0.3' -> (1, 0, 3); missing parts count as 0. None if it isn't a version."""
    if not re.fullmatch(r"\d+(\.\d+){0,2}", v or ""):
        return None
    parts = [int(p) for p in v.split(".")]
    return tuple(parts + [0] * (3 - len(parts)))


def text(t):
    return "%d.%d.%d" % t


def next_version(current, versions):
    """The version this build should use. `versions` is [(versionString, state)]. Keeps
    `current` unless a closed version is the same or newer, in which case it is one patch
    above the newest closed version."""
    cur = parse(current)
    if cur is None:
        return current
    closed = [parse(v) for v, s in versions if s in CLOSED and parse(v) is not None]
    if not closed:
        return current
    top = max(closed)
    if cur > top:
        return current
    return text((top[0], top[1], top[2] + 1))


def current_version(project_text):
    """The highest MARKETING_VERSION in the project (app, extensions and tests)."""
    found = [m.group(2) for m in VERSION_SETTING.finditer(project_text)]
    parsed = [(parse(v), v) for v in found if parse(v) is not None]
    if not parsed or len(parsed) != len(found):
        return None
    return max(parsed)[1]


def rewrite(project_text, version):
    """The project with every MARKETING_VERSION set to `version`, so app and extensions match."""
    return VERSION_SETTING.sub(lambda m: m.group(1) + version + ";", project_text)


def bundle_id(project_text):
    """Xcode Cloud's CI_BUNDLE_ID, else the shortest bundle ID in the project (the app's;
    extensions and tests add a suffix to it)."""
    if os.environ.get("CI_BUNDLE_ID"):
        return os.environ["CI_BUNDLE_ID"]
    ids = sorted({m.group(1) for m in BUNDLE_SETTING.finditer(project_text)}, key=len)
    return ids[0] if ids else None


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der):
    """An ECDSA signature as openssl writes it (DER) -> the 64-byte r||s a JWT wants."""
    def read_int(buf, i):
        assert buf[i] == 0x02
        n = buf[i + 1]
        val = buf[i + 2:i + 2 + n]
        return val.lstrip(b"\x00").rjust(32, b"\x00"), i + 2 + n
    assert der[0] == 0x30
    i = 3 if der[1] & 0x80 else 2
    r, i = read_int(der, i)
    s, _ = read_int(der, i)
    return r + s


def pem(key):
    """The .p8 text as a PEM, also when the secret lost its line breaks."""
    key = key.strip().replace("\\n", "\n")
    body = re.sub(r"-----[A-Z ]+-----|\s", "", key)
    lines = [body[i:i + 64] for i in range(0, len(body), 64)]
    return "-----BEGIN PRIVATE KEY-----\n" + "\n".join(lines) + "\n-----END PRIVATE KEY-----\n"


def token(key_id, issuer, key):
    head = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    now = int(time.time())
    body = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + 600,
                              "aud": "appstoreconnect-v1"}).encode())
    signing = (head + "." + body).encode()
    with tempfile.NamedTemporaryFile("w", suffix=".p8", delete=False) as f:
        f.write(pem(key))
        path = f.name
    try:
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", path], input=signing,
                             capture_output=True, check=True).stdout
    finally:
        os.unlink(path)
    return head + "." + body + "." + b64url(der_to_raw(der))


def get_json(url, jwt=None):
    cmd = ["curl", "-sS", "--fail", "-g", "--max-time", "30"]
    if jwt:
        cmd += ["-H", "Authorization: Bearer " + jwt]
    out = subprocess.run(cmd + [url], capture_output=True, check=True, timeout=60).stdout
    return json.loads(out)


def asc_versions(bundle, platform, jwt):
    """[(versionString, state)] for this app on this platform, from App Store Connect."""
    apps = get_json("https://api.appstoreconnect.apple.com/v1/apps?filter[bundleId]=%s&fields[apps]=bundleId"
                    % urllib.parse.quote(bundle), jwt).get("data", [])
    app = next((a for a in apps if a.get("attributes", {}).get("bundleId") == bundle), None)
    if app is None:
        return []
    url = ("https://api.appstoreconnect.apple.com/v1/apps/%s/appStoreVersions"
           "?filter[platform]=%s&limit=200&fields[appStoreVersions]=versionString,appStoreState,appVersionState"
           % (app["id"], platform))
    rows = []
    for item in get_json(url, jwt).get("data", []):
        a = item.get("attributes", {})
        for state in {a.get("appStoreState"), a.get("appVersionState")} - {None}:
            rows.append((a.get("versionString", ""), state))
    return rows


def lookup_versions(bundle, platform):
    """[(liveVersion, READY_FOR_SALE)] from the public App Store lookup, [] if not live."""
    url = "https://itunes.apple.com/lookup?bundleId=%s&country=us" % urllib.parse.quote(bundle)
    if platform == "MAC_OS":
        url += "&entity=macSoftware"
    results = get_json(url).get("results", [])
    return [(r["version"], "READY_FOR_SALE") for r in results
            if r.get("bundleId") == bundle and r.get("version")]


def closed_versions(bundle, platform):
    """Returns (versions, where they came from)."""
    key_id, issuer, key = (os.environ.get(k) for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY"))
    if key_id and issuer and key:
        try:
            return asc_versions(bundle, platform, token(key_id, issuer, key)), "App Store Connect"
        except Exception as e:  # fall back to the public lookup
            log("could not read App Store Connect (%s); trying the public App Store lookup" % type(e).__name__)
    return lookup_versions(bundle, platform), "the public App Store lookup"


def main(path):
    if os.environ.get("CI_SKIP_VERSION_BUMP") == "1":
        log("turned off (CI_SKIP_VERSION_BUMP=1)")
        return 0
    with open(path) as f:
        project = f.read()
    current = current_version(project)
    if current is None:
        log("MARKETING_VERSION is missing or isn't plain numbers; left as is")
        return 0
    bundle = bundle_id(project)
    if not bundle:
        log("no bundle ID found; keeping version %s" % current)
        return 0
    platform = PLATFORMS.get(os.environ.get("CI_PRODUCT_PLATFORM", "iOS"), "IOS")
    try:
        versions, source = closed_versions(bundle, platform)
    except Exception as e:  # never fail the build over this check
        log("could not check Apple (%s); keeping version %s" % (type(e).__name__, current))
        return 0
    chosen = next_version(current, versions)
    if chosen == current:
        log("version %s is still open for builds (checked %s)" % (current, source))
        return 0
    with open(path, "w") as f:
        f.write(rewrite(project, chosen))
    log("Apple already closed %s; this build uses %s (checked %s)" % (current, chosen, source))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1]))
    except Exception as e:  # never fail the build over this check
        log("skipped (%s)" % type(e).__name__)
        sys.exit(0)
