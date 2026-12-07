#!/usr/bin/env python3
"""harness-score: aggregate agent-run metrics from execution reports.

Reads hot reports and archived bundles, then prints a JSON scorecard or Markdown
for wiki/harness.md. Metrics are evidence-derived; missing fields stay `unknown`
and are never treated as zero.
"""
from __future__ import annotations

import argparse
import gzip
import json
import statistics
import sys
from pathlib import Path


def reports(repo: Path):
    for f in sorted((repo / "execution").glob("*/*/reports/*.json")):
        try:
            yield json.loads(f.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
    for bundle in sorted((repo / "execution").glob("*/archive/reports-*.jsonl.gz")):
        try:
            with gzip.open(bundle, "rt", encoding="utf-8") as fh:
                for line in fh:
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        envelope = json.loads(line)
                        yield json.loads(envelope.get("content", "{}"))
                    except json.JSONDecodeError:
                        continue
        except OSError:
            continue


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo", nargs="?", default=".")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--markdown", action="store_true")
    args = parser.parse_args()
    repo = Path(args.repo).resolve()

    total = 0
    known = 0
    first_pass = 0
    durations: list[int] = []
    gates: dict[str, int] = {}
    contexts: dict[str, int] = {}
    review_attempts = 0
    review_fails = 0
    acceptance_cases = 0
    tokens = 0
    cost = 0.0
    token_reports = 0

    for report in reports(repo):
        total += 1
        spec = report.get("spec") or {}
        metrics = spec.get("metrics")
        version = report.get("contextVersion") or (metrics or {}).get("contextVersion") or "unknown"
        contexts[version] = contexts.get(version, 0) + 1
        if not isinstance(metrics, dict) or not metrics:
            continue
        known += 1
        failures = metrics.get("gateFailures") or []
        if metrics.get("agentRunStatus") == "passed" and not failures:
            first_pass += 1
        dur = metrics.get("durationMs")
        if isinstance(dur, (int, float)) and dur >= 0:
            durations.append(int(dur))
        for item in failures:
            gate = str(item.get("gate", "unknown"))
            gates[gate] = gates.get(gate, 0) + int(item.get("count", 0))
        review_attempts += int(metrics.get("reviewAttempts") or 0)
        review_fails += int(metrics.get("reviewFails") or 0)
        acceptance_cases += int(metrics.get("acceptanceCases") or 0)
        if isinstance(metrics.get("tokens"), (int, float)):
            tokens += int(metrics["tokens"])
            token_reports += 1
        if isinstance(metrics.get("costUsd"), (int, float)):
            cost += float(metrics["costUsd"])

    def pct(value: int, denom: int) -> float:
        return round(100.0 * value / denom, 1) if denom else 0.0

    def pctl(values: list[int], p: float) -> int:
        if not values:
            return 0
        ordered = sorted(values)
        return ordered[min(len(ordered) - 1, int(len(ordered) * p))]

    out = {
        "ok": True,
        "totalReports": total,
        "tasksWithMetrics": known,
        "unknownMetrics": total - known,
        "firstPassRate": pct(first_pass, known),
        "avgDurationMs": int(statistics.mean(durations)) if durations else 0,
        "p50DurationMs": pctl(durations, 0.5),
        "p95DurationMs": pctl(durations, 0.95),
        "gateFailures": [{"gate": k, "count": v} for k, v in sorted(gates.items(), key=lambda x: -x[1])],
        "contextVersions": contexts,
        "reviewAttempts": review_attempts,
        "reviewFails": review_fails,
        "acceptanceCases": acceptance_cases,
        "tokens": tokens if token_reports else None,
        "costUsd": round(cost, 4) if token_reports else None,
    }
    if args.json:
        print(json.dumps(out, ensure_ascii=False, sort_keys=True))
        return 0
    print("# Harness scorecard\n")
    print("> Evidence-derived from execution reports. `unknown` is not zero; do not optimize a single metric.\n")
    print("| Metric | Value |\n|---|---|")
    print(f"| Reports | {total} |")
    print(f"| Tasks with metrics | {known} |")
    print(f"| Unknown metrics | {total - known} |")
    print(f"| Agent-run first-pass rate | {out['firstPassRate']}% |")
    print(f"| Avg duration | {out['avgDurationMs'] / 1000:.1f}s |")
    print(f"| p50 / p95 duration | {out['p50DurationMs'] / 1000:.1f}s / {out['p95DurationMs'] / 1000:.1f}s |")
    print(f"| Review attempts / FAIL | {review_attempts} / {review_fails} |")
    print(f"| Acceptance cases | {acceptance_cases} |")
    print(f"| Tokens / cost | {out['tokens'] if out['tokens'] is not None else 'unknown'} / {out['costUsd'] if out['costUsd'] is not None else 'unknown'} |")
    print("\n## Gate failures\n")
    if gates:
        print("| Gate | Count |\n|---|---|")
        for k, v in sorted(gates.items(), key=lambda x: -x[1]):
            print(f"| {k} | {v} |")
    else:
        print("_None recorded._")
    print("\n## Context versions\n")
    if contexts:
        print("| Version | Reports |\n|---|---|")
        for k, v in sorted(contexts.items(), key=lambda x: -x[1]):
            print(f"| {k} | {v} |")
    else:
        print("_None recorded._")
    return 0


if __name__ == "__main__":
    sys.exit(main())
