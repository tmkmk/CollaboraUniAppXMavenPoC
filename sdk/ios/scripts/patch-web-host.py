#!/usr/bin/env python3
"""Install the narrow iOS input barrier into the isolated upstream build source."""
import argparse
from pathlib import Path

MARKER = '// iOS host input barrier v1'
ANCHOR = '\t/// Sends everything waiting, however many changes are in flight.\n\tpublic static sendAllWaiting()'
METHOD = '''\t// iOS host input barrier v1
\tpublic static hostInputSettled(): boolean {
\t\treturn !ChangeOutbox.sending && ChangeOutbox.waiting.length === 0 &&
\t\t\tChangeOutbox.held.size === 0 && ChangeOutbox.inFlight.length === 0 &&
\t\t\t!ChangeOutbox.undoOnItsWay();
\t}

'''
BRIDGE = '''
// iOS host input barrier v1
(globalThis as any).collaboraInputBarrier = {
\tflush(): boolean {
\t\tconst input = app.map && (app.map._textInput as any);
\t\tif (!input || input._isComposing !== false || !app.socket || !app.socket.connected()) return false;
\t\tChangeOutbox.sendEverythingAhead();
\t\treturn true;
\t},
\tisSettled(): boolean {
\t\tconst input = app.map && (app.map._textInput as any);
\t\treturn !!input && input._isComposing === false && !!app.socket &&
\t\t\tapp.socket.connected() && ChangeOutbox.hostInputSettled();
\t},
};
'''

def patch_mobile_socket(root: Path) -> None:
    path = root / 'browser/js/global.js'
    text = path.read_text(encoding='utf-8')
    marker = '// iOS host tracks the age of each active write.'
    if marker in text:
        if text.count(marker) != 1:
            raise ValueError('unexpected mobile socket patch')
        print('mobile socket patch already applied')
        return
    changes = [
        ("\t\tthis._signalErrorClose = function() {\n\t\t\tclearInterval(this.pollInterval);\n\t\t\tclearTimeout(this.delaySession);\n\t\t\tthis.pollInterval = undefined;", "\t\tthis._signalErrorClose = function() {\n\t\t\tclearInterval(this.pollInterval);\n\t\t\tclearTimeout(this.delaySession);\n\t\t\tif (this.mobileWriteStarted) { this.mobileWriteStarted.clear(); this.mobileWritePending = false; }\n\t\t\tthis.pollInterval = undefined;"),
        ("\t\t\tif (that.msgInflight >= 4) // something went badly wrong.\n\t\t\t{", "\t\t\tif (that.msgInflight >= 4) // something went badly wrong.\n\t\t\t{\n\t\t\t\tif (that.mobileWriteStarted) that.mobileWritePending = true;"),
        ("\t\t\t\telse if (performance.now() - that.lastDataTimestamp > 30 * 1000)", "\t\t\t\telse if (that.mobileWriteStarted ?\n\t\t\t\t\tthat.mobileWriteStarted.size > 0 && performance.now() - Math.min(...that.mobileWriteStarted.values()) > 30 * 1000 :\n\t\t\t\t\tperformance.now() - that.lastDataTimestamp > 30 * 1000)"),
        ("\t\t\treq.addEventListener('load', function() {\n\t\t\t\tif (this.status == 200)", "\t\t\treq.addEventListener('load', function() {\n\t\t\t\tif (that.mobileWriteStarted && !that.mobileWriteStarted.has(req)) return;\n\t\t\t\tif (that.mobileWriteStarted) that.mobileWriteStarted.set(req, performance.now());\n\t\t\t\tif (this.status == 200)"),
        ("\t\t\treq.addEventListener('loadend', function() {\n\t\t\t\tthat.msgInflight--;\n\t\t\t});\n\t\t\tconst toSend", "\t\t\treq.addEventListener('loadend', function() {\n\t\t\t\tif (that.mobileWriteStarted && !that.mobileWriteStarted.delete(req)) return;\n\t\t\t\tthat.msgInflight--;\n\t\t\t\tif (that.mobileWriteStarted && that.mobileWritePending && that.readyState === 1) {\n\t\t\t\t\tthat.mobileWritePending = false;\n\t\t\t\t\tthat.doSend();\n\t\t\t\t}\n\t\t\t});\n\t\t\tconst toSend"),
        ("\t\t\tthat.msgInflight++;\n\t\t\t// terminate all messages", "\t\t\tthat.msgInflight++;\n\t\t\tif (that.mobileWriteStarted) that.mobileWriteStarted.set(req, performance.now());\n\t\t\t// terminate all messages"),
        ("\t\t\tsuper(\"cool:/cool/mobilesocket\" + url);\n\n\t\t\tdelete this.send;", "\t\t\tsuper(\"cool:/cool/mobilesocket\" + url);\n\n\t\t\t// iOS host tracks the age of each active write.\n\t\t\tthis.mobileWriteStarted = new Map();\n\t\t\tdelete this.send;"),
    ]
    for old, new in changes:
        if text.count(old) != 1:
            raise ValueError('unexpected ProxySocket source; refusing patch')
        text = text.replace(old, new, 1)
    path.write_text(text, encoding='utf-8')
    print('mobile socket patch applied to', path)

def patch_ios_readonly_ui(root: Path) -> None:
    path = root / 'browser/src/control/Permission.js'
    text = path.read_text(encoding='utf-8')
    marker = '// iOS host enforces the file-level read-only permission.'
    button = "\t\t\tif (window.ThisIsTheiOSApp && app.isReadOnly()) {\n\t\t\t\tbutton.hide();\n\t\t\t}\n\t\t\telse if (perm === 'view' && reconnectPending) {"
    guard = "\t\t// iOS host enforces the file-level read-only permission.\n\t\tif (window.ThisIsTheiOSApp && app.isReadOnly()) return;"
    if marker in text:
        if text.count(marker) != 1 or button not in text or guard not in text:
            raise ValueError('existing iOS read-only UI patch differs')
        print('iOS read-only UI patch already applied')
        return
    old_button = "\t\t\tif (perm === 'view' && reconnectPending) {"
    old_guard = "\t_switchToEditMode: function () {\n"
    if text.count(old_button) != 1 or text.count(old_guard) != 1:
        raise ValueError('unexpected Permission.js source; refusing patch')
    text = text.replace(old_button, button, 1)
    text = text.replace(old_guard, old_guard + guard + '\n', 1)
    path.write_text(text, encoding='utf-8')
    print('iOS read-only UI patch applied to', path)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path, help='isolated online source root')
    args = parser.parse_args()
    path = args.source.resolve() / 'browser/src/app/ChangeOutbox.ts'
    text = path.read_text(encoding='utf-8')
    patch_mobile_socket(args.source.resolve())
    patch_ios_readonly_ui(args.source.resolve())
    if MARKER in text:
        if text.count(MARKER) != 2 or METHOD not in text or not text.endswith(BRIDGE):
            raise SystemExit('existing barrier differs from expected patch')
        print('web host patch already applied')
        return
    if text.count(ANCHOR) != 1 or not text.rstrip().endswith('}'):
        raise SystemExit('unexpected ChangeOutbox source; refusing patch')
    path.write_text(text.replace(ANCHOR, METHOD + ANCHOR, 1) + BRIDGE, encoding='utf-8')
    print('web host patch applied to', path)

if __name__ == '__main__':
    main()
