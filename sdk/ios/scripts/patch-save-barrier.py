#!/usr/bin/env python3
"""Add an iOS-only browser -> WSD -> Kit save barrier to an isolated Online tree.

Usage: python3 patch-save-barrier.py /path/to/isolated/online
The script refuses an unexpected source layout and is safe to run twice.
"""

import argparse
from pathlib import Path


def replace_once(path: Path, old: str, new: str, marker: str) -> None:
    source = path.read_text(encoding="utf-8")
    if marker in source:
        return
    if source.count(old) != 1:
        raise RuntimeError(f"Expected one insertion point in {path}, found {source.count(old)}")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")


def patch(root: Path) -> None:
    wsd = root / "wsd" / "ClientSession.cpp"
    kit = root / "kit" / "ChildSession.cpp"
    if not wsd.is_file() or not kit.is_file():
        raise RuntimeError("Expected an isolated Collabora Online source root")

    wsd_old = '    else if (tokens.equals(0, "ping"))\n'
    wsd_new = '''#if MOBILEAPP
    // Echo only after the message has travelled through the document broker to Kit.
    // A WSD-local pong is not an editor-input barrier.
    else if (tokens.equals(0, "collabora-savebarrier"))
    {
        std::string id;
        if (tokens.size() != 2 || !getTokenString(tokens[1], "id", id) ||
            id.size() != 36 ||
            !std::all_of(id.begin(), id.end(), [](unsigned char c) {
                return std::isxdigit(c) || c == '-';
            }))
        {
            logSyntaxErrorDetails(tokens, firstLine);
            return false;
        }
        return forwardToChild(firstLine, docBroker);
    }
#endif
    else if (tokens.equals(0, "ping"))
'''
    replace_once(wsd, wsd_old, wsd_new, "A WSD-local pong is not an editor-input barrier.")

    wsd_clean_old = '    else if (tokens.equals(0, "collabora-savebarrier"))\n'
    wsd_clean_new = '''    else if (tokens.equals(0, "collabora-cleanbaseline"))
    {
        std::string id;
        if (tokens.size() != 2 || !getTokenString(tokens[1], "id", id) ||
            id.size() != 36 ||
            !std::all_of(id.begin(), id.end(), [](unsigned char c) {
                return std::isxdigit(c) || c == '-';
            }))
        {
            logSyntaxErrorDetails(tokens, firstLine);
            return false;
        }
        return forwardToChild(firstLine, docBroker);
    }
    else if (tokens.equals(0, "collabora-savebarrier"))
'''
    replace_once(wsd, wsd_clean_old, wsd_clean_new, 'else if (tokens.equals(0, "collabora-cleanbaseline"))')

    kit_old = '    else if (tokens.equals(0, "commandvalues"))\n'
    kit_new = '''#if MOBILEAPP
    else if (tokens.equals(0, "collabora-savebarrier"))
    {
        std::string id;
        if (!_isDocLoaded || !getLOKitDocument() || tokens.size() != 2 ||
            !getTokenString(tokens[1], "id", id) || id.size() != 36 ||
            !std::all_of(id.begin(), id.end(), [](unsigned char c) {
                return std::isxdigit(c) || c == '-';
            }))
            return false;
        // This executes on the Kit input loop after preceding key/textinput/UNO input.
        // Query COKit synchronously before returning the matching acknowledgement.
        getLOKitDocument()->getCommandValues(".uno:UndoCount");
        return sendTextFrame("collabora-savebarrier: id=" + id);
    }
#endif
    else if (tokens.equals(0, "commandvalues"))
'''
    replace_once(kit, kit_old, kit_new, 'return sendTextFrame("collabora-savebarrier: id=" + id);')

    kit_clean_old = '    else if (tokens.equals(0, "collabora-savebarrier"))\n'
    kit_clean_new = '''    else if (tokens.equals(0, "collabora-cleanbaseline"))
    {
        std::string id;
        if (!_isDocLoaded || !getLOKitDocument() || tokens.size() != 2 ||
            !getTokenString(tokens[1], "id", id) || id.size() != 36 ||
            !std::all_of(id.begin(), id.end(), [](unsigned char c) {
                return std::isxdigit(c) || c == '-';
            }))
            return false;
        // Reset only after all preceding review UNO commands reached Kit.
        if (_collaboraBaselineDone)
            return sendTextFrame("collabora-cleanbaseline: id=" + id + " result=error");
#ifdef IOS
        if (!DocumentData::consumeBaselineToken(_docManager->getMobileAppDocId(), id))
            return sendTextFrame("collabora-cleanbaseline: id=" + id + " result=error");
#endif
        _collaboraBaselineDone = true;
        const bool result = collaboraMobileResetModified(getLOKitDocument().get());
        return sendTextFrame("collabora-cleanbaseline: id=" + id + " result=" +
                             (result ? "ok" : "error"));
    }
    else if (tokens.equals(0, "collabora-savebarrier"))
'''
    replace_once(kit, kit_clean_old, kit_clean_new, 'else if (tokens.equals(0, "collabora-cleanbaseline"))')
    source = kit.read_text(encoding="utf-8")
    clean_begin = '    else if (tokens.equals(0, "collabora-cleanbaseline"))\n'
    clean_end = '    else if (tokens.equals(0, "collabora-savebarrier"))\n'
    if source.count(clean_begin) != 1:
        raise RuntimeError("Expected one mobile baseline Kit command")
    start = source.index(clean_begin)
    finish = source.index(clean_end, start)
    desired = kit_clean_new.removesuffix(clean_end)
    if source[start:finish] != desired:
        kit.write_text(source[:start] + desired + source[finish:], encoding="utf-8")

    kit_decl_old = '#include <COKit/COKit.hxx>\n'
    kit_decl_new = '''#include <COKit/COKit.hxx>

#if MOBILEAPP
extern "C" bool collaboraMobileResetModified(COKitDocument* document);
#endif
'''
    replace_once(kit, kit_decl_old, kit_decl_new, 'extern "C" bool collaboraMobileResetModified')

    kit_mobile_old = '#include <COKit/COKit.hxx>\n\n#if MOBILEAPP\n'
    kit_mobile_new = '#include <COKit/COKit.hxx>\n#ifdef IOS\n#include <common/MobileApp.hpp>\n#endif\n\n#if MOBILEAPP\n'
    replace_once(kit, kit_mobile_old, kit_mobile_new, '#include <common/MobileApp.hpp>')

    mobile = root / "common" / "MobileApp.hpp"
    mobile_old = '    CODocument *coDocument;\n'
    mobile_new = '    CODocument *coDocument;\n    std::string collaboraBaselineToken; // CE_NATIVE_BASELINE\n'
    replace_once(mobile, mobile_old, mobile_new, 'collaboraBaselineToken; // CE_NATIVE_BASELINE')
    mobile_methods_old = '    static void deallocate(unsigned docId);\n'
    mobile_methods_new = '''#ifdef IOS
    static void setBaselineToken(unsigned docId, const std::string& token);
    static bool consumeBaselineToken(unsigned docId, const std::string& token);
    static void clearBaselineToken(unsigned docId);
#endif
    static void deallocate(unsigned docId);
'''
    replace_once(mobile, mobile_methods_old, mobile_methods_new, 'static bool consumeBaselineToken(')

    mobile_cpp = root / "common" / "MobileApp.cpp"
    mobile_cpp_old = 'void DocumentData::deallocate(unsigned docId)\n'
    mobile_cpp_new = '''#ifdef IOS
void DocumentData::setBaselineToken(unsigned docId, const std::string& token)
{
    const std::lock_guard<std::mutex> lock(idToDocDataMapMutex);
    const auto it = idToDocDataMap.find(docId);
    if (it != idToDocDataMap.end())
        it->second->collaboraBaselineToken = token;
}

bool DocumentData::consumeBaselineToken(unsigned docId, const std::string& token)
{
    const std::lock_guard<std::mutex> lock(idToDocDataMapMutex);
    const auto it = idToDocDataMap.find(docId);
    if (it == idToDocDataMap.end() || it->second->collaboraBaselineToken != token)
        return false;
    it->second->collaboraBaselineToken.clear();
    return true;
}

void DocumentData::clearBaselineToken(unsigned docId)
{
    const std::lock_guard<std::mutex> lock(idToDocDataMapMutex);
    const auto it = idToDocDataMap.find(docId);
    if (it != idToDocDataMap.end())
        it->second->collaboraBaselineToken.clear();
}
#endif

void DocumentData::deallocate(unsigned docId)
'''
    replace_once(mobile_cpp, mobile_cpp_old, mobile_cpp_new, 'bool DocumentData::consumeBaselineToken(')
    source = mobile_cpp.read_text(encoding="utf-8")
    methods_block = mobile_cpp_new.removesuffix(mobile_cpp_old)
    if methods_block + methods_block in source:
        source = source.replace(methods_block + methods_block, methods_block, 1)
        mobile_cpp.write_text(source, encoding="utf-8")
    if source.count('bool DocumentData::consumeBaselineToken(') != 1:
        raise RuntimeError("Expected exactly one baseline token implementation")
    deallocate_old = '''void DocumentData::deallocate(unsigned docId)
{
    if (idToDocDataMap.find(docId) == idToDocDataMap.end())
    {
        // FIXME: Something is wrong, whatever.
        return;
    }
    // Does get() really need to called during the destructor?
    get(docId);
    auto p = idToDocDataMap.find(docId);
    delete p->second;
    idToDocDataMap.erase(docId);
}
'''
    deallocate_new = '''void DocumentData::deallocate(unsigned docId)
{
    const std::lock_guard<std::mutex> lock(idToDocDataMapMutex);
    const auto it = idToDocDataMap.find(docId);
    if (it == idToDocDataMap.end())
        return;
    delete it->second;
    idToDocDataMap.erase(it);
}
'''
    if deallocate_old in source:
        mobile_cpp.write_text(source.replace(deallocate_old, deallocate_new, 1), encoding="utf-8")
    elif deallocate_new not in source:
        raise RuntimeError("Unexpected DocumentData::deallocate implementation")

    kit_header = root / "kit" / "ChildSession.hpp"
    kit_header_old = '    bool _isDocLoaded;\n'
    kit_header_new = '''    bool _isDocLoaded;
#if MOBILEAPP
    // A session can establish a clean baseline only once, before UI readiness.
    bool _collaboraBaselineDone = false;
#endif
'''
    replace_once(kit_header, kit_header_old, kit_header_new, '_collaboraBaselineDone = false;')

    lok = root / "engine" / "desktop" / "source" / "lib" / "init.cxx"
    lok_old = '/// Returns only the number of the undo or redo elements\n'
    lok_new = '''#ifdef IOS
// Kit calls this once after its ordered review/view setup. This is deliberately
// outside getCommandValues, so a browser commandvalues frame cannot reset dirty.
extern "C" bool collaboraMobileResetModified(COKitDocument* document)
{
    if (!document)
        return false;
    SolarMutexGuard guard;
    try
    {
        COKitDocumentImpl* pDocument = static_cast<COKitDocumentImpl*>(document);
        uno::Reference<css::util::XModifiable> xModifiable(pDocument->mxComponent,
                                                            uno::UNO_QUERY);
        if (!xModifiable.is())
            return false;
        xModifiable->setModified(false);
        return !xModifiable->isModified();
    }
    catch (const uno::Exception&)
    {
        return false;
    }
}
#endif

/// Returns only the number of the undo or redo elements
'''
    replace_once(lok, lok_old, lok_new, 'extern "C" bool collaboraMobileResetModified(COKitDocument* document)')
    source = lok.read_text(encoding="utf-8")
    begin = '#if MOBILEAPP\n// Kit calls this once after its ordered review/view setup.'
    end = '/// Returns only the number of the undo or redo elements\n'
    desired = lok_new.removesuffix(end)
    if begin in source:
        start = source.index(begin)
        finish = source.index(end, start)
        lok.write_text(source[:start] + desired + source[finish:], encoding="utf-8")
    elif desired not in source:
        raise RuntimeError("Expected one mobile baseline implementation")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("online_root", type=Path)
    arguments = parser.parse_args()
    patch(arguments.online_root.resolve())
