"""Wait for verified dependency archives, then start one monitored engine build."""
import json
from pathlib import Path
import re
import subprocess
import sys
import time

root = Path.home() / 'collabora-build'
status = root / 'logs/cache-resume-status.json'
plan = (root / 'logs/engine-fetch-plan.log').read_text()
required = {url.rsplit('/', 1)[1] for url in
            re.findall(r'https://gerrit\.collaboraoffice\.com/(?:src|extern)/[^\s]+', plan)}
deadline = time.monotonic() + 7200
while time.monotonic() < deadline:
    subprocess.run([sys.executable, str(root / 'import-build-cache.py')], check=True)
    report = json.loads((root / 'logs/build-cache-import.json').read_text())
    missing = sorted(required - set(report['imported']))
    status.write_text(json.dumps(dict(state='waiting-cache' if missing else 'starting-build',
                                     timestamp=time.time(), remaining=missing), indent=2) + '\n')
    if not missing:
        result = subprocess.run([sys.executable, str(root / 'build-engine.py')])
        status.write_text(json.dumps(dict(state='build-finished', timestamp=time.time(),
                                         exitCode=result.returncode), indent=2) + '\n')
        raise SystemExit(result.returncode)
    time.sleep(30)
status.write_text(json.dumps(dict(state='cache-timeout', remaining=missing), indent=2) + '\n')
raise SystemExit('Dependency transfer incomplete after two hours; build not started.')
