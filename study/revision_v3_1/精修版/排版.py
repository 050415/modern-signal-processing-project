"""Build 精修版 Word report and PDF using the original CQU template and figure assets."""
from pathlib import Path
import re
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "python_repro"))

import build_report_v3_1 as b
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Pt

base_set_omml = b.set_omml_font_size
original_eq = b.add_display_equation
original_cover = b.format_cover_page


def cover(doc, title):
    original_cover(doc, title.replace("的微多普勒", "的\n微多普勒", 1))


def math_format(om, sz):
    display = getattr(math_format, "display", False)
    sz = 30 if display else (24 if sz == 22 else sz)
    base_set_omml(om, sz)
    for r in om.iter(qn("m:r")):
        t = r.findtext(qn("m:t")) or ""
        if not re.fullmatch(r"[a-zA-Z0-9α-ωΑ-Ω]+", t):
            continue
        m = r.find(qn("m:rPr"))
        if m is None:
            m = OxmlElement("m:rPr")
            r.insert(0, m)
        if m.find(qn("m:scr")) is not None:
            continue
        st = m.find(qn("m:sty"))
        sty = st.get(qn("m:val")) if st is not None else "i"
        if st is not None:
            m.remove(st)
        if m.find(qn("m:nor")) is None:
            m.insert(0, OxmlElement("m:nor"))
        p = r.find(qn("w:rPr"))
        for k in ("rFonts", "b", "i"):
            for el in p.findall(qn("w:" + k)):
                p.remove(el)
        font = OxmlElement("w:rFonts")
        for k in ("ascii", "hAnsi", "cs"):
            font.set(qn("w:" + k), "Times New Roman")
        p.insert(0, font)
        p.insert(1, b.tag("w:b", val=int(sty in ("b", "bi") or (display and t.isdigit()))))
        p.insert(2, b.tag("w:i", val=int(sty in ("i", "bi") and t.isalpha() and len(t) == 1)))


def equation(doc, lines, idx, eqmap):
    math_format.display = True
    try:
        original_eq(doc, lines, idx, eqmap)
    finally:
        math_format.display = False
    for p in doc.paragraphs[-len(lines) :]:
        p.paragraph_format.line_spacing = 1.05
        for r in p.runs:
            r.font.size = Pt(15 if not r.text.strip() else 11.5)


b.format_cover_page = cover
b.add_display_equation = equation
b.set_omml_font_size = math_format

b.DEFAULT_MANUSCRIPT = here / "源稿.txt"
b.DEFAULT_OUT_DOCX = here / "现代信号处理课程设计报告.docx"
b.DEFAULT_OUT_PDF = here / "现代信号处理课程设计报告.pdf"
b.DEFAULT_RENDER_DIR = here / "verify_pages"

if __name__ == "__main__":
    if "--render" not in sys.argv and "--no-render" not in sys.argv:
        sys.argv.append("--no-render")
    b.main()
