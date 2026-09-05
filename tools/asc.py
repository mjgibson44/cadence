#!/usr/bin/env python3
"""Talk to the App Store Connect API with nothing but the standard library.

A runner that has to `pip install` before it can sign is a runner with one more
way to fail, so the ES256 token is signed by shelling out to openssl rather
than by pulling in PyJWT and cryptography.

Credentials come from the environment, the same two the upload uses:

    ASC_KEY_ID      defaults to the key checked in below
    ASC_ISSUER_ID   required; App Store Connect -> Users and Access ->
                    Integrations -> App Store Connect API

with the private key at ~/.appstoreconnect/private_keys/AuthKey_<ID>.p8.
"""

import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

API = "https://api.appstoreconnect.apple.com"
DEFAULT_KEY_ID = "Y522RRXDS5"
TEAM_ID = "YP8F3MJ2Y3"


def credentials():
    key_id = os.environ.get("ASC_KEY_ID") or DEFAULT_KEY_ID
    issuer = os.environ.get("ASC_ISSUER_ID")
    if not issuer:
        sys.exit("ASC_ISSUER_ID is not set — see the notes in testflight.sh.")
    key_file = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
    if not os.path.exists(key_file):
        sys.exit(f"No {key_file}. The .p8 downloads exactly once; if it is lost, "
                 "revoke the key and issue another.")
    return key_id, issuer, key_file


def _segment(payload):
    return base64.urlsafe_b64encode(json.dumps(payload, separators=(",", ":")).encode()).rstrip(b"=")


def _raw_signature(der):
    """openssl emits ECDSA signatures as DER; JWS wants raw r||s, 32 bytes each."""
    if der[0] != 0x30:
        sys.exit("openssl produced a signature this script cannot read.")
    index = 2 + (der[1] & 0x7F if der[1] & 0x80 else 0)
    parts = []
    for _ in range(2):
        length = der[index + 1]
        value = der[index + 2:index + 2 + length]
        index += 2 + length
        parts.append(value.lstrip(b"\x00").rjust(32, b"\x00"))
    return parts[0] + parts[1]


def token():
    key_id, issuer, key_file = credentials()
    now = int(time.time())
    signing = (_segment({"alg": "ES256", "kid": key_id, "typ": "JWT"}) + b"."
               + _segment({"iss": issuer, "iat": now, "exp": now + 1200,
                           "aud": "appstoreconnect-v1"}))
    signed = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_file],
                            input=signing, capture_output=True)
    if signed.returncode:
        sys.exit(f"openssl could not sign the token: {signed.stderr.decode().strip()}")
    return (signing + b"." + base64.urlsafe_b64encode(_raw_signature(signed.stdout)).rstrip(b"=")).decode()


def call(method, path, body=None, quiet=False):
    """One request. Returns the decoded body, or None when Apple reports errors."""
    request = urllib.request.Request(
        API + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": f"Bearer {token()}",
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request) as response:
            raw = response.read()
        return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            for problem in json.loads(raw).get("errors", []):
                if not quiet:
                    print(f"  ! {problem.get('title')}: {problem.get('detail')}", file=sys.stderr)
        except ValueError:
            if not quiet:
                print(f"  ! HTTP {error.code}: {raw[:200]!r}", file=sys.stderr)
        return None


def pages(path):
    """Every item across a paginated collection."""
    while path:
        found = call("GET", path)
        if not found:
            return
        yield from found.get("data", [])
        following = found.get("links", {}).get("next")
        path = following[len(API):] if following else None
