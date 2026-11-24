"""Generate scoped Web Inspector expressions for the isolated acceptance host.

Editor insertion uses WebKit's contenteditable input path, not a UNO command.
The caller must first put the document caret at the beginning through the editor
and must inspect the returned input-event evidence and the saved DOCX.
"""
import argparse
import json
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--out', required=True, type=Path)
sub = parser.add_subparsers(dest='action', required=True)
host = sub.add_parser('open')
host.add_argument('--document', required=True)
host.add_argument('--author', required=True)
host.add_argument('--resources', required=True)
sub.add_parser('insert-timestamp')
save = sub.add_parser('click')
save.add_argument('--selector', required=True)
args = parser.parse_args()
if args.action == 'open':
    values = json.dumps([args.resources, args.document, args.author], ensure_ascii=False)
    expression = '''(() => {
      const values = %s;
      const fields = Array.from(document.querySelectorAll('input'));
      const button = Array.from(document.querySelectorAll('uni-button,button'));
      if (fields.length !== 3 || button.length !== 1 || button[0].disabled) throw Error('unexpected acceptance host layout');
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      fields.forEach((field, index) => { setter.call(field, values[index]); field.dispatchEvent(new Event('input', {bubbles:true})); });
      button[0].click();
      return {clicked: true, mode: 'edit (host default)', fieldCount: fields.length};
    })()''' % values
elif args.action == 'insert-timestamp':
    expression = '''(() => {
      const target = document.querySelector('#clipboard-area[contenteditable="true"]');
      const selection = window.getSelection();
      if (!target || document.activeElement !== target || !selection || !selection.isCollapsed || !selection.anchorNode || !target.contains(selection.anchorNode))
        throw Error('editor input is not focused with a collapsed caret');
      const d = new Date(), pad = n => String(n).padStart(2, '0');
      const text = `${d.getFullYear()}-${pad(d.getMonth()+1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())} `;
      const events = [];
      const observe = e => events.push({type:e.type, inputType:e.inputType, data:e.data, isTrusted:e.isTrusted});
      target.addEventListener('beforeinput', observe); target.addEventListener('input', observe);
      let accepted;
      try { accepted = document.execCommand('insertText', false, text); }
      finally { target.removeEventListener('beforeinput', observe); target.removeEventListener('input', observe); }
      if (!accepted || !events.some(e => e.type === 'input')) throw Error('editor input event was not observed');
      return {timestamp:text, accepted, events};
    })()'''
else:
    selector = json.dumps(args.selector, ensure_ascii=False)
    expression = '''(() => {
      const matches = document.querySelectorAll(%s);
      if (matches.length !== 1) throw Error('selector must identify exactly one observed control');
      const control = matches[0];
      if (control.disabled || control.getAttribute('aria-disabled') === 'true') throw Error('control disabled');
      control.click();
      return {clicked:true, tag:control.tagName, label:control.getAttribute('aria-label') || control.textContent.trim()};
    })()''' % selector
args.out.write_text(expression, encoding='utf-8')
