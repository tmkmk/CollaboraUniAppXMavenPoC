"""Run a resumable iOS engine build with a disk reserve and durable status."""
import argparse
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import time

root = Path.home() / 'collabora-build'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--target', choices=['Library_sofficeapp'],
                    help='Rebuild only the changed native bridge library using existing dependencies')
arguments = parser.parse_args()
source = root / 'src/online-6c172ae/engine'
status = root / 'logs/engine-build-status.json'
environment = dict(os.environ)
environment['PATH'] = ':'.join([
    str(root / 'tools/make/4.4.1/bin'), str(root / 'tools/make/4.4.1/libexec/gnubin'),
    str(root / 'tools/node-v20.20.2-darwin-arm64/bin'), str(root / 'venv/bin'),
    '/opt/homebrew/bin', environment['PATH']])
environment.update(LANG='en_US.UTF-8', https_proxy='http://127.0.0.1:7897', http_proxy='http://127.0.0.1:7897')

def record(state, **values):
    data = dict(state=state, target=arguments.target or 'all', timestamp=time.time(), freeBytes=shutil.disk_usage(root).free, **values)
    temporary = status.with_suffix('.tmp')
    temporary.write_text(json.dumps(data, indent=2) + '\n')
    temporary.replace(status)

if status.exists():
    previous = json.loads(status.read_text())
    if previous.get('state') == 'running':
        try:
            os.kill(previous['pid'], 0)
        except ProcessLookupError:
            pass
        else:
            raise SystemExit('Existing build process still alive; refusing duplicate.')

reserve = 12 * 1024 ** 3
if shutil.disk_usage(root).free < reserve:
    record('disk-reserve')
    raise SystemExit('Insufficient disk reserve; no build started.')
with (root / 'logs/engine-build.log').open('a') as log:
    command = [str(root / 'tools/make/4.4.1/bin/gmake'), '-j4']
    if arguments.target:
        command.append(arguments.target)
    process = subprocess.Popen(command,
                               cwd=source, env=environment, stdout=log, stderr=subprocess.STDOUT,
                               start_new_session=True)
    record('running', pid=process.pid)
    while process.poll() is None:
        if shutil.disk_usage(root).free < reserve:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=30)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            record('disk-reserve', exitCode=process.returncode)
            raise SystemExit('Stopped only this build process group to preserve free space.')
        record('running', pid=process.pid)
        time.sleep(10)
    record('succeeded' if process.returncode == 0 else 'failed', exitCode=process.returncode)
    raise SystemExit(process.returncode)
