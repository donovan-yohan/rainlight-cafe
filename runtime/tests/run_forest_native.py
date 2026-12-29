#!/usr/bin/env python3
"""Finite native Compatibility qualification. Outputs are fixture/old-scene diagnostics, never final forest acceptance."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time


def source_hashes(project):
    paths = [project / 'project.godot', project / 'main.tscn', *project.glob('*.gd'), *project.glob('*.gdshader'), *project.glob('tests/*.gd'), *project.glob('tests/*.py')]
    return {str(p.relative_to(project)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', required=True)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    sources = source_hashes(project)
    entries = []

    def run(name, command, expected=0):
        start = time.monotonic()
        proc = subprocess.run(command, cwd=project, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=180)
        (output / (name + '.log')).write_text(proc.stdout)
        passed = proc.returncode == expected and not any(s in proc.stdout for s in ['SCRIPT ERROR:', 'ERROR:', 'FAIL:', 'WARNING:'])
        entries.append(dict(name=name, command=command, expected_exit=expected, exit=proc.returncode, passed=passed, seconds=time.monotonic()-start))
        print(('PASS ' if passed else 'FAIL ') + name, flush=True)
        return passed

    prefix = [args.godot, '--path', str(project)]
    run('retained-structural', [sys.executable, str(project / 'tests/run_checks.py'), '--godot', args.godot, '--report', str(output / 'structural.json')])
    for name, script in [('forest-field', 'test_forest_native.gd'), ('atmosphere', 'test_atmosphere_native.gd')]:
        run(name, [*prefix, '--script', 'res://tests/' + script, '--', '--output', str(output / name)])
    run('retained-texture-native', [*prefix, '--script', 'res://tests/test_textured_native.gd', '--', '--capture-dir', str(output / 'retained-texture'), '--report', str(output / 'retained-texture.json')])
    run('retained-wind-native', [*prefix, '--script', 'res://tests/test_cel_contract.gd', '--', '--capture-dir', str(output / 'retained-wind'), '--report', str(output / 'retained-wind.json')])
    run('missing-final-manifest-refusal', [args.godot, '--headless', '--path', str(project), '--', '--self-test', '--report', str(output / 'missing-final-manifest.json')], expected=2)
    run('old-scene-four-state-controls', [*prefix, '--', '--no-forest', '--self-test', '--wind-time', '1.25', '--capture-dir', str(output / 'old-scene'), '--report', str(output / 'old-scene.json')])
    run('old-scene-no-fog', [*prefix, '--', '--no-forest', '--no-fog', '--look', 'day', '--wind-time', '1.25', '--capture-dir', str(output / 'old-no-fog'), '--report', str(output / 'old-no-fog.json')])
    run('old-scene-motion', [*prefix, '--', '--no-forest', '--look', 'day', '--wind-time', '0', '--wind-frames', str(output / 'old-motion'), '--frame-count', '60', '--capture-fps', '15', '--report', str(output / 'old-motion.json')])
    run('old-scene-no-wind', [*prefix, '--', '--no-forest', '--no-wind', '--look', 'day', '--wind-time', '0', '--wind-frames', str(output / 'old-no-wind'), '--frame-count', '4', '--capture-fps', '15', '--report', str(output / 'old-no-wind.json')])
    unchanged = sources == source_hashes(project)
    # Parse semantic receipts, not just process exit banners.
    receipts = {}
    for name in ['structural.json','forest-field/result.json','atmosphere/result.json','retained-texture.json','retained-wind.json','old-scene.json','old-no-fog.json','old-motion.json','old-no-wind.json']:
        path = output / name
        r = json.loads(path.read_text()) if path.exists() else {}
        receipts[name] = r.get('passed') is True
    refusal_path = output / 'missing-final-manifest.json'
    refused = json.loads(refusal_path.read_text()) if refusal_path.exists() else {}
    receipts['missing-final-manifest'] = refused.get('passed') is False and 'manifest missing' in refused.get('error','')
    passed = all(e['passed'] for e in entries) and all(receipts.values()) and unchanged
    report = dict(passed=passed, scope='native synthetic forest fields/atmosphere and retained old GLB controls; final parent assets absent and required', entries=entries, semantic_receipts=receipts, source_sha256=sources, sources_unchanged=unchanged, limitations=['not final forest geometry acceptance','not Windows/HYTE/power or uncapped GPU qualification','forced readback and capped intervals are not performance throughput'])
    (output / 'result.json').write_text(json.dumps(report, indent=2)+'\n')
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main())
