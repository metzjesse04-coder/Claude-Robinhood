#!/usr/bin/env python3
"""Short-lived App Store signing for CI, using the App Store Connect API.

    asc_signing.py setup    create a distribution certificate and App Store
                            profiles, install them on this Mac
    asc_signing.py cleanup  delete the profiles and revoke the certificate

The certificate's private key only ever lives on the build machine, so nothing
needs to be stored between runs. Revoking a distribution certificate doesn't
affect builds already uploaded to TestFlight or the App Store.

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, RUNNER_TEMP, GITHUB_ENV,
GITHUB_RUN_ID. Never prints secret values.
"""
import base64
import json
import os
import plistlib
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import jwt

TEAM_ID = "FJ855448GS"
BUNDLE_IDS = [
    "com.jessemetz.redirect",
    "com.jessemetz.redirect.ShieldConfiguration",
    "com.jessemetz.redirect.ShieldAction",
]
APP_GROUP = "group.com.jessemetz.redirect"
REQUIRED_ENTITLEMENTS = ["com.apple.developer.family-controls", "com.apple.security.application-groups"]
MAIN_APP = "com.jessemetz.redirect"
# The main app also signs people in with Apple; this script turns it on if needed.
SIGN_IN_WITH_APPLE = "com.apple.developer.applesignin"
# ...and sets the Betting Blocker's DNS settings (Network Extensions, dns-settings).
NETWORK_EXTENSIONS = "com.apple.developer.networking.networkextension"

API = "https://api.appstoreconnect.apple.com/v1"
TMP = Path(os.environ.get("RUNNER_TEMP", "/tmp"))
STATE = TMP / "asc_signing_state.json"
KEYCHAIN = TMP / "redirect-ci.keychain-db"
KEYCHAIN_PASSWORD = "redirect-ci"  # throwaway keychain, deleted at cleanup
OPENSSL = "/usr/bin/openssl"  # macOS LibreSSL: makes .p12 files the keychain can import


def token() -> str:
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        Path(os.environ["ASC_KEY_PATH"]).read_text(),
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def ensure_sign_in_with_apple(bundle_resource_id: str) -> None:
    """Turns on Sign In with Apple for the App ID if it isn't already (needs an Admin key)."""
    caps = api("GET", f"/bundleIds/{bundle_resource_id}/bundleIdCapabilities")["data"]
    if any(c["attributes"].get("capabilityType") == "APPLE_ID_AUTH" for c in caps):
        print("Sign In with Apple: already on")
        return
    api("POST", "/bundleIdCapabilities", {
        "data": {
            "type": "bundleIdCapabilities",
            "attributes": {
                "capabilityType": "APPLE_ID_AUTH",
                "settings": [{"key": "APPLE_ID_AUTH_APP_CONSENT", "options": [{"key": "PRIMARY_APP_CONSENT"}]}],
            },
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_resource_id}}},
        }
    })
    print("Sign In with Apple: turned on for the App ID")


def ensure_network_extensions(bundle_resource_id: str) -> None:
    """Turns on Network Extensions for the App ID (for the Betting Blocker's DNS settings)."""
    caps = api("GET", f"/bundleIds/{bundle_resource_id}/bundleIdCapabilities")["data"]
    if any(c["attributes"].get("capabilityType") == "NETWORK_EXTENSIONS" for c in caps):
        print("Network Extensions: already on")
        return
    api("POST", "/bundleIdCapabilities", {
        "data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": "NETWORK_EXTENSIONS"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_resource_id}}},
        }
    })
    print("Network Extensions: turned on for the App ID")


