#!/usr/bin/env python3
"""Reserve a shared acceptance version and update only the isolated host."""
from pathlib import Path
import fcntl
import json
import os
import sys
import xml.etree.ElementTree as ET

if len(sys.argv) != 4 or sys.argv[1] not in ('classic', 'x'):
    raise SystemExit('Usage: allocate-acceptance-version.py classic|x HOST STATE')
kind, host_arg, state_arg = sys.argv[1:]
host = Path(host_arg)
state = Path(state_arg)
marker_path = host / ('.collabora-acceptance.json' if kind == 'classic' else '.collabora-uniappx-acceptance.json')
marker = json.loads(marker_path.read_text())
if kind == 'classic':
    root = host / 'HBuilder-Hello' / 'HBuilder-Hello'
    manifest_path = root / 'Pandora' / 'apps' / marker['app_id'] / 'www' / 'manifest.json'
    control_path = root / 'control.xml'
    control = ET.parse(control_path)
    app = control.find('./apps/app')
    if app is None or app.get('appid') != marker['app_id']:
        raise SystemExit('control.xml app id mismatch')
else:
    manifest_path = host / 'UniAppXVaporDemo' / 'uni-app-x' / 'apps' / marker['app_id'] / 'www' / 'manifest.json'
manifest = json.loads(manifest_path.read_text())
if manifest.get('id') != marker['app_id']:
    raise SystemExit('manifest app id mismatch')
state.parent.mkdir(parents=True, exist_ok=True)
with state.with_suffix('.lock').open('a+') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    previous = json.loads(state.read_text())['code'] if state.exists() else 20501
    code = max(int(previous), 20501) + 1
    if code > 999999:
        raise SystemExit('Acceptance version exhausted')
    name = f'{code // 10000}.{(code // 100) % 100}.{code % 100}'
    temporary = state.with_suffix('.tmp')
    temporary.write_text(json.dumps({'code': code, 'name': name}) + '\n')
    os.replace(temporary, state)
manifest['version'] = {'name': name, 'code': str(code)}
manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, separators=(',', ':')))
if kind == 'classic':
    app.set('appver', name)
    control.write(control_path, encoding='utf-8', xml_declaration=True)
marker['version'] = {'name': name, 'code': code}
marker_path.write_text(json.dumps(marker, ensure_ascii=False, indent=2) + '\n')
print(f'{name} {code}')
