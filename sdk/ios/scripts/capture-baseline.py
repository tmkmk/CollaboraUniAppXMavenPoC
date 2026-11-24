"""Capture source evidence without changing either upstream or the business app."""
import hashlib
import json
from pathlib import Path
import subprocess

repo = Path(__file__).resolve().parents[3]
app = repo.parent / 'mdy-app'
upstream = repo / 'collabora-source/online'

def git(*args):
    return subprocess.check_output(['git', '-C', str(upstream), *args]).decode('utf-8').strip()

def inventory(root, paths):
    return [{'path': str(p.relative_to(root)).replace('\\', '/'),
             'sha256': hashlib.sha256(p.read_bytes()).hexdigest(), 'bytes': p.stat().st_size}
            for p in sorted(paths) if p.is_file()]

plugin = app / 'uni_modules/mac-collabora-editor'
baseline = {
    'androidCoordinate': 'io.github.tmkmk.collabora:collabora-engine:0.1.14',
    'publishedAarMatchesSource': 'not-yet-verified',
    'upstreamCommit': git('rev-parse', 'HEAD'),
    'upstreamWorkingTree': git('status', '--short').splitlines(),
    'upstreamTrackedDiffSHA256': hashlib.sha256(subprocess.check_output(
        ['git', '-C', str(upstream), 'diff', '--binary', 'HEAD'])).hexdigest(),
    'businessReference': inventory(app, list(plugin.rglob('*.uts')) + list(plugin.rglob('config.json'))
                                   + [app / 'utils/collabora-editor.ts']),
    'androidPatchScripts': inventory(repo, (repo / 'sdk/collabora-engine').glob('*.py')),
    'iosSources': inventory(upstream, (upstream / 'ios').rglob('*')),
    'note': 'Source inventory only; not proof of Maven binary identity or iOS acceptance.'
}
output = repo / 'docs/ios/baseline-0.1.14.json'
output.write_text(json.dumps(baseline, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print('Wrote source baseline:', output)