def api(method: str, path: str, body: dict | None = None) -> dict:
    req = urllib.request.Request(
        API + path,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as res:
            raw = res.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        errors = json.loads(e.read() or b"{}").get("errors", [{}])
        detail = "; ".join(f"{x.get('title', '')}: {x.get('detail', '')}" for x in errors)
        raise SystemExit(f"::error::App Store Connect {method} {path.split('?')[0]} failed (HTTP {e.code}): {detail}")


def run(*args: str, **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs)


def env_out(name: str, value: str) -> None:
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write(f"{name}={value}\n")


def setup() -> None:
    state: dict = {"profiles": [], "certificate": None}
    run_id = os.environ.get("GITHUB_RUN_ID", str(int(time.time())))

    # 1. Key pair + certificate signing request, created on this machine.
    key_pem, csr_pem = TMP / "dist.key", TMP / "dist.csr"
    run(OPENSSL, "genrsa", "-out", str(key_pem), "2048")
    run(OPENSSL, "req", "-new", "-key", str(key_pem), "-out", str(csr_pem), "-subj", f"/CN=Redirect CI {run_id}/O={TEAM_ID}")

    # 2. Apple Distribution certificate.
    cert = api("POST", "/certificates", {
        "data": {"type": "certificates", "attributes": {"certificateType": "DISTRIBUTION", "csrContent": csr_pem.read_text()}}
    })["data"]
    state["certificate"] = cert["id"]
    STATE.write_text(json.dumps(state))
    print(f"Created distribution certificate {cert['id']} (expires {cert['attributes'].get('expirationDate')})")

    cert_der, cert_pem, p12 = TMP / "dist.cer", TMP / "dist.pem", TMP / "dist.p12"
    cert_der.write_bytes(base64.b64decode(cert["attributes"]["certificateContent"]))
    run(OPENSSL, "x509", "-inform", "DER", "-in", str(cert_der), "-out", str(cert_pem))
    run(OPENSSL, "pkcs12", "-export", "-inkey", str(key_pem), "-in", str(cert_pem), "-out", str(p12), "-passout", f"pass:{KEYCHAIN_PASSWORD}")

    # 3. A throwaway keychain holding the certificate, plus Apple's intermediate.
    run("security", "create-keychain", "-p", KEYCHAIN_PASSWORD, str(KEYCHAIN))
    run("security", "set-keychain-settings", "-lut", "21600", str(KEYCHAIN))
    run("security", "unlock-keychain", "-p", KEYCHAIN_PASSWORD, str(KEYCHAIN))
    run("security", "import", str(p12), "-k", str(KEYCHAIN), "-P", KEYCHAIN_PASSWORD, "-A",
        "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    wwdr = TMP / "AppleWWDRCAG3.cer"
    urllib.request.urlretrieve("https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer", wwdr)
    subprocess.run(["security", "import", str(wwdr), "-k", str(KEYCHAIN)], capture_output=True)
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", KEYCHAIN_PASSWORD, str(KEYCHAIN))
    existing = run("security", "list-keychains", "-d", "user").stdout.split()
    run("security", "list-keychains", "-d", "user", "-s", str(KEYCHAIN), *[k.strip('"') for k in existing])
    print(run("security", "find-identity", "-v", "-p", "codesigning", str(KEYCHAIN)).stdout.strip())

    # 4. One App Store profile per bundle ID, checked for the entitlements we need.
    profile_dirs = [
        Path.home() / "Library/MobileDevice/Provisioning Profiles",
        Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles",
    ]
    for d in profile_dirs:
        d.mkdir(parents=True, exist_ok=True)

    names: dict[str, str] = {}
    problems: list[str] = []
    for bundle in BUNDLE_IDS:
        found = [b for b in api("GET", f"/bundleIds?filter[identifier]={bundle}&limit=20")["data"]
                 if b["attributes"]["identifier"] == bundle]
        if not found:
            raise SystemExit(f"::error::No App ID '{bundle}' in the developer account. Register it under Certificates, Identifiers & Profiles.")
        if bundle == MAIN_APP:
            ensure_sign_in_with_apple(found[0]["id"])
            ensure_network_extensions(found[0]["id"])
        name = f"Redirect CI {run_id} {bundle}"
        profile = api("POST", "/profiles", {
            "data": {
                "type": "profiles",
                "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
                "relationships": {
                    "bundleId": {"data": {"type": "bundleIds", "id": found[0]["id"]}},
                    "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]},
                },
            }
        })["data"]
        state["profiles"].append(profile["id"])
        STATE.write_text(json.dumps(state))

        content = base64.b64decode(profile["attributes"]["profileContent"])
        for d in profile_dirs:
            (d / f"{profile['attributes']['uuid']}.mobileprovision").write_bytes(content)
        names[bundle] = name

        decoded = run("security", "cms", "-D", "-i", str(profile_dirs[0] / f"{profile['attributes']['uuid']}.mobileprovision")).stdout
        entitlements = plistlib.loads(decoded.encode())["Entitlements"]
        missing = [e for e in REQUIRED_ENTITLEMENTS if e not in entitlements]
        print(f"Profile for {bundle}: entitlements present: "
              f"{', '.join(e.split('.')[-1] for e in REQUIRED_ENTITLEMENTS if e in entitlements) or 'none'}")
        if bundle == MAIN_APP and SIGN_IN_WITH_APPLE not in entitlements:
            problems.append(f"{bundle} is missing Sign In with Apple (App ID → Capabilities → Sign In with Apple)")
        if bundle == MAIN_APP and "dns-settings" not in entitlements.get(NETWORK_EXTENSIONS, []):
            problems.append(f"{bundle} is missing Network Extensions with DNS Settings (App ID → Capabilities → Network Extensions)")
        if missing:
            problems.append(f"{bundle} is missing {', '.join(missing)}")
        elif APP_GROUP not in entitlements.get("com.apple.security.application-groups", []):
            problems.append(f"{bundle} has App Groups on but {APP_GROUP} isn't assigned (App ID → App Groups → Configure)")

    if problems:
        for p in problems:
            print(f"::error::{p}. Turn on App Groups (with group.com.jessemetz.redirect) and Family Controls on this App ID, then run again.")
        raise SystemExit(1)

    # 5. Hand the names to the archive and export steps.
    export = {
        "method": "app-store-connect",
        "destination": "upload",
        "signingStyle": "manual",
        "signingCertificate": "Apple Distribution",
        "teamID": TEAM_ID,
        "provisioningProfiles": names,
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
    }
    export_path = TMP / "ExportOptions.plist"
    export_path.write_bytes(plistlib.dumps(export))
    env_out("EXPORT_OPTIONS", str(export_path))
    env_out("PROFILE_PREFIX", f"Redirect CI {run_id}")

    # Per-target profile, picked up by Config/Signing.xcconfig (see there for why).
    xcconfig = Path("build/ci-signing.xcconfig")
    xcconfig.parent.mkdir(parents=True, exist_ok=True)
    xcconfig.write_text(f"PROVISIONING_PROFILE_SPECIFIER = Redirect CI {run_id} $(PRODUCT_BUNDLE_IDENTIFIER)\n")
    env_out("CI_KEYCHAIN", str(KEYCHAIN))
    print("Signing is ready.")


def cleanup() -> None:
    if not STATE.exists():
        print("Nothing to clean up.")
        return
    state = json.loads(STATE.read_text())
    for profile_id in state.get("profiles", []):
        try:
            api("DELETE", f"/profiles/{profile_id}")
        except SystemExit as e:
            print(e)
    if state.get("certificate"):
        try:
            api("DELETE", f"/certificates/{state['certificate']}")
            print(f"Revoked certificate {state['certificate']}")
        except SystemExit as e:
            print(e)
    subprocess.run(["security", "delete-keychain", str(KEYCHAIN)], capture_output=True)
    STATE.unlink()


if __name__ == "__main__":
    {"setup": setup, "cleanup": cleanup}[sys.argv[1]]()
