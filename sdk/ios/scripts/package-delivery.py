#!/usr/bin/env python3
"""Package an existing iOS SDK candidate; packaging does not establish acceptance.

Example: python package-delivery.py --framework C:/build/CollaboraEditorSDK.xcframework
 --notices C:/build/third-party-notices --output C:/delivery/candidate
 --build-label candidate-1 --acceptance-note "Device tests pending"
Creates the new output directory and a sibling <directory>.zip. Inputs are never modified.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[3]
PLUGIN_FILES = (
    'README.md', 'scripts/README.md', 'scripts/prepare-acceptance-host.py',
    'scripts/ensure-x-autostart.py',
    'scripts/verify-classic-resources.py',
    'scripts/ensure-x-kscrash.rb', 'scripts/audit-x-framework-deps.py',
    'scripts/templates/diagnostics.uts', 'scripts/templates/AcceptanceDiagnostics.swift',
    'scripts/templates/diagnostics-package.json', 'scripts/templates/index.vue',
    'scripts/templates/index.uvue', 'utils/collabora-editor.ts',
    'uni_modules/mac-collabora-editor/package.json',
    'uni_modules/mac-collabora-editor/readme.md',
    'uni_modules/mac-collabora-editor/utssdk/interface.uts',
    'uni_modules/mac-collabora-editor/utssdk/app-ios/config.json',
    'uni_modules/mac-collabora-editor/utssdk/app-ios/index.uts',
)
DOCS = ('API_CONTRACT.md', 'DEVICE_ACCEPTANCE.md', 'RESOURCE_DELIVERY_VERIFICATION.md',
        'DELIVERY_2026-11-18.md',
        'baseline-0.1.14.json')
BUILD_SCRIPTS = ('build-env.sh', 'prepare-engine-source.py', 'normalize-build-text.py',
                 'configure-engine.sh', 'configure-online.sh', 'import-build-cache.py',
                 'build-engine.py', 'build-web-resources.sh', 'create-framework-project.rb',
                 'attach-framework-resources.rb', 'prepare-bundled-resources.py',
                 'build-framework.sh', 'package-framework.sh', 'publish-dynamic-fonts.py',
                 'prepare-uniappx-frameworks.rb', 'integrate-uniappx-frameworks.rb',
                 'capture-baseline.py',
                 'generate-font-notices.py', 'collect-delivery-notices.py')
PATCHES = ('patch-embedded-host.py', 'patch-save-barrier.py', 'patch-readonly-session.py',
           'patch-controller-lifecycle.py', 'patch-web-host.py')
SOURCE_FILES = (
    'CollaboraEditorBridge/CollaboraEditorBridge.swift', 'CollaboraEditorBridge/CollaboraBuildConfig.json',
    'CollaboraEditorBridge/CENativeEngine.mm', 'CollaboraEditorBridge/CENativeEngine.h',
    'CollaboraEditorBridge/CEEditorViewController.mm', 'CollaboraEditorBridge/CEEditorViewController.h',
    'CollaboraRuntimeManager/ResourceRuntimeCoordinator.swift', 'CollaboraRuntimeManager/ResourceManifest.swift',
    'CollaboraRuntimeManager/ResourceLocator.swift', 'CollaboraRuntimeManager/ResourceInstaller.swift',
    'CollaboraRuntimeManager/ResourceFontRegistrar.swift', 'CollaboraRuntimeManager/ResourceDownloader.swift',
    'CollaboraRuntimeManager/DocumentWorkspace.swift',
)


def copy_file(source, dest):
    if source.is_symlink() or not source.is_file():
        raise ValueError('missing or unsupported file: ' + str(source))
    if source.suffix.lower() in {'.ipa', '.p12', '.pfx', '.key', '.mobileprovision'}:
        raise ValueError('credential or IPA is not accepted: ' + str(source))
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, dest)


def copy_tree(source, dest):
    if source.is_symlink() or not source.is_dir():
        raise ValueError('missing or unsupported directory: ' + str(source))
    for item in sorted(source.rglob('*')):
        if item.is_symlink():
            raise ValueError('symbolic link not supported: ' + str(item))
        if item.is_dir():
            (dest / item.relative_to(source)).mkdir(parents=True, exist_ok=True)
        elif item.is_file():
            copy_file(item, dest / item.relative_to(source))
        else:
            raise ValueError('unsupported file: ' + str(item))


def digest(path):
    sha = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            sha.update(block)
    return sha.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--framework', type=Path, required=True, help='existing CollaboraEditorSDK.xcframework')
    parser.add_argument('--notices', type=Path, required=True, help='collected third-party notices')
    parser.add_argument('--output', type=Path, required=True, help='new absolute directory; sibling ZIP must also be absent')
    parser.add_argument('--build-label', required=True)
    parser.add_argument('--acceptance-note', required=True)
    args = parser.parse_args()
    if not args.build_label.strip() or not args.acceptance_note.strip():
        parser.error('build label and acceptance note must not be empty')
    if not args.output.is_absolute():
        parser.error('output must be an absolute path')
    output = args.output
    archive = output.with_name(output.name + '.zip')
    if output.exists() or output.is_symlink() or archive.exists() or archive.is_symlink():
        raise SystemExit('refusing to overwrite directory or ZIP')
    if args.framework.name != 'CollaboraEditorSDK.xcframework':
        raise SystemExit('expected CollaboraEditorSDK.xcframework')
    if not (args.framework / 'Info.plist').is_file():
        raise SystemExit('framework Info.plist missing')
    if not (args.notices / 'inventory.json').is_file() or not (args.notices / 'README.md').is_file():
        raise SystemExit('notices inventory or README missing')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.ios-delivery-', dir=output.parent) as tmp:
        staged = Path(tmp) / 'delivery'
        staged.mkdir()
        plugin = ROOT / 'sdk/ios/uni-plugin'
        for name in PLUGIN_FILES:
            copy_file(plugin / name, staged / 'sdk/ios/uni-plugin' / name)
        framework_dest = staged / 'sdk/ios/uni-plugin/uni_modules/mac-collabora-editor/utssdk/app-ios/Frameworks/CollaboraEditorSDK.xcframework'
        copy_tree(args.framework, framework_dest)
        for name in DOCS:
            copy_file(ROOT / 'docs/ios' / name, staged / 'docs/ios' / name)
        copy_file(ROOT / 'sdk/ios/README.md', staged / 'sdk/ios/README.md')
        copy_file(ROOT / 'sdk/ios/BUILDING.md', staged / 'sdk/ios/BUILDING.md')
        for name in PATCHES + BUILD_SCRIPTS:
            copy_file(ROOT / 'sdk/ios/scripts' / name, staged / 'sdk/ios/scripts' / name)
        copy_file(ROOT / 'sdk/ios/Package.swift', staged / 'sdk/ios/Package.swift')
        copy_file(ROOT / 'sdk/ios/Tests/ResourceTests.swift', staged / 'sdk/ios/Tests/ResourceTests.swift')
        copy_file(ROOT / 'docs/IOS_PORT_0.1.14_DYNAMIC_RESOURCES_PLAN.md', staged / 'docs/IOS_PORT_0.1.14_DYNAMIC_RESOURCES_PLAN.md')
        for name in SOURCE_FILES:
            copy_file(ROOT / 'sdk/ios' / name, staged / 'sdk/ios' / name)
        copy_tree(args.notices, staged / 'third-party-notices')
        files = [{'path': p.relative_to(staged).as_posix(), 'size': p.stat().st_size, 'sha256': digest(p)}
                 for p in sorted(staged.rglob('*')) if p.is_file()]
        manifest = {'buildLabel': args.build_label, 'acceptanceNote': args.acceptance_note,
                    'notice': 'Packaging alone does not establish acceptance.', 'files': files}
        (staged / 'delivery-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        temp_zip = Path(tmp) / 'delivery.zip'
        with zipfile.ZipFile(temp_zip, 'x', compression=zipfile.ZIP_DEFLATED, allowZip64=True) as z:
            for item in sorted(staged.rglob('*')):
                if item.is_file():
                    z.write(item, item.relative_to(staged).as_posix())
        # Exclusive ZIP creation avoids replacing another process's artifact.
        created_archive = False
        try:
            with archive.open('xb') as stream:
                created_archive = True
                with temp_zip.open('rb') as source:
                    shutil.copyfileobj(source, stream, 1024 * 1024)
            os.rename(staged, output)
        except BaseException:
            if created_archive:
                archive.unlink()
            raise
    print('Created', output, 'and', archive, 'with', len(files), 'inventoried files')


if __name__ == '__main__':
    main()
