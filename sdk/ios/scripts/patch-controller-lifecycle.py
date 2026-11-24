#!/usr/bin/env python3
"""Notify the embedded subclass when UIDocument open fails or the socket pipe exists.

Apply to an isolated Online source tree after patch-embedded-host.py. Idempotent.
"""

import argparse
from pathlib import Path


def patch(root: Path) -> None:
    path = root / "ios" / "Mobile" / "DocumentViewController.mm"
    content = path.read_text(encoding="utf-8")
    open_old = "            // Make sure to handle the failed import appropriately, e.g., by presenting an error message to the user."
    open_new = """            // CE_EMBEDDED_OPEN_FAILURE: let the embedded subclass terminate this session.
            if ([self respondsToSelector:@selector(collaboraDocumentOpenFailed)])
                ((void (*)(id, SEL))objc_msgSend)(self, @selector(collaboraDocumentOpenFailed));"""
    pipe_old = "            fakeSocketPipe2(closeNotificationPipeForForwardingThread);"
    pipe_new = """            fakeSocketPipe2(closeNotificationPipeForForwardingThread);
            // CE_EMBEDDED_PIPE_READY: bye may close this pipe only after creation.
            if ([self respondsToSelector:@selector(collaboraForwardingPipeReady)])
                ((void (*)(id, SEL))objc_msgSend)(self, @selector(collaboraForwardingPipeReady));"""
    hello_old = """        if ([message.body isEqualToString:@"HULLO"]) {
            // Now we know that the JS has started completely"""
    hello_new = """        if ([message.body isEqualToString:@"HULLO"]) {
            // CE_EMBEDDED_LATE_HULLO: a timed-out session may already have
            // closed fakeClientFd; never reconnect it or hit the upstream assert.
            if ([self respondsToSelector:@selector(collaboraSessionClosing)] &&
                ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(collaboraSessionClosing)))
                return;
            // Now we know that the JS has started completely"""
    if "CE_EMBEDDED_OPEN_FAILURE" not in content:
        if content.count(open_old) != 1:
            raise RuntimeError("Unexpected UIDocument open failure location")
        content = content.replace(open_old, open_new, 1)
    if "CE_EMBEDDED_PIPE_READY" not in content:
        if content.count(pipe_old) != 1:
            raise RuntimeError("Unexpected forwarding pipe location")
        content = content.replace(pipe_old, pipe_new, 1)
    if "CE_EMBEDDED_LATE_HULLO" not in content:
        if content.count(hello_old) != 1:
            raise RuntimeError("Unexpected HULLO socket connection location")
        content = content.replace(hello_old, hello_new, 1)
    path.write_text(content, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("online_root", type=Path)
    patch(parser.parse_args().online_root.resolve())
