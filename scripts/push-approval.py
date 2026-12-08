#!/usr/bin/env python3
"""Human approval token for gated pushes.

Agents may push non-release branches directly. A token is required for
force/delete/--no-verify pushes, and for repos that set
SDL_PUSH_REQUIRE_APPROVAL=1. The token is HMAC-signed, short-lived and one
repository only. The human runs `approve` in their own terminal; agents are
blocked from running it by the permission gate.

Usage:
  scripts/push-approval.sh approve --owner <name> [--ttl 900] [--json]
  scripts/push-approval.sh verify [--token <token>] [--json] [--quiet]
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import json
import os
import secrets
import subprocess
import sys
import time
from pathlib import Path

VERSION = 1
DEFAULT_TTL = 900


def home() -> Path:
    return Path(os.path.expanduser("~"))


def secret_file() -> Path:
    return home() / ".sdlc" / "push-secret"


def token_file() -> Path:
    return home() / ".sdlc" / "push-approval.json"


def audit_file() -> Path:
    return home() / ".sdlc" / "push-approvals.jsonl"


def repo_root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("push-approval: not inside a git repository")
    return Path(p.stdout.strip()).resolve()


def git(*args: str) -> str:
    return subprocess.run(["git", *args], capture_output=True, text=True).stdout.strip()


def load_secret(create: bool = False) -> bytes:
    f = secret_file()
    if f.is_file():
        return f.read_bytes()
    if not create:
        raise SystemExit("push-approval: no local secret; run approve on this machine first")
    f.parent.mkdir(parents=True, exist_ok=True)
    secret = secrets.token_bytes(32)
    f.write_bytes(secret)
    os.chmod(f, 0o600)
    return secret


def b64e(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def b64d(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def sign(payload: dict, create: bool = False) -> str:
    raw = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode()
    mac = hmac.new(load_secret(create=create), raw, hashlib.sha256).hexdigest()
    return f"{b64e(raw)}.{mac}"


def verify_token(token: str) -> tuple[bool, dict | str]:
    try:
        body, mac = token.split(".", 1)
        raw = b64d(body)
        expected = hmac.new(load_secret(), raw, hashlib.sha256).hexdigest()
        if not hmac.compare_digest(mac, expected):
            return False, "bad signature"
        payload = json.loads(raw)
    except Exception as exc:  # noqa: BLE001 - any malformed token is a rejection
        return False, f"malformed token: {exc}"
    if payload.get("v") != VERSION:
        return False, "unsupported token version"
    if payload.get("repo") != str(repo_root()):
        return False, "token is for a different repository"
    branch = git("rev-parse", "--abbrev-ref", "HEAD")
    head = git("rev-parse", "HEAD")
    if payload.get("branch") != branch:
        return False, f"token is for branch {payload.get('branch')}, current is {branch}"
    if payload.get("head") != head:
        return False, "token is for a different HEAD; approve again after committing"
    if int(payload.get("exp", 0)) < int(time.time()):
        return False, "token expired"
    return True, payload


def emit(data: dict, as_json: bool, message: str) -> None:
    print(json.dumps(data, ensure_ascii=False, sort_keys=True) if as_json else message)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("approve")
    p.add_argument("--owner", required=True)
    p.add_argument("--ttl", type=int, default=DEFAULT_TTL)
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("verify")
    p.add_argument("--token")
    p.add_argument("--json", action="store_true")
    p.add_argument("--quiet", action="store_true")
    args = parser.parse_args()

    if args.cmd == "approve":
        repo = repo_root()
        now = int(time.time())
        payload = {
            "v": VERSION, "repo": str(repo),
            "branch": git("rev-parse", "--abbrev-ref", "HEAD"),
            "head": git("rev-parse", "HEAD"),
            "owner": args.owner, "iat": now, "exp": now + args.ttl,
            "nonce": secrets.token_hex(8),
        }
        token = sign(payload, create=True)
        f = token_file()
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps({"token": token, "payload": payload}, indent=2) + "\n", encoding="utf-8")
        os.chmod(f, 0o600)
        with open(audit_file(), "a", encoding="utf-8") as fh:
            fh.write(json.dumps({"action": "approve", **payload}, sort_keys=True) + "\n")
        emit({"ok": True, "token": token, "payload": payload}, args.json,
             f"push-approval: approved {payload['branch']}@{payload['head'][:12]} by {args.owner} (expires in {args.ttl}s)")
        return 0

    token = args.token or os.environ.get("SDL_PUSH_APPROVAL", "")
    if not token and token_file().is_file():
        try:
            token = json.loads(token_file().read_text(encoding="utf-8")).get("token", "")
        except json.JSONDecodeError:
            token = ""
    if not token:
        if not args.quiet:
            print("push-approval: no approval token (run scripts/push-approval.sh approve --owner <you> in a human terminal)", file=sys.stderr)
        if args.json:
            print(json.dumps({"ok": False, "reason": "missing token"}))
        return 1
    ok, payload = verify_token(token)
    if not args.quiet and not args.json:
        if ok:
            print(f"push-approval: ok ({payload['owner']}, {payload['head'][:12]})")
        else:
            print(f"push-approval: {payload}", file=sys.stderr)
    if args.json:
        print(json.dumps({"ok": ok, "payload": payload if ok else None,
                          "reason": "" if ok else str(payload)}, sort_keys=True))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
