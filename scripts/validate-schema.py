#!/usr/bin/env python3
"""Validate a JSON instance against the JSON Schema subset used by this framework.

Why a local subset instead of a dependency? The control-plane repo must validate
its own artifacts on a fresh clone with no network and no extra packages. The
schemas use a small, stable vocabulary (type/required/properties/items/enum/
const/pattern/format); this checks exactly that and fails closed on unknown
*structural* violations. Full JSON Schema remains the authority when a richer
validator is available.

Usage: python3 scripts/validate-schema.py <schema.json> <instance.json> [--json]
Exit 0 = valid, 1 = invalid.
"""
from __future__ import annotations

import json
import re
import sys
from datetime import datetime
from typing import Any


def type_ok(value: Any, expected: str) -> bool:
    if expected == "object":
        return isinstance(value, dict)
    if expected == "array":
        return isinstance(value, list)
    if expected == "string":
        return isinstance(value, str)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "null":
        return value is None
    return True


def date_time_ok(value: str) -> bool:
    try:
        datetime.fromisoformat(value.replace("Z", "+00:00"))
        return True
    except ValueError:
        return False


def validate(instance: Any, schema: dict, path: str = "$") -> list[str]:
    errors: list[str] = []
    if not isinstance(schema, dict):
        return errors

    expected = schema.get("type")
    if isinstance(expected, str):
        if not type_ok(instance, expected):
            return [f"{path}: expected {expected}, got {type(instance).__name__}"]
    elif isinstance(expected, list):
        if not any(type_ok(instance, t) for t in expected if isinstance(t, str)):
            return [f"{path}: expected one of {expected}, got {type(instance).__name__}"]

    if "const" in schema and instance != schema["const"]:
        errors.append(f"{path}: expected const {schema['const']!r}, got {instance!r}")

    if "enum" in schema and instance not in schema["enum"]:
        errors.append(f"{path}: {instance!r} is not one of {schema['enum']}")

    if isinstance(instance, str):
        pattern = schema.get("pattern")
        if isinstance(pattern, str) and re.search(pattern, instance) is None:
            errors.append(f"{path}: {instance!r} does not match {pattern!r}")
        if schema.get("format") == "date-time" and not date_time_ok(instance):
            errors.append(f"{path}: {instance!r} is not RFC 3339 date-time")

    if isinstance(instance, dict):
        for key in schema.get("required", []) or []:
            if key not in instance:
                errors.append(f"{path}: missing required field {key!r}")
        props = schema.get("properties") or {}
        for key, value in instance.items():
            if key in props:
                errors.extend(validate(value, props[key], f"{path}.{key}"))
            elif schema.get("additionalProperties") is False:
                errors.append(f"{path}: unexpected field {key!r}")

    if isinstance(instance, list):
        item_schema = schema.get("items")
        if isinstance(item_schema, dict):
            for i, value in enumerate(instance):
                errors.extend(validate(value, item_schema, f"{path}[{i}]"))
    return errors


def main() -> int:
    args = [a for a in sys.argv[1:] if a != "--json"]
    as_json = "--json" in sys.argv[1:]
    if len(args) != 2:
        print("usage: validate-schema.py <schema.json> <instance.json> [--json]", file=sys.stderr)
        return 2
    try:
        schema = json.load(open(args[0], encoding="utf-8"))
        instance = json.load(open(args[1], encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"validate-schema: cannot read input: {exc}", file=sys.stderr)
        return 1
    errors = validate(instance, schema)
    if as_json:
        print(json.dumps({"ok": not errors, "schema": args[0], "instance": args[1], "errors": errors}))
    elif errors:
        for err in errors:
            print(f"validate-schema: {err}", file=sys.stderr)
    return 0 if not errors else 1


if __name__ == "__main__":
    sys.exit(main())
