#!/usr/bin/env python3
"""api-contract: validate an OpenAPI 3.1 contract and bind human approval to its SHA.

A service change that touches controllers/DTOs or the contract needs a valid
contract and a current human approval. Approval binds the file's SHA-256; any
contract edit invalidates it.

Usage:
  scripts/api-contract.sh validate [--file docs/api/openapi.json] [--json]
  scripts/api-contract.sh approve --owner <name> [--file ...] [--json]
  scripts/api-contract.sh verify [--task <id>|--base <ref>] [--json]
  scripts/api-contract.sh status [--json]
"""
from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

API = "sdlc/v1"
CANDIDATES = ("docs/api/openapi.json", "docs/api/openapi.yaml", "docs/api/openapi.yml")
DEFAULT_API_PATHS = ("**/apis/**", "**/*Controller.java", "docs/api/openapi.*")
METHODS = ("get", "put", "post", "delete", "options", "head", "patch", "trace")
STATUS = re.compile(r"^([1-5][0-9]{2}|[1-5]XX|default)$")


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def repo_root() -> Path:
    p = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if p.returncode != 0:
        raise SystemExit("api-contract: not inside a git repository")
    return Path(p.stdout.strip())


def find_contract(repo: Path) -> Path | None:
    for rel in CANDIDATES:
        f = repo / rel
        if f.is_file():
            return f
    return None


