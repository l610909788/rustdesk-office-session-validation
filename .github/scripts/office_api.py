import base64
import hashlib
import json
import os
import sys
import time
import uuid

import requests
from nacl.signing import SigningKey


def request(method, target, payload=None):
    method = method.upper()
    body = b"" if payload is None else json.dumps(
        payload, separators=(",", ":"), ensure_ascii=False
    ).encode("utf-8")
    timestamp = str(int(time.time()))
    nonce = str(uuid.uuid4())
    body_hash = hashlib.sha256(body).hexdigest()
    canonical = "\n".join([method, target, timestamp, nonce, body_hash]).encode()
    secret = base64.b64decode(os.environ["RUSTDESK_OFFICE_MASTER_SECRET"])
    signature = SigningKey(secret[:32]).sign(canonical).signature
    headers = {
        "x-master-key-id": os.environ["RUSTDESK_OFFICE_MASTER_KEY_ID"],
        "x-master-timestamp": timestamp,
        "x-master-nonce": nonce,
        "x-master-signature": base64.b64encode(signature).decode(),
        "content-type": "application/json",
    }
    response = requests.request(
        method,
        os.environ["RUSTDESK_OFFICE_API_BASE"].rstrip("/") + target,
        data=body,
        headers=headers,
        verify=os.environ.get("RUSTDESK_OFFICE_CA_CERT", "deploy/management-ca.crt"),
        timeout=25,
    )
    try:
        value = response.json()
    except ValueError:
        value = {"detail": response.text}
    if not 200 <= response.status_code < 300:
        raise RuntimeError(f"Management API returned HTTP {response.status_code}: {value}")
    return value


def main():
    method = sys.argv[1]
    target = sys.argv[2]
    payload = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    print(json.dumps(request(method, target, payload), ensure_ascii=False))


if __name__ == "__main__":
    main()
