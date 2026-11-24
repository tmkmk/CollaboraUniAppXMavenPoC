"""Create an isolated, nonpersonal DOCX for device acceptance."""
from pathlib import Path
import argparse
import hashlib
from docx import Document
from docx.shared import RGBColor
from docx.oxml.ns import qn

parser = argparse.ArgumentParser()
parser.add_argument('output', type=Path)
args = parser.parse_args()
if args.output.exists():
    raise SystemExit('Output already exists')
args.output.parent.mkdir(parents=True, exist_ok=True)
doc = Document()
title = doc.styles['Title']
title.font.color.rgb = RGBColor(0, 0, 0)
title.font.underline = False
properties = title.element.get_or_add_pPr()
border = properties.find(qn('w:pBdr'))
if border is not None:
    properties.remove(border)
doc.add_paragraph('Collabora iOS acceptance', 'Title')
doc.add_paragraph('这是用于 iOS 文档编辑和保存验收的测试正文，不包含个人信息。')
doc.add_paragraph('请在文档开头输入秒级时间戳，再保存副本并检查内容。')
doc.save(args.output)
print('SHA256', hashlib.sha256(args.output.read_bytes()).hexdigest())
print('PATH', args.output)