def load_doc(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    if path.suffix == ".json":
        return json.loads(text)
    try:
        import yaml  # type: ignore
        data = yaml.safe_load(text)
    except ImportError:
        ruby = subprocess.run(
            ["ruby", "-ryaml", "-rjson", "-e",
             "puts JSON.generate(YAML.safe_load(File.read(ARGV[0]), aliases: true))", str(path)],
            capture_output=True, text=True)
        if ruby.returncode != 0:
            raise SystemExit("api-contract: PyYAML or Ruby is required to read YAML")
        data = json.loads(ruby.stdout)
    if not isinstance(data, dict):
        raise SystemExit("api-contract: contract root must be an object")
    return data


def scan_external_refs(value, errors: list[str], path: str = "$") -> None:
    if isinstance(value, dict):
        ref = value.get("$ref")
        if isinstance(ref, str) and not ref.startswith("#/"):
            errors.append(f"{path}.$ref must be internal (#/...), got {ref!r}")
        for k, v in value.items():
            scan_external_refs(v, errors, f"{path}.{k}")
    elif isinstance(value, list):
        for i, v in enumerate(value):
            scan_external_refs(v, errors, f"{path}[{i}]")


def validate_openapi(doc: dict) -> list[str]:
    errors: list[str] = []
    version = doc.get("openapi")
    if not isinstance(version, str) or not version.startswith("3.1."):
        errors.append("openapi must be a 3.1.x version string")
    info = doc.get("info")
    if not isinstance(info, dict):
        errors.append("info is required")
    else:
        for key in ("title", "version"):
            if not isinstance(info.get(key), str) or not info.get(key):
                errors.append(f"info.{key} is required")
    paths = doc.get("paths")
    if not isinstance(paths, dict) or not paths:
        errors.append("paths must be a non-empty object")
        return errors
    seen: set[str] = set()
    for path, item in paths.items():
        if not isinstance(path, str) or not path.startswith("/"):
            errors.append(f"path {path!r} must start with /")
            continue
        if not isinstance(item, dict):
            errors.append(f"paths.{path} must be an object")
            continue
        for method, op in item.items():
            if method not in METHODS:
                continue
            if not isinstance(op, dict):
                errors.append(f"{method.upper()} {path} must be an object")
                continue
            opid = op.get("operationId")
            if not isinstance(opid, str) or not opid:
                errors.append(f"{method.upper()} {path} needs operationId")
            elif opid in seen:
                errors.append(f"duplicate operationId {opid!r}")
            else:
                seen.add(opid)
            responses = op.get("responses")
            if not isinstance(responses, dict) or not responses:
                errors.append(f"{method.upper()} {path} needs responses")
            else:
                for code in responses:
                    if not STATUS.match(str(code)):
                        errors.append(f"{method.upper()} {path} has invalid response code {code!r}")
    scan_external_refs(doc, errors)
    return errors


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def approval_file(repo: Path) -> Path:
    return repo / "sdlc" / "api-contract" / "approval.json"


def api_patterns(repo: Path) -> list[str]:
    policy = repo / "sdlc" / "api-contract-policy.json"
    if policy.is_file():
        try:
            return list(json.loads(policy.read_text(encoding="utf-8")).get("apiChangePaths") or DEFAULT_API_PATHS)
        except (OSError, json.JSONDecodeError):
            pass
    return list(DEFAULT_API_PATHS)


def changed_files(repo: Path, args) -> list[str]:
    if args.task:
        rf = repo / ".sdlc" / "run" / args.task / "report.json"
        if rf.is_file():
            return list(json.loads(rf.read_text(encoding="utf-8")).get("changedFiles") or [])
    base = args.base or os.environ.get("CI_BASE_REF", "origin/main")
    if subprocess.run(["git", "rev-parse", "--verify", base], cwd=repo,
                      capture_output=True).returncode != 0:
        base = "HEAD~1" if subprocess.run(["git", "rev-parse", "--verify", "HEAD~1"], cwd=repo,
                                          capture_output=True).returncode == 0 else ""
    files: set[str] = set()
    if base:
        p = subprocess.run(["git", "diff", "--name-only", base], cwd=repo, capture_output=True, text=True)
        files.update(line for line in p.stdout.splitlines() if line)
    p = subprocess.run(["git", "ls-files", "--others", "--exclude-standard"], cwd=repo,
                       capture_output=True, text=True)
    files.update(line for line in p.stdout.splitlines() if line)
    return sorted(files)


def api_changes(repo: Path, args) -> list[str]:
    patterns = api_patterns(repo)
    return [f for f in changed_files(repo, args) if any(fnmatch.fnmatch(f, p) for p in patterns)]


def cmd_validate(repo: Path, args) -> int:
    path = Path(args.file) if args.file else find_contract(repo)
    if path is None or not path.is_file():
        emit({"ok": False, "errors": ["contract not found"]}, args.json, "api-contract: contract not found")
        return 1
    try:
        doc = load_doc(path)
    except (OSError, json.JSONDecodeError) as exc:
        emit({"ok": False, "errors": [str(exc)]}, args.json, f"api-contract: {exc}")
        return 1
    errors = validate_openapi(doc)
    ok = not errors
    emit({"ok": ok, "file": str(path), "sha256": sha256_file(path),
          "operations": len([m for p in doc.get("paths", {}).values() if isinstance(p, dict)
                             for m in p if m in METHODS]), "errors": errors},
         args.json, f"api-contract: {path} {'valid' if ok else 'INVALID'}")
    return 0 if ok else 1


def cmd_approve(repo: Path, args) -> int:
    path = Path(args.file) if args.file else find_contract(repo)
    if path is None or not path.is_file():
        raise SystemExit("api-contract: contract not found")
    doc = load_doc(path)
    errors = validate_openapi(doc)
    if errors:
        raise SystemExit("api-contract: refusing to approve an invalid contract: " + "; ".join(errors))
    rel = str(path.relative_to(repo)) if path.is_absolute() else str(path)
    rec = {"apiVersion": API, "kind": "ApiContractApproval", "file": rel,
           "sha256": sha256_file(path), "owner": args.owner, "approvedAt": now()}
    out = approval_file(repo)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(rec, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    emit({"ok": True, "approval": rec}, args.json,
         f"api-contract: approved {rel} @ {rec['sha256'][:12]}")
    return 0


def cmd_verify(repo: Path, args) -> int:
    changed = api_changes(repo, args)
    if not changed:
        emit({"ok": True, "required": False, "reasons": []}, args.json,
             "api-contract: no API change")
        return 0
    path = Path(args.file) if args.file else find_contract(repo)
    reasons: list[str] = []
    if path is None or not path.is_file():
        reasons.append("API change but docs/api/openapi.json|yaml is missing")
    else:
        try:
            doc = load_doc(path)
            reasons.extend(validate_openapi(doc))
        except (OSError, json.JSONDecodeError) as exc:
            reasons.append(str(exc))
        rec_file = approval_file(repo)
        if not rec_file.is_file():
            reasons.append("contract has no human approval (scripts/api-contract.sh approve --owner ...)")
        else:
            try:
                rec = json.loads(rec_file.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                rec = {}
            rel = str(path.relative_to(repo)) if path.is_absolute() else str(path)
            if rec.get("file") != rel:
                reasons.append(f"approval is for {rec.get('file')!r}, not {rel!r}")
            if rec.get("sha256") != sha256_file(path):
                reasons.append("contract changed after approval; re-approve")
    ok = not reasons
    emit({"ok": ok, "required": True, "changed": changed, "reasons": reasons}, args.json,
         "api-contract: ok" if ok else "api-contract: " + "; ".join(reasons))
    return 0 if ok else 1


def cmd_status(repo: Path, args) -> int:
    path = find_contract(repo)
    rec_file = approval_file(repo)
    rec = json.loads(rec_file.read_text(encoding="utf-8")) if rec_file.is_file() else None
    data = {"ok": True, "contract": str(path) if path else None,
            "sha256": sha256_file(path) if path else None, "approval": rec,
            "current": bool(path and rec and rec.get("sha256") == sha256_file(path))}
    emit(data, args.json, f"api-contract: contract={path} current={data['current']}")
    return 0


def emit(data: dict, as_json: bool, message: str) -> None:
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print(message)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    def common(p):
        p.add_argument("--file")
        p.add_argument("--json", action="store_true")

    p = sub.add_parser("validate"); common(p)
    p = sub.add_parser("approve"); common(p)
    p.add_argument("--owner", required=True)
    p = sub.add_parser("verify"); common(p)
    p.add_argument("--task")
    p.add_argument("--base")
    p = sub.add_parser("status"); common(p)

    args = parser.parse_args()
    repo = repo_root()
    os.chdir(repo)
    return {"validate": cmd_validate, "approve": cmd_approve,
            "verify": cmd_verify, "status": cmd_status}[args.cmd](repo, args)


if __name__ == "__main__":
    sys.exit(main())
