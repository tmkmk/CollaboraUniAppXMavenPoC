import json
import sys
from pathlib import Path
import zipfile
import xml.etree.ElementTree as ET

session = json.loads(Path(sys.argv[1]).read_text())
root = Path('/data/collabora-online/data') / session['sessionId']
state = json.loads((root / 'state.json').read_text())
print(json.dumps({k: state.get(k) for k in ('status', 'version', 'size', 'baselineVersion', 'lastError', 'commands', 'finalize')}, ensure_ascii=False))
file = root / ('version-' + str(state['version']))
with zipfile.ZipFile(file) as doc:
    xml = ET.fromstring(doc.read('word/document.xml'))
    ns = {'w': 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'}
    print('text:', ''.join(xml.itertext())[:400])
    print('insertions:', len(xml.findall('.//w:ins', ns)))
