#!/usr/bin/env python3
"""Create a version-pinned browser bundle overlay; never edit the source in place."""
import hashlib
import pathlib
import sys

EXPECTED = "d175bb9c6e23d17247d2254d098783540e630560656e57bcd9123bd44ab9ef19"
MARKER = b"}}class bt{static{"
HOOK = b"""}}globalThis.collaboraInputBarrier=Object.freeze({flush:function(){const m=app.map,t=m&&m._textInput,s=app.socket;if(!t||t._isComposing!==false||!s||!s.socket||s.socket.readyState!==1||!Array.isArray(s._msgQueue)||s._msgQueue.length)return false;He.letGoOfWhatIsHeld();He.sendAllWaiting();return !He.sending&&!He.waiting.length&&!He.held.size&&s.socket.readyState===1&&!s._msgQueue.length;}});class bt{static{"""
if len(sys.argv) != 3:
    raise SystemExit("usage: patch_official_bundle.py ORIGINAL OUTPUT")
source, output = map(pathlib.Path, sys.argv[1:])
if source.resolve() == output.resolve() or output.exists():
    raise SystemExit("output must be a new separate file")
data = source.read_bytes()
if hashlib.sha256(data).hexdigest() != EXPECTED or data.count(MARKER) != 1:
    raise SystemExit("unsupported bundle; refusing patch")
welcome = b"onUpdateList:function(){!this.\nisGuest()&&a.autoShowWelcome&&this.shouldWelcome()?"
if data.count(welcome) != 1:
    raise SystemExit("unsupported welcome logic; refusing patch")
result = data.replace(MARKER, HOOK, 1).replace(welcome, welcome.replace(b"a.autoShowWelcome", b"false"), 1)
with output.open("xb") as stream:
    stream.write(result)
print("sha256=" + hashlib.sha256(result).hexdigest())
