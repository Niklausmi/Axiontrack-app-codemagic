#!/usr/bin/env python3
# tool/gen_readme_pdf.py — Renders README.md → Axion_Track_README.pdf
# using reportlab only (no pandoc/wkhtmltopdf needed). Offline, self-contained.
#
# Usage:  python tool/gen_readme_pdf.py [path/to/README.md] [out.pdf]
# The repo root is resolved upward from this script's location by default.
import os
import re
import sys

from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.platypus import (
    BaseDocTemplate, Frame, Paragraph, Spacer, PageTemplate,
    Preformatted, ListFlowable, ListItem, HRFlowable, Table, TableStyle,
)

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, os.pardir))
SRC = os.path.join(REPO, "README.md")
OUT = os.path.join(REPO, "Axion_Track_README.pdf")

ACCENT = colors.HexColor(0x2563Eb)
DARK = colors.HexColor(0x0F172A)
CODE_BG = colors.HexColor(0xF1F5F9)
MUTED = colors.HexColor(0x64748B)


def styles():
    ss = getSampleStyleSheet()
    s = {
        "h1": ParagraphStyle("h1", parent=ss["Title"], fontName="Helvetica-Bold",
                             fontSize=24, leading=28, textColor=DARK, spaceAfter=2),
        "h2": ParagraphStyle("h2", parent=ss["Heading2"], fontName="Helvetica-Bold",
                             fontSize=15, leading=18, textColor=ACCENT, spaceBefore=10, spaceAfter=4),
        "h3": ParagraphStyle("h3", parent=ss["Heading3"], fontName="Helvetica-Bold",
                             fontSize=12, leading=15, textColor=DARK, spaceBefore=8, spaceAfter=2),
        "body": ParagraphStyle("body", parent=ss["BodyText"], fontName="Helvetica",
                               fontSize=10, leading=15, textColor=DARK, spaceAfter=6),
        "code": ParagraphStyle("code", parent=ss["BodyText"], fontName="Courier-Bold",
                               fontSize=9, leading=12, textColor=ACCENT, spaceAfter=6),
        "li": ParagraphStyle("li", parent=ss["BodyText"], fontName="Helvetica",
                             fontSize=10, leading=15, textColor=DARK, spaceAfter=2),
    }
    return s


def esc(text):
    """Escape reportlab inline markup, then re-apply our own markers."""
    text = (text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;"))
    # backticks → inline code
    text = re.sub(r"`([^`]+)`", r"<font face='Courier-Bold' color='%s'>\1</font>" %
                  ACCENT.hexval().upper(), text)
    # **bold**
    text = re.sub(r"\*\*([^*]+)\*\*", lambda m: "<b>%s</b>" % m.group(1), text)
    # [label](url) → link
    text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)",
                  lambda m: '<link href="%s" color="%s"><u>%s</u></link>' % (m.group(2), ACCENT.hexval().upper(), m.group(1)), text)
    return text


def block(items, src, s):
    lines = src.split("\n")
    i = 0
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        # fenced code
        if line.strip().startswith("```"):
            buf = []
            i += 1
            while i < len(lines) and not lines[i].strip().startswith("```"):
                buf.append(lines[i]); i += 1
            items.append(Preformatted("\n".join(buf), styles()["code"],
                                      style=ParagraphStyle("c", parent=styles()["code"],
                                                           fontName="Courier", leading=12, textColor=DARK,
                                                           backColor=CODE_BG, borderPadding=6, spaceBefore=4, spaceAfter=8)))
            i += 1
            continue
        # heading
        m = re.match(r"^(#{1,3})\s+(.*)$", line)
        if m:
            lvl = len(m.group(1))
            key = "h1" if lvl == 1 else ("h2" if lvl == 2 else "h3")
            items.append(Paragraph(esc(m.group(2)), s[key]))
            if lvl == 1:
                items.append(HRFlowable(width="100%", thickness=1.2, color=ACCENT, spaceBefore=4, spaceAfter=8))
            i += 1
            continue
        # divider
        if re.match(r"^\s*-{3,}\s*$", line):
            items.append(HRFlowable(width="100%", thickness=0.6, color=MUTED, spaceBefore=2, spaceAfter=6))
            i += 1
            continue
        # bullet list (+ contiguous following lines)
        if line.lstrip().startswith(("- ", "+ ", "* ")):
            list_items = []
            while i < len(lines):
                ln = lines[i]
                if not ln.lstrip().startswith(("- ", "+ ", "* ")):
                    break
                list_items.append(Paragraph(esc(ln.lstrip()[2:].strip()), s["li"]))
                i += 1
            items.append(ListFlowable(list_items, bulletType="bullet",
                                      bulletFontSize=9, leftIndent=8, bulletBlend=0.9))
            items.append(Spacer(1, 3))
            continue
        # numbered list
        if re.match(r"^\s*\d+[.)]\s+", line):
            list_items = []
            while i < len(lines):
                ln = lines[i]
                m = re.match(r"^\s*\d+[.)]\s+(.*)$", ln)
                if not m:
                    break
                list_items.append(Paragraph(esc(m.group(1)), s["li"]))
                i += 1
            items.append(ListFlowable(list_items, bulletType="1", bulletFormat=None,
                                      start=1, leftIndent=8))
            items.append(Spacer(1, 3))
            continue
        # heading-less paragraph: gather until blank/heading/list/code
        buf = []
        while i < len(lines) and lines[i].strip() and \
                not lines[i].lstrip().startswith(("- ", "+ ", "* ")) and \
                not re.match(r"^\s*\d+[.)]\s+", lines[i]) and \
                not lines[i].strip().startswith("```") and \
                not re.match(r"^(#{1,3})\s+", lines[i]) and \
                not re.match(r"^\s*-{3,}\s*$", lines[i]):
            buf.append(lines[i]); i += 1
        if buf:
            if "".join(buf).strip():
                items.append(Paragraph(esc("\n".join(buf)), s["body"]))
        # safety for lone trailing markers
        i += 1


def main():
    src_file = SRC
    out_file = OUT
    if len(sys.argv) >= 3:
        src_file, out_file = sys.argv[1], sys.argv[2]
    elif len(sys.argv) == 2:
        src_file = sys.argv[1]

    src = open(src_file, encoding="utf-8").read()

    doc = BaseDocTemplate(out_file, pagesize=A4,
                          leftMargin=18 * mm, rightMargin=18 * mm,
                          topMargin=16 * mm, bottomMargin=16 * mm,
                          title="Axion Track — README", author="Axion Track")

    def footer(canvas, doc_):
        canvas.saveState()
        canvas.setFont("Helvetica", 8)
        canvas.setFillColor(MUTED)
        canvas.drawString(18 * mm, 10 * mm, "Axion Track — GPSS fleet management mobile app")
        canvas.drawRightString(A4[0] - 18 * mm, 10 * mm, "Page %d" % doc.page)
        canvas.restoreState()

    frame = Frame(doc.leftMargin, doc.bottomMargin, doc.width, doc.height, id="f")
    doc.addPageTemplates([PageTemplate(id="a", frames=[frame], onPage=footer)])

    items = []
    block(items, src, styles())
    doc.build(items)
    print("Wrote %s (%d bytes)" % (out_file, os.path.getsize(out_file)))


if __name__ == "__main__":
    main()
