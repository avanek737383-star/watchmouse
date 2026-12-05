#!/usr/bin/env python3
"""Hardware smoke test. Sends zero movement only; no clicks or scrolling."""
import argparse
import json
import urllib.request
import urllib.error
import uuid

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", nargs="?", default="192.168.4.1")
    args = parser.parse_args()
    base = args.host if "://" in args.host else "http://" + args.host
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    def request(path, body=None, headers=None):
        req = urllib.request.Request(base.rstrip("/") + path, data=body, headers=headers or {})
        try:
            with opener.open(req, timeout=4) as response:
                return response.status, response.read().decode()
        except urllib.error.HTTPError as error:
            return error.code, error.read().decode()
    code, body = request("/status")
    assert code == 200, (code, body)
    status = json.loads(body)
    assert status["protocol_version"] >= 2 and status["input_transport"] == "http", status
    print("Firmware v2:", json.dumps(status))
    headers = {"Content-Type": "text/plain", "X-WatchMouse-Session": str(uuid.uuid4()),
               "X-WatchMouse-Sequence": "1"}
    for invalid in (b"128,0,0,0\n", b"0,0,0,9\n", b"0,0,0,0\nbad"):
        code, body = request("/input", invalid, headers)
        assert code == 400, (code, body)
    code, body = request("/input", b"0,0,0,0\n", headers)
    if code == 409:
        print("HTTP input validation passed; BLE pairing still required:", body)
    else:
        assert code == 200 and json.loads(body)["accepted"] == 1, (code, body)
        code, body = request("/input", b"0,0,0,0\n", headers)
        assert code == 200 and json.loads(body)["duplicate"], (code, body)
        print("Zero-motion input and duplicate suppression passed")
    print("Malformed input rejection passed")

if __name__ == "__main__":
    main()
