#!/usr/bin/env python3
"""Carry the native iOS view permission into the isolated Mobile WSD session.

Usage: python3 patch-readonly-session.py /path/to/isolated/online
The script is idempotent and leaves .pre-embedded backups before first writes.
"""

import argparse
from pathlib import Path


def replace_once(path: Path, old: str, new: str, marker: str) -> None:
    source = path.read_text(encoding="utf-8")
    if marker in source:
        return
    if source.count(old) != 1:
        raise RuntimeError(f"Expected one insertion point in {path}, found {source.count(old)}")
    backup = path.with_name(path.name + ".pre-embedded")
    if not backup.exists():
        backup.write_text(source, encoding="utf-8")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")


def patch(root: Path) -> None:
    mobile = root / "common" / "MobileApp.hpp"
    document = root / "ios" / "Mobile" / "CODocument.mm"
    broker = root / "wsd" / "DocumentBroker.cpp"
    for path in (mobile, document, broker):
        if not path.is_file():
            raise RuntimeError(f"Expected isolated Online source: {path}")

    replace_once(mobile,
                 "    CODocument *coDocument;\n",
                 "    CODocument *coDocument;\n    bool collaboraNativeReadOnly = true; // CE_NATIVE_READONLY\n",
                 "CE_NATIVE_READONLY")
    replace_once(document,
                 "    DocumentData::allocate(appDocId).coDocument = self;\n",
                 "    DocumentData::allocate(appDocId).coDocument = self;\n"
                 "    DocumentData::get(appDocId).collaboraNativeReadOnly = readOnly; // CE_NATIVE_READONLY\n",
                 "collaboraNativeReadOnly = readOnly; // CE_NATIVE_READONLY")
    replace_once(broker,
                 "#include <common/Log.hpp>\n",
                 "#include <common/Log.hpp>\n#ifdef IOS\n#include <common/MobileApp.hpp>\n#endif // CE_NATIVE_READONLY\n",
                 "#endif // CE_NATIVE_READONLY")
    old = """                else if (Util::isMobileApp())
                {
                    if (localfileinfo->getUserCanWrite())
"""
    new = """                else if (Util::isMobileApp())
                {
#ifdef IOS
                    // CE_NATIVE_READONLY: the signed native host selected view mode.
                    // The writable local working copy does not grant edit permission.
                    const DocumentData* nativeDocument = DocumentData::getIfExists(getMobileAppDocId());
                    const bool nativeReadOnly = !nativeDocument || nativeDocument->collaboraNativeReadOnly;
                    if (nativeReadOnly)
                    {
                        session->setWritable(false);
                        session->setReadOnly(true);
                        session->setAllowChangeComments(false);
                        session->setAllowManageRedlines(false);
                        session->sendFileMode(true, false, false, /*readOnlyFile=*/true);
                    }
                    else
#endif
                    if (localfileinfo->getUserCanWrite())
"""
    replace_once(broker, old, new, "// CE_NATIVE_READONLY: the signed native host selected view mode.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("online_root", type=Path)
    patch(parser.parse_args().online_root.resolve())
