#!/usr/bin/env python3
"""Run real Godot headless checks. No asset generation, importer, installs or final-scene claims."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT4"), required=not bool(os.environ.get("GODOT4")))
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    runtime = Path(__file__).resolve().parents[1]
    evidence = runtime / "reports"
    evidence.mkdir(exist_ok=True)
    report_path = args.report or evidence / "runtime-foundation-checks.json"
    entries = []

    def run(name, arguments, expected=0):
        start = time.monotonic()
        command = [args.godot, *arguments]
        try:
            process = subprocess.run(command, cwd=runtime, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=25)
            output = process.stdout
            passed = process.returncode == expected and not any(marker in output for marker in ("SCRIPT ERROR:", "ERROR:", "FAIL:", "WARNING:"))
            entry = {"name": name, "command": command, "exit_code": process.returncode, "expected_exit_code": expected,
                     "passed": passed, "output": output}
        except (OSError, subprocess.TimeoutExpired) as error:
            entry = {"name": name, "command": command, "passed": False, "error": str(error)}
        entry["elapsed_seconds"] = round(time.monotonic() - start, 3)
        entries.append(entry)
        print(f"{'PASS' if entry['passed'] else 'FAIL'} {name}")
        return entry

    version = run("installed_engine", ["--version"])
    version["passed"] = version["passed"] and "4.7.2.stable" in version.get("output", "")
    prefix = ["--headless", "--path", str(runtime)]
    for script in sorted(runtime.glob("*.gd")):
        run("parse_" + script.name, [*prefix, "--check-only", "--script", str(script)])
    for test in ("test_state.gd", "test_renderer.gd", "test_picking.gd", "test_cel_contract.gd", "test_textured_cel.gd", "test_static_batch.gd"):
        entry = run(test, [*prefix, "--script", "tests/" + test])
        if test == "test_picking.gd" and entry["passed"]:
            try:
                output = entry["output"]
                structured = json.loads(output[output.index("{"):])
                entry["receipt"] = structured
                entry["passed"] = structured["passed"] and structured["scope"] == "synthetic_control_rig_not_final_glb"
            except (ValueError, KeyError) as error:
                entry["passed"] = False
                entry["receipt_error"] = str(error)
    negative_report = evidence / "runtime-headless-capture-refusal.json"
    entry = run("headless_capture_refusal", [*prefix, "--script", "tests/test_headless_capture.gd", "--", "--report", str(negative_report)], expected=1)
    try:
        negative = json.loads(negative_report.read_text())
        entry["receipt"] = negative
        entry["passed"] = entry["passed"] and negative["passed"] is False and "actual display" in negative["capture_error"] and "captures" not in negative
    except (OSError, ValueError, KeyError) as error:
        entry["passed"] = False
        entry["receipt_error"] = str(error)
    sources = [runtime / "project.godot", runtime / "main.tscn", *runtime.glob("*.gd"), *runtime.glob("*.gdshader"), *runtime.glob("tests/*")]
    passed = all(item["passed"] for item in entries)
    report = {
        "passed": passed,
        "scope": "cel_runtime_structure_and_synthetic_contracts_not_final_glb_visual_acceptance",
        "recorded_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "host": platform.platform(),
        "checks_passed": sum(item["passed"] for item in entries),
        "checks_run": len(entries),
        "entries": entries,
        "source_sha256": {str(path.relative_to(runtime)): hashlib.sha256(path.read_bytes()).hexdigest() for path in sorted(sources) if path.is_file()},
        "remaining": ["parent-owned real GLB export and Godot import", "ViewMain composition and actual imported mesh picking", "day/night/rain visible viewport captures and shader appearance", "measured display-host performance; HYTE/SignalRGB/wallpaper-host integration"]
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2) + "\n")
    print(f"{'PASS' if passed else 'FAIL'} {report['checks_passed']}/{report['checks_run']}. Report {report_path}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
