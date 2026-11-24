"""Create and verify a member-wise delta between signed IPA archives."""
import argparse
import hashlib
import json
import zipfile

def digest(data):
    return hashlib.sha256(data).hexdigest()

parser = argparse.ArgumentParser()
parser.add_argument('mode', choices=['create', 'apply'])
parser.add_argument('old')
parser.add_argument('new_or_delta')
parser.add_argument('output')
args = parser.parse_args()

with zipfile.ZipFile(args.old) as old:
    if args.mode == 'create':
        with zipfile.ZipFile(args.new_or_delta) as new, zipfile.ZipFile(args.output, 'w', compression=zipfile.ZIP_DEFLATED) as delta:
            old_names = set(old.namelist())
            manifest = []
            for item in new.infolist():
                data = new.read(item)
                same = item.filename in old_names and digest(old.read(item.filename)) == digest(data)
                manifest.append({'name': item.filename, 'sha256': digest(data), 'same': same, 'external_attr': item.external_attr, 'create_system': item.create_system, 'date_time': item.date_time, 'compress_type': item.compress_type})
                if not same:
                    delta.writestr(item.filename, data)
            delta.writestr('__ipa_delta_manifest__.json', json.dumps(manifest))
            print('members', len(manifest), 'changed', sum(not x['same'] for x in manifest))
    else:
        with zipfile.ZipFile(args.new_or_delta) as delta, zipfile.ZipFile(args.output, 'x') as result:
            manifest = json.loads(delta.read('__ipa_delta_manifest__.json'))
            for entry in manifest:
                data = (old if entry['same'] else delta).read(entry['name'])
                if digest(data) != entry['sha256']:
                    raise ValueError('SHA mismatch: ' + entry['name'])
                item = zipfile.ZipInfo(entry['name'], tuple(entry['date_time']))
                item.external_attr = entry['external_attr']
                item.create_system = entry['create_system']
                item.compress_type = entry['compress_type']
                result.writestr(item, data)
            print('verified members', len(manifest))
