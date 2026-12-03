"""把使用手冊、開發報告從 Markdown 轉成 PDF（階段 15）。

需要（Ubuntu）：sudo apt install -y weasyprint python3-markdown
執行：python3 -I tool/docs/make_pdf.py

- docs/使用手冊.md → docs/使用手冊.pdf
- docs/開發報告.md → docs/開發報告.pdf

字型用系統的 Noto Sans CJK TC；圖片路徑以 docs/ 為準。
目錄裡的連結（例如 #1-安裝與更新）用和 GitHub 一樣的規則產生錨點，
所以同一份 Markdown 在 GitHub 上看、轉成 PDF 點目錄都能跳。
"""
import os
import re
import sys

import markdown
from weasyprint import HTML

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOCS = os.path.join(ROOT, 'docs')
VERSION = re.search(r"appVersion = '([^']+)'",
                    open(os.path.join(ROOT, 'lib', 'core', 'app_info.dart'), encoding='utf-8').read()).group(1)

CSS = """
@page {
  size: A4; margin: 18mm 16mm 20mm;
  @bottom-center { content: "%(title)s　" counter(page) " / " counter(pages); font-family: "Noto Sans CJK TC", sans-serif; font-size: 8.5pt; color: #888; }
}
body { font-family: "Noto Sans CJK TC", sans-serif; font-size: 10.5pt; line-height: 1.7; color: #1b1b1b; }
h1 { color: #00695c; font-size: 22pt; border-bottom: 3px solid #00897b; padding-bottom: 6px; }
h2 { color: #00695c; font-size: 15pt; margin-top: 1.6em; border-bottom: 1px solid #b2dfdb; padding-bottom: 3px;
     page-break-after: avoid; }
h3 { font-size: 12pt; margin-top: 1.2em; page-break-after: avoid; }
h1 + blockquote { color: #555; }
blockquote { margin: 0.8em 0; padding: 4px 14px; border-left: 4px solid #80cbc4; background: #f1f8f7; }
table { border-collapse: collapse; width: 100%%; margin: 0.8em 0; font-size: 9.5pt; page-break-inside: auto; }
tr { page-break-inside: avoid; }
th, td { border: 1px solid #cfd8dc; padding: 4px 7px; vertical-align: top; }
th { background: #e0f2f1; }
code { font-family: "Noto Sans Mono CJK TC", monospace; font-size: 9pt; background: #f3f3f3; padding: 0 3px; border-radius: 3px; }
pre { background: #f6f8f8; border: 1px solid #e0e0e0; border-radius: 6px; padding: 8px 10px; white-space: pre-wrap;
      page-break-inside: avoid; }
pre code { background: none; padding: 0; font-size: 8.5pt; line-height: 1.45; }
img { max-width: 48%%; height: auto; border: 1px solid #ddd; border-radius: 8px; margin: 4px 6px 4px 0; }
a { color: #00796b; text-decoration: none; }
hr { border: none; border-top: 1px solid #ddd; margin: 1.4em 0; }
.cover { text-align: center; margin-top: 70mm; page-break-after: always; }
.cover img { width: 36mm; max-width: none; border: none; border-radius: 8mm; }
.cover h1 { border: none; font-size: 30pt; margin: 8mm 0 2mm; }
.cover p { color: #555; font-size: 12pt; }
"""


def slugify(value, separator='-'):
    """和 GitHub 一樣：小寫、去掉標點、空白換成 -。中文保留。"""
    value = re.sub(r'[^\w\- ]', '', value).strip().lower()
    return value.replace(' ', separator)


def build(name, subtitle):
    src = os.path.join(DOCS, f'{name}.md')
    text = open(src, encoding='utf-8').read()
    body = markdown.markdown(
        text,
        extensions=['tables', 'fenced_code', 'toc', 'sane_lists'],
        extension_configs={'toc': {'slugify': slugify}},
    )
    cover = (f'<div class="cover"><img src="images/app_icon.png">'
             f'<h1>上帳了 {name}</h1><p>{subtitle}</p><p>版本 {VERSION}</p></div>')
    html = (f'<!DOCTYPE html><html lang="zh-Hant"><head><meta charset="utf-8">'
            f'<style>{CSS % {"title": "上帳了 " + name}}</style></head>'
            f'<body>{cover}{body}</body></html>')
    out = os.path.join(DOCS, f'{name}.pdf')
    HTML(string=html, base_url=DOCS + os.sep).write_pdf(out)
    print(f'{out}（{os.path.getsize(out) // 1024} KB）')


if __name__ == '__main__':
    targets = sys.argv[1:] or ['使用手冊', '開發報告']
    subtitles = {'使用手冊': 'Android 離線記帳 App', '開發報告': '需求・架構・測試・發行'}
    for t in targets:
        build(t, subtitles.get(t, ''))
