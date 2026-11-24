"""Check a saved DOCX for the expected prefix and unchanged input file."""
import argparse
import hashlib
import json
import zipfile
from pathlib import Path
from xml.etree import ElementTree


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--source-sha256', required=True)
    parser.add_argument('--saved', type=Path, required=True)
    parser.add_argument('--prefix', required=True)
    args = parser.parse_args()
    if args.source.resolve() == args.saved.resolve():
        parser.error('source and saved must be different files')
    namespace = {'w': 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'}
    with zipfile.ZipFile(args.saved) as document:
        root = ElementTree.fromstring(document.read('word/document.xml'))
    paragraphs = []
    for paragraph in root.findall('./w:body/w:p', namespace):
        text = ''.join(node.text or '' for node in paragraph.findall('.//w:t', namespace))
        if text:
            paragraphs.append(text)
    source_hash = sha256(args.source)
    result = {'source_unchanged': source_hash.lower() == args.source_sha256.lower(),
              'saved_sha256': sha256(args.saved),
              'first_paragraph_starts_with_prefix': bool(paragraphs and paragraphs[0].startswith(args.prefix))}
    print(json.dumps(result))
    if not result['source_unchanged'] or not result['first_paragraph_starts_with_prefix']:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
