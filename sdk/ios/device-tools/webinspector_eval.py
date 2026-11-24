"""Connect to one explicitly selected inspectable iOS application page.

Requires pymobiledevice3 11.59.0 and Web Inspector enabled on the device.
The expression is supplied as a UTF-8 file; callers must use the editor's own
input path and verify the saved document independently.
"""
import argparse
import asyncio
import json
from pathlib import Path

from pymobiledevice3.cli.webinspector import webinspector_service
from pymobiledevice3.lockdown import create_using_usbmux


async def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--udid', required=True)
    parser.add_argument('--bundle-id', required=True)
    parser.add_argument('--page-id', type=int)
    parser.add_argument('--expression-file', type=Path)
    args = parser.parse_args()
    if bool(args.expression_file) != (args.page_id is not None):
        parser.error('--page-id and --expression-file must be supplied together')

    lockdown = await create_using_usbmux(serial=args.udid, autopair=False)
    try:
        async with webinspector_service(lockdown) as inspector:
            pages = await inspector.get_open_application_pages(timeout=3)
            pages = [p for p in pages if p.application.bundle == args.bundle_id]
            if args.page_id is None:
                print(json.dumps([{'id': p.page.id_, 'type': p.page.type_.value,
                                   'title': p.page.web_title, 'url': p.page.web_url}
                                  for p in pages], ensure_ascii=False))
                return
            pages = [p for p in pages if p.page.id_ == args.page_id]
            if len(pages) != 1:
                raise RuntimeError('Expected exactly one matching app page; found %d' % len(pages))
            page = pages[0]
            session = await inspector.inspector_session(page.application, page.page)
            await session.runtime_enable()
            expression = args.expression_file.read_text(encoding='utf-8')
            result = await session.runtime_evaluate(expression, return_by_value=True)
            print(json.dumps(result, ensure_ascii=False, default=str))
    finally:
        await lockdown.close()


if __name__ == '__main__':
    asyncio.run(main())
