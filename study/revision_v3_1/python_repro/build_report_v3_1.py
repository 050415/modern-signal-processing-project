"""Build the formal Chinese course design Word report & verification PDF (v3).

Portable relative-path upgrade of `build_report_v2.py` targeting `study/revision_v3/`:
- Zero hardcoded machine-specific absolute paths (uses `Path(__file__).resolve()`).
- v3 defaults:
  - Manuscript : `study/revision_v3/manuscript_revision_v3.txt`
  - MATLAB Figs: `study/revision_v3/MATLAB_仿真程序/figures`
  - Output DOCX: `study/revision_v3/现代信号处理课程设计报告_最终修订版.docx`
  - Output PDF : `study/revision_v3/现代信号处理课程设计报告_最终修订版.pdf`
  - Page PNGs  : `study/revision_v3/dev_logs/verify_pages`
- Crisp explicit column widths for ALL v3 tables (exact 146.4 mm text width):
  - Single-page Team Division table (`@T`)
  - Simplified 64-pt full spectrum comparison table (`表 6`, 5 or 6 cols)
  - New ESPRIT controlled-variable factorial table (6 cols: 算法形式, 矩阵维数 $M$,
    前后向平均, 成功帧数, 分辨成功率, 2 Hz 严格达标率)
  - New 128-pt dual-metric APES/MVDR/Root-MUSIC/OMP table (6 cols: 估计方法,
    分辨成功率 (<5.5 Hz), 严格达标率 (<2 Hz), 中位频误 (Hz), 原生幅误, LS 重拟合幅误)
  - Ablation table, Classification table, and 1 000-frame confirmation table.
- Preserves all v2 typography & layout fixes:
  - Cover aligned borderless 2-col table; zero header on Cover/Division/TOC
  - Pure-numeric col-0 auto-centering; `== ` multi-line display equations
  - NBSP & non-breaking-hyphen typography guard outside `$...$` math
  - `!BG:<file> <title> || <source>` attribution lines with `keep_with_next=True`
  - CQU template References (10.5 pt, 20 pt fixed line spacing, 21 pt hanging indent,
    `keep_together=True`)
  - PDF layout audit flagging almost-blank trailing pages (< 6 body lines).
"""

from __future__ import annotations

import argparse
import io
import re
import shutil
import subprocess
import sys
import zipfile
from copy import deepcopy
from pathlib import Path

import docx
import pymupdf
from docx.enum.section import WD_SECTION
from docx.enum.style import WD_STYLE_TYPE
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT as VA
from docx.enum.table import WD_ROW_HEIGHT_RULE
from docx.enum.table import WD_TABLE_ALIGNMENT as TAl
from docx.enum.text import WD_ALIGN_PARAGRAPH as Al
from docx.enum.text import WD_TAB_ALIGNMENT as Ta
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Mm, Pt, RGBColor
from lxml import etree as ET
from PIL import Image

THIS_DIR = Path(__file__).resolve().parent
REVISION_DIR = THIS_DIR.parent
STUDY_DIR = REVISION_DIR.parent
REPO_ROOT = STUDY_DIR.parent
SWARM_DIR = STUDY_DIR / "swarm_work"

DEFAULT_TEMPLATE = REPO_ROOT / "现代信号处理课程报告模板.docx"
DEFAULT_MANUSCRIPT = REVISION_DIR / "manuscript_revision_v3_1.txt"
DEFAULT_BG_DIR = SWARM_DIR / "bg_images"
DEFAULT_MAT_DIR = REVISION_DIR / "正式提交" / "MATLAB_仿真程序" / "figures"
DEFAULT_OUT_DOCX = REVISION_DIR / "正式提交" / "现代信号处理课程设计报告.docx"
DEFAULT_OUT_PDF = REVISION_DIR / "正式提交" / "现代信号处理课程设计报告.pdf"
DEFAULT_RENDER_DIR = REVISION_DIR / "dev_logs" / "verify_pages"

TEXT_WIDTH_MM = 146.4  # A4 (210mm) - 2 * 31.8mm margins


def find_pandoc() -> str:
    p = shutil.which("pandoc")
    if p:
        return p
    try:
        import pypandoc

        return pypandoc.get_pandoc_path()
    except Exception as exc:
        raise RuntimeError(
            "pandoc not found; run via `uv run --with-requirements requirements_v3.txt ...`"
        ) from exc


def tag(tname: str, **attrs) -> OxmlElement:
    el = OxmlElement(tname)
    for k, v in attrs.items():
        if ":" in k:
            el.set(qn(k), str(v))
        else:
            el.set(qn("w:" + k), str(v))
    return el


def set_run_font(
    r,
    size: float = 12,
    bold: bool = False,
    cn: str = "宋体",
    col: str = "131619",
    west: str = "Times New Roman",
    italic: bool = False,
):
    r.font.name = west
    r.font.size = Pt(size)
    r.font.bold = bold
    r.font.italic = italic
    r.font.color.rgb = RGBColor.from_string(col)
    rPr = r._element.get_or_add_rPr()
    rFonts = rPr.find(qn("w:rFonts"))
    if rFonts is None:
        rFonts = OxmlElement("w:rFonts")
        rPr.insert(0, rFonts)
    rFonts.set(qn("w:ascii"), west)
    rFonts.set(qn("w:hAnsi"), west)
    rFonts.set(qn("w:cs"), west)
    rFonts.set(qn("w:eastAsia"), cn)
    return r


def fmt_para(
    p,
    lh: float | None = 20,
    al=Al.JUSTIFY,
    first: float = 0,
    pre: float = 0,
    post: float = 0,
    keep: bool = False,
    keep_together: bool = False,
):
    pf = p.paragraph_format
    if lh is not None:
        pf.line_spacing = Pt(lh)
    pf.alignment = al
    pf.first_line_indent = Pt(first)
    pf.space_before = Pt(pre)
    pf.space_after = Pt(post)
    pf.widow_control = False
    pf.keep_with_next = keep
    pf.keep_together = keep_together
    pPr = p._p.get_or_add_pPr()
    for old in pPr.findall(qn("w:snapToGrid")):
        pPr.remove(old)
    pPr.append(tag("w:snapToGrid", val="0"))
    return p


def add_bottom_border(p, color: str = "4B5966", sz: int = 6, space: int = 4):
    pPr = p._p.get_or_add_pPr()
    for old in pPr.findall(qn("w:pBdr")):
        pPr.remove(old)
    pBdr = OxmlElement("w:pBdr")
    pBdr.append(tag("w:bottom", val="single", sz=sz, space=space, color=color))
    pPr.append(pBdr)


def apply_typography_guard(text: str) -> str:
    """Protect thousand separators, number+unit pairs, cross-refs, and numeric ranges.

    Operates strictly outside `$...$` math spans so LaTeX is never altered.
    """
    parts = re.split(r"(\$[^$\n]+\$)", text)
    out: list[str] = []
    for part in parts:
        if not part:
            continue
        if part.startswith("$") and part.endswith("$"):
            out.append(part)
            continue
        s = part
        # 1. Thousand separators: 1 000 -> 1\u00A0000, 1 024 -> 1\u00A0024, 4 096 -> 4\u00A0096
        s = re.sub(r"(?<=\d) (?=\d{3}(?!\d))", "\u00A0", s)
        # 2. Number + ASCII unit pairs (e.g., 15 dB, 11 Hz, 64 ms, 1 kHz)
        s = re.sub(
            r"(\d)\s+(dB/Hz|kHz|MHz|GHz|Hz|dB|ms|μs|us|mm|cm|km|pp)\b",
            "\\1\u00A0\\2",
            s,
        )
        # 3. Number + CJK unit pairs (e.g., 64 点, 500 帧, 4 级, 6 人)
        s = re.sub(
            r"(\d)\s+(点|帧|级|阶|倍|组|人|次|个|版|项|条|篇|幅|张|维|路)",
            "\\1\u00A0\\2",
            s,
        )
        # 4. Cross-references: 图 8, 表 2, 式 3, 第 4 章, 第 3 节
        s = re.sub(r"(图|表|式)\s+(\d+)", "\\1\u00A0\\2", s)
        s = re.sub(r"(图|表|式)\s+(\(\d+\))", "\\1\u00A0\\2", s)
        s = re.sub(r"第\s+(\d+)\s+(章|节)", "第\u00A0\\1\u00A0\\2", s)
        # 5. Numeric hyphen ranges: 984-995 -> 984\u2011995, 413-432 -> 413\u2011432, 3-4 -> 3\u20114
        s = re.sub(r"(?<=\d)-(?=\d)", "\u2011", s)
        out.append(s)
    return "".join(out)


def add_page_number_field(p, size: float = 10.0, col: str = "303840"):
    """Insert a proper Word PAGE complex field with explicit Times New Roman formatting."""
    r_begin = p.add_run()
    set_run_font(r_begin, size=size, cn="宋体", col=col)
    r_begin._r.append(tag("w:fldChar", fldCharType="begin"))

    r_instr = p.add_run()
    set_run_font(r_instr, size=size, cn="宋体", col=col)
    instr = OxmlElement("w:instrText")
    instr.set("{http://www.w3.org/XML/1998/namespace}space", "preserve")
    instr.text = " PAGE "
    r_instr._r.append(instr)

    r_sep = p.add_run()
    set_run_font(r_sep, size=size, cn="宋体", col=col)
    r_sep._r.append(tag("w:fldChar", fldCharType="separate"))

    r_val = p.add_run("1")
    set_run_font(r_val, size=size, cn="宋体", col=col)

    r_end = p.add_run()
    set_run_font(r_end, size=size, cn="宋体", col=col)
    r_end._r.append(tag("w:fldChar", fldCharType="end"))


def add_toc_field(p):
    """Insert a real Word TOC field covering Heading 1 and Heading 2."""
    r_begin = p.add_run()
    set_run_font(r_begin, size=11, cn="宋体", col="131619")
    fld_begin = tag("w:fldChar", fldCharType="begin")
    fld_begin.set(qn("w:dirty"), "true")
    r_begin._r.append(fld_begin)

    r_instr = p.add_run()
    set_run_font(r_instr, size=11, cn="宋体", col="131619")
    instr = OxmlElement("w:instrText")
    instr.set("{http://www.w3.org/XML/1998/namespace}space", "preserve")
    instr.text = ' TOC \\o "1-2" \\h \\z \\u '
    r_instr._r.append(instr)

    r_sep = p.add_run()
    set_run_font(r_sep, size=11, cn="宋体", col="131619")
    r_sep._r.append(tag("w:fldChar", fldCharType="separate"))

    r_placeholder = p.add_run("（目录将在 Microsoft Word 中自动更新）")
    set_run_font(r_placeholder, size=11, cn="宋体", col="666666")

    r_end = p.add_run()
    set_run_font(r_end, size=11, cn="宋体", col="131619")
    r_end._r.append(tag("w:fldChar", fldCharType="end"))


def set_section_page_setup(sec):
    sec.page_width = Mm(210.0)
    sec.page_height = Mm(297.0)
    sec.left_margin = Mm(31.8)
    sec.right_margin = Mm(31.8)
    sec.top_margin = Mm(25.4)
    sec.bottom_margin = Mm(25.4)
    sec.header_distance = Mm(15.0)
    sec.footer_distance = Mm(17.5)
    sec.different_first_page_header_footer = False
    grid = sec._sectPr.find(qn("w:docGrid"))
    if grid is not None:
        sec._sectPr.remove(grid)


def clear_hf(area):
    area.is_linked_to_previous = False
    el = area._element
    for child in list(el):
        el.remove(child)
    return area.add_paragraph(style="Normal")


def set_pg_num_type(sec, fmt: str | None = None, start: int | None = None):
    sectPr = sec._sectPr
    for old in sectPr.findall(qn("w:pgNumType")):
        sectPr.remove(old)
    if fmt is not None or start is not None:
        pg = OxmlElement("w:pgNumType")
        if fmt is not None:
            pg.set(qn("w:fmt"), fmt)
        if start is not None:
            pg.set(qn("w:start"), str(start))
        sectPr.append(pg)


def configure_section_hf(
    sec,
    header_title: str | None = None,
    show_page_num: bool = True,
    num_fmt: str = "decimal",
    num_start: int | None = None,
):
    set_section_page_setup(sec)
    set_pg_num_type(sec, fmt=num_fmt if show_page_num else None, start=num_start)

    hp = clear_hf(sec.header)
    fp = clear_hf(sec.footer)
    clear_hf(sec.first_page_header)
    clear_hf(sec.first_page_footer)

    if header_title:
        fmt_para(hp, lh=14, al=Al.CENTER, pre=0, post=2)
        set_run_font(hp.add_run(header_title), size=9.5, bold=False, cn="宋体", col="45505B")
        add_bottom_border(hp, color="5A6673", sz=6, space=4)
    else:
        fmt_para(hp, lh=12, al=Al.CENTER, pre=0, post=0)

    if show_page_num:
        fmt_para(fp, lh=14, al=Al.CENTER, pre=0, post=0)
        add_page_number_field(fp, size=10.0, col="303840")
    else:
        fmt_para(fp, lh=12, al=Al.CENTER, pre=0, post=0)


def split_display_latex(expr: str) -> list[str]:
    """Split a single display equation containing top-level `\\\\` into clean lines."""
    if r"\\" not in expr or r"\begin{" in expr:
        return [expr.strip()]
    parts = [p.strip() for p in re.split(r"\\\\", expr) if p.strip()]
    return parts or [expr.strip()]


def collect_equation_pieces(raw: str) -> list[str]:
    """Extract all unique display-equation lines and inline math expressions."""
    display_pieces: list[str] = []
    for ln in raw.splitlines():
        s = ln.rstrip()
        if s.startswith("== "):
            display_pieces.extend(split_display_latex(s[3:].strip()))
        elif s.startswith("= "):
            display_pieces.extend(split_display_latex(s[2:].strip()))
    inline_eqs = re.findall(r"\$([^$\n]+)\$", raw)
    return list(dict.fromkeys(display_pieces + inline_eqs))


def compile_omml_equations(src: str) -> dict[str, ET._Element]:
    maths = collect_equation_pieces(src)
    if not maths:
        return {}
    display_set: set[str] = set()
    for ln in src.splitlines():
        s = ln.rstrip()
        if s.startswith("== "):
            display_set.update(split_display_latex(s[3:].strip()))
        elif s.startswith("= "):
            display_set.update(split_display_latex(s[2:].strip()))

    # Tighten \qquad -> \quad on wide display equations to prevent collision with (eq_idx)
    pandoc_maths = [
        m.replace(r"\qquad", r"\quad") if (m in display_set and len(m) > 80) else m
        for m in maths
    ]
    xml_in = "\n\n".join("$$" + m + "$$" for m in pandoc_maths)
    pandoc_bin = find_pandoc()
    proc = subprocess.run(
        [pandoc_bin, "-f", "markdown", "-t", "docx", "-o", "-"],
        input=xml_in.encode("utf-8"),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    z = ET.fromstring(zipfile.ZipFile(io.BytesIO(proc.stdout)).read("word/document.xml"))
    eq_nodes = list(z.iter(qn("m:oMath")))
    assert len(eq_nodes) == len(maths), (
        f"OMML equation count mismatch: pandoc produced {len(eq_nodes)}, expected {len(maths)}"
    )
    return dict(zip(maths, eq_nodes))


def set_omml_font_size(om: ET._Element, sz_half_pt: int):
    """Apply `w:sz` to every OMML math run in schema-compliant order (after `m:rPr`)."""
    for mr in om.iter(qn("m:r")):
        existing_rpr = mr.find(qn("w:rPr"))
        if existing_rpr is not None:
            for old_sz in existing_rpr.findall(qn("w:sz")):
                existing_rpr.remove(old_sz)
            for old_szcs in existing_rpr.findall(qn("w:szCs")):
                existing_rpr.remove(old_szcs)
            existing_rpr.append(tag("w:sz", val=sz_half_pt))
            existing_rpr.append(tag("w:szCs", val=sz_half_pt))
        else:
            prop = OxmlElement("w:rPr")
            prop.append(tag("w:sz", val=sz_half_pt))
            prop.append(tag("w:szCs", val=sz_half_pt))
            mrpr = mr.find(qn("m:rPr"))
            if mrpr is not None:
                idx = list(mr).index(mrpr) + 1
                mr.insert(idx, prop)
            else:
                mr.insert(0, prop)


def append_rich_text(
    p,
    s: str,
    eq_map: dict[str, ET._Element],
    size: float = 12,
    bold: bool = False,
    cn: str = "宋体",
    col: str = "131619",
    cite: bool = True,
    inline_math_sz: int = 22,
    guard_typography: bool = True,
):
    if guard_typography:
        s = apply_typography_guard(s)
    pattern = "(\\$[^$\\n]+\\$|\\[\\d+(?:[-\u2011,]\\d+)*\\])"
    for part in re.split(pattern, s):
        if not part:
            continue
        if part.startswith("$") and part.endswith("$"):
            key = part[1:-1]
            om = deepcopy(eq_map[key])
            set_omml_font_size(om, inline_math_sz)
            p._p.append(om)
        elif part.startswith("[") and part.endswith("]") and cite:
            r = set_run_font(
                p.add_run(part),
                size=max(9.0, size - 2.0),
                bold=False,
                cn=cn,
                col=col,
            )
            r.font.superscript = True
        else:
            set_run_font(p.add_run(part), size=size, bold=bold, cn=cn, col=col)
    return p


def visual_text_width(s: str) -> float:
    """Estimate relative visual width of a cell string for smart column sizing."""
    cleaned = re.sub(r"\$([^$]+)\$", lambda m: re.sub(r"\\[a-zA-Z]+", "X", m.group(1)), s)
    w = 0.0
    for ch in cleaned:
        w += 1.9 if ord(ch) > 127 else 1.0
    return max(w, 3.0)


def is_pure_numeric_col0(rows: list[list[str]]) -> bool:
    """Return True if all non-empty data rows in col 0 are pure numeric values/ranges."""
    data = [r[0].strip() for r in rows[1:] if r and r[0].strip()]
    if not data:
        return False
    return all(
        re.fullmatch("[−\\-+]?\\d[\\d\\s\u00A0.,/\\-−–—\u2011%]*", v) is not None
        for v in data
    )


def compute_column_widths(rows: list[list[str]], is_team_table: bool = False) -> list[float]:
    ncols = len(rows[0])
    if is_team_table and ncols == 5:
        return [11.0, 18.0, 23.0, 36.0, 58.4]
    if is_team_table and ncols == 4:
        return [18.0, 24.0, 34.0, 70.4]

    h0 = rows[0][0].strip()
    hdr_joined = " ".join(c.strip() for c in rows[0])

    # Explicit crisp column widths (each sums exactly to TEXT_WIDTH_MM = 146.4 mm)
    if ncols == 4 and h0 == "实验环节":
        return [36.0, 60.4, 25.0, 25.0]
    if ncols == 5 and h0 == "滤波方法":
        return [45.0, 26.5, 26.5, 21.0, 27.4]

    # New v3 ESPRIT controlled-variable factorial table (6 cols)
    if ncols == 6 and (h0 == "算法形式" or ("前后向平均" in hdr_joined and "成功帧数" in hdr_joined)):
        return [40.4, 20.0, 20.0, 18.0, 20.0, 28.0]

    # New v3/V3.1 128-pt dual-metric APES/MVDR/Root-MUSIC/OMP table (6 cols)
    if ncols == 6 and h0 == "估计方法" and (
        "原生幅误" in hdr_joined
        or "直接输出" in hdr_joined
        or "严格达标" in hdr_joined
        or "重拟合" in hdr_joined
    ):
        return [35.4, 23.5, 23.5, 18.5, 20.5, 25.0]

    # Simplified / full 64-pt spectrum comparison table (表 6)
    if ncols == 5 and h0 == "估计方法":
        return [47.4, 22.5, 22.5, 27.0, 27.0]
    if ncols == 6 and h0 == "估计方法":
        return [41.4, 20.0, 20.0, 24.0, 17.5, 23.5]

    # Ablation & paired comparison table (表 7 / updated numbering)
    if ncols == 6 and h0 == "方法配置":
        return [27.4, 20.5, 24.5, 16.5, 23.5, 34.0]

    # Classification results table (6 cols)
    if ncols == 6 and "SNR" in h0 and "观测点数" in hdr_joined:
        return [21.4, 20.0, 25.0, 25.0, 27.5, 27.5]

    # 1000-frame confirmation table (4 cols)
    if ncols == 4 and "SNR" in h0 and "TLS-ESPRIT" in hdr_joined:
        return [28.4, 38.0, 41.0, 39.0]

    col_scores = []
    for j in range(ncols):
        hdr_w = visual_text_width(rows[0][j])
        body_ws = [visual_text_width(r[j]) for r in rows[1:]] or [hdr_w]
        max_w = max(body_ws)
        avg_w = sum(body_ws) / len(body_ws)
        score = max(hdr_w * 1.05, 0.55 * avg_w + 0.45 * min(max_w, avg_w * 1.6 + 8.0))
        col_scores.append(score)

    total = sum(col_scores)
    raw = [TEXT_WIDTH_MM * s / total for s in col_scores]

    # Generous minimum column width to prevent single-character wraps
    min_w = max(16.0, min(22.0, TEXT_WIDTH_MM / (ncols * 1.38)))
    adjusted = [max(w, min_w) for w in raw]
    scale = TEXT_WIDTH_MM / sum(adjusted)
    widths = [round(w * scale, 2) for w in adjusted]
    diff = round(TEXT_WIDTH_MM - sum(widths), 2)
    widest_idx = max(range(ncols), key=lambda idx: widths[idx])
    widths[widest_idx] = round(widths[widest_idx] + diff, 2)
    return widths


def add_academic_table(
    doc: docx.Document,
    rows: list[list[str]],
    eq_map: dict[str, ET._Element],
    is_team_table: bool = False,
    has_note: bool = False,
):
    ncols = len(rows[0])
    widths = compute_column_widths(rows, is_team_table=is_team_table)
    numeric_col0 = (not is_team_table) and is_pure_numeric_col0(rows)

    t = doc.add_table(rows=len(rows), cols=ncols)
    t.autofit = False
    t.alignment = TAl.CENTER

    tblPr = t._tbl.tblPr
    tblPr.append(tag("w:tblLayout", type="fixed"))

    mar = OxmlElement("w:tblCellMar")
    tb_pad = "30" if is_team_table else "40"
    lr_pad = "48" if ncols >= 6 else "60"
    for side in ("top", "bottom", "left", "right"):
        mar.append(
            tag("w:" + side, w=tb_pad if side in ("top", "bottom") else lr_pad, type="dxa")
        )
    tblPr.append(mar)

    tblBorders = OxmlElement("w:tblBorders")
    for side in ("top", "left", "bottom", "right", "insideH", "insideV"):
        tblBorders.append(tag("w:" + side, val="none", sz="0", space="0", color="auto"))
    tblPr.append(tblBorders)

    if is_team_table:
        font_size = 9.5
    elif ncols >= 6:
        font_size = 8.6
    elif ncols >= 5:
        font_size = 9.2
    else:
        font_size = 10.0

    for c, w in zip(t.columns, widths):
        c.width = Mm(w)

    for i, rr in enumerate(rows):
        assert len(rr) == ncols, f"Table row {i} has {len(rr)} cols, expected {ncols}: {rr}"
        row_obj = t.rows[i]
        trPr = row_obj._tr.get_or_add_trPr()
        trPr.append(tag("w:cantSplit"))
        if i == 0:
            trPr.append(tag("w:tblHeader"))
        for j, (cell_text, w) in enumerate(zip(rr, widths)):
            c = row_obj.cells[j]
            c.width = Mm(w)
            c.vertical_alignment = VA.CENTER
            tcPr = c._tc.get_or_add_tcPr()
            borders = OxmlElement("w:tcBorders")
            if i == 0:
                borders.append(tag("w:top", val="single", sz="12", space="0", color="1F2D3A"))
                borders.append(tag("w:bottom", val="single", sz="6", space="0", color="35434C"))
                tcPr.append(tag("w:shd", val="clear", color="auto", fill="F4F6F8"))
            elif i == len(rows) - 1:
                borders.append(tag("w:bottom", val="single", sz="12", space="0", color="1F2D3A"))
            elif is_team_table:
                borders.append(tag("w:bottom", val="single", sz="2", space="0", color="DDE3E8"))
            tcPr.append(borders)

            p = c.paragraphs[0]
            p.style = "Table Data"
            keep_row = (i < len(rows) - 1 and len(rows) <= 14) or (
                i == len(rows) - 1 and has_note and len(rows) <= 11
            )

            if i == 0:
                align = Al.CENTER
            elif is_team_table:
                align = Al.LEFT if j >= ncols - 2 else Al.CENTER
            elif j == 0:
                align = Al.CENTER if numeric_col0 else Al.LEFT
            else:
                align = Al.CENTER

            lh = 14.8 if is_team_table else (14.5 if ncols >= 6 else 16.0)
            fmt_para(p, lh=lh, al=align, pre=1, post=1, keep=keep_row)
            append_rich_text(
                p,
                cell_text.strip(),
                eq_map=eq_map,
                size=font_size,
                bold=(i == 0),
                cn="黑体" if i == 0 else "宋体",
                col="131619",
                cite=False,
                inline_math_sz=int(round(font_size * 2)),
            )


def ensure_styles(doc: docx.Document):
    def config_style(
        sname: str,
        size: float,
        bold: bool = False,
        cn: str = "宋体",
        col: str = "12161A",
        outline_lvl: int | None = None,
    ):
        s = (
            doc.styles[sname]
            if sname in doc.styles
            else doc.styles.add_style(sname, WD_STYLE_TYPE.PARAGRAPH)
        )
        s.font.name = "Times New Roman"
        s.font.size = Pt(size)
        s.font.bold = bold
        s.font.color.rgb = RGBColor.from_string(col)
        rPr = s._element.get_or_add_rPr()
        rFonts = rPr.find(qn("w:rFonts"))
        if rFonts is None:
            rFonts = OxmlElement("w:rFonts")
            rPr.insert(0, rFonts)
        rFonts.set(qn("w:ascii"), "Times New Roman")
        rFonts.set(qn("w:hAnsi"), "Times New Roman")
        rFonts.set(qn("w:cs"), "Times New Roman")
        rFonts.set(qn("w:eastAsia"), cn)

        pPr = s._element.get_or_add_pPr()
        for old in pPr.findall(qn("w:outlineLvl")):
            pPr.remove(old)
        if outline_lvl is not None:
            pPr.append(tag("w:outlineLvl", val=outline_lvl))
        return s

    config_style("Normal", 12, False, "宋体").paragraph_format.line_spacing = Pt(20)
    config_style("Title", 18, True, "黑体")
    config_style("Front Heading", 16, True, "黑体", outline_lvl=None)
    config_style("Heading 1", 15, True, "黑体", outline_lvl=0)
    config_style("Heading 2", 14, True, "黑体", outline_lvl=1)
    config_style("Caption", 10.5, False, "宋体")
    config_style("Figure Source", 9.0, False, "宋体", col="5A6673")
    config_style("Equation", 12, False, "宋体")
    config_style("Equation Cont", 12, False, "宋体")
    config_style("References", 10.5, False, "宋体")
    config_style("Table Note", 9.5, False, "宋体", col="35434C")
    config_style("Table Data", 10.0, False, "宋体")

    toc1 = config_style("TOC 1", 12, True, "黑体", col="12161A")
    toc1.paragraph_format.line_spacing = Pt(22)
    toc1.paragraph_format.space_before = Pt(5)
    toc1.paragraph_format.space_after = Pt(2)
    toc1.paragraph_format.left_indent = Pt(0)
    toc1.paragraph_format.tab_stops.clear_all()
    toc1.paragraph_format.tab_stops.add_tab_stop(Mm(TEXT_WIDTH_MM), Ta.RIGHT, leader=1)

    toc2 = config_style("TOC 2", 11, False, "宋体", col="252C33")
    toc2.paragraph_format.line_spacing = Pt(20)
    toc2.paragraph_format.space_before = Pt(1)
    toc2.paragraph_format.space_after = Pt(1)
    toc2.paragraph_format.left_indent = Pt(20)
    toc2.paragraph_format.tab_stops.clear_all()
    toc2.paragraph_format.tab_stops.add_tab_stop(Mm(TEXT_WIDTH_MM), Ta.RIGHT, leader=1)

    for st_name in ("Header", "Footer", "Heading 1"):
        if st_name in doc.styles:
            for node in doc.styles[st_name]._element.xpath(
                ".//w:pBdr|.//w:pageBreakBefore|.//w:numPr"
            ):
                node.getparent().remove(node)


def enable_word_settings(doc: docx.Document):
    settings = doc.settings.element
    if settings.find(qn("w:updateFields")) is None:
        settings.append(tag("w:updateFields", val="true"))
    if settings.find(qn("w:doNotCompressPictures")) is None:
        settings.append(OxmlElement("w:doNotCompressPictures"))


def format_cover_page(doc: docx.Document, report_title: str):
    """Preserve CQU top banner + emblem (pp[0..8]) and align metadata via borderless 2-col table."""
    body = doc._element.body
    for x in list(body)[19:-1]:
        body.remove(x)

    pp = list(doc.paragraphs)
    p15, p16, p17, p18 = pp[15], pp[16], pp[17], pp[18]

    spacings = {
        1: 20,
        2: 18,
        4: 12,
        5: 12,
        7: 14,
        8: 14,
        15: 28,
        16: 22,
    }
    for idx, lh in spacings.items():
        pp[idx].clear()
        fmt_para(pp[idx], lh=lh, al=Al.CENTER)

    for r in pp[0].runs:
        if r.text:
            set_run_font(r, size=18, bold=True, cn="黑体")
    fmt_para(pp[0], lh=32, al=Al.CENTER, pre=20)

    pp[3].clear()
    pp[3].style = "Title"
    display_title = report_title
    if len(report_title) > 14 and "\n" not in report_title:
        if "微多普勒" in report_title:
            display_title = report_title.replace("微多普勒", "微多普勒\n", 1)
        else:
            mid = len(report_title) // 2
            display_title = report_title[:mid] + "\n" + report_title[mid:]
    fmt_para(pp[3], lh=34, al=Al.CENTER)
    set_run_font(pp[3].add_run(display_title), size=22, bold=True, cn="黑体")

    pp[6].paragraph_format.line_spacing = 1.0
    pp[6].alignment = Al.CENTER

    # Exact 4-em CJK label widths so every label and colon aligns vertically to the pixel
    cover_rows = [
        ("课程名称", "现代信号处理"),
        ("课\u2002程\u2002号", "COMM6A004"),
        ("小组成员", "吴汉鹏（组长）等\u00A06\u00A0人"),
        ("学\u3000\u3000号", "20230658（详见成员分工表）"),
        ("任课教师", "钱君辉"),
        ("专业班级", "教学班\u00A046240\u20111"),
    ]

    col_widths_mm = [34.0, 76.0]
    tbl = doc.add_table(rows=len(cover_rows), cols=2)
    tbl.autofit = False
    tbl.alignment = TAl.CENTER

    tblPr = tbl._tbl.tblPr
    tblPr.append(tag("w:tblLayout", type="fixed"))
    tblBorders = OxmlElement("w:tblBorders")
    for side in ("top", "left", "bottom", "right", "insideH", "insideV"):
        tblBorders.append(tag("w:" + side, val="none", sz="0", space="0", color="auto"))
    tblPr.append(tblBorders)
    mar = OxmlElement("w:tblCellMar")
    for side, val in (("top", "35"), ("bottom", "35"), ("left", "20"), ("right", "20")):
        mar.append(tag("w:" + side, w=val, type="dxa"))
    tblPr.append(mar)

    for c, w in zip(tbl.columns, col_widths_mm):
        c.width = Mm(w)

    for r_idx, (label, val) in enumerate(cover_rows):
        row = tbl.rows[r_idx]
        row.height = Pt(29)
        row.height_rule = WD_ROW_HEIGHT_RULE.AT_LEAST
        row._tr.get_or_add_trPr().append(tag("w:cantSplit"))

        c0, c1 = row.cells[0], row.cells[1]
        c0.width = Mm(col_widths_mm[0])
        c1.width = Mm(col_widths_mm[1])
        c0.vertical_alignment = VA.CENTER
        c1.vertical_alignment = VA.CENTER

        p0 = c0.paragraphs[0]
        fmt_para(p0, lh=26, al=Al.RIGHT, pre=0, post=0)
        set_run_font(p0.add_run(label + "："), size=15.5, bold=False, cn="黑体")

        p1 = c1.paragraphs[0]
        fmt_para(p1, lh=26, al=Al.LEFT, pre=0, post=0)
        set_run_font(p1.add_run(val), size=15.5, bold=False, cn="黑体")

    # Move cover table immediately before pp[15] and delete placeholder pp[9..14]
    p15._p.addprevious(tbl._tbl)
    for idx in range(9, 15):
        parent = pp[idx]._p.getparent()
        if parent is not None:
            parent.remove(pp[idx]._p)

    for p_foot, text, sz in [
        (p17, "重庆大学微电子与通信工程学院", 17),
        (p18, "2026\u00A0年\u00A012\u00A0月", 15),
    ]:
        p_foot.clear()
        fmt_para(p_foot, lh=28, al=Al.CENTER)
        set_run_font(p_foot.add_run(text), size=sz, bold=True, cn="黑体")

    # Cover page: NO header, NO footer/page number
    configure_section_hf(doc.sections[0], header_title=None, show_page_num=False)


def add_figure_block(
    doc: docx.Document,
    img_path: Path,
    fig_idx: int,
    caption: str,
    eq_map: dict[str, ET._Element],
    is_bg: bool = False,
    attribution: str | None = None,
):
    if not img_path.is_file():
        raise FileNotFoundError(f"Figure image not found: {img_path}")

    with Image.open(img_path) as im:
        w_px, h_px = im.size
    aspect = h_px / max(w_px, 1)

    if is_bg:
        max_w_mm = 128.0
        max_h_mm = 78.0
    else:
        max_w_mm = 144.0
        max_h_mm = 122.0

    disp_w = max_w_mm
    if disp_w * aspect > max_h_mm:
        disp_w = max_h_mm / aspect

    p_img = fmt_para(doc.add_paragraph(), lh=None, al=Al.CENTER, pre=8, post=3, keep=True)
    p_img.paragraph_format.line_spacing = 1.0
    pic = p_img.add_run().add_picture(str(img_path), width=Mm(disp_w))
    pic._inline.docPr.set("descr", f"图 {fig_idx} {caption}")

    clean_title = caption.split("。", 1)[0].rstrip("。. ").strip()
    has_attr = bool(attribution and attribution.strip())

    # Keep caption attached to attribution line when present so image+caption+source never split
    p_cap = fmt_para(
        doc.add_paragraph(style="Caption"),
        lh=16.0,
        al=Al.CENTER,
        pre=2,
        post=1 if has_attr else 8,
        keep=has_attr,
        keep_together=True,
    )
    append_rich_text(
        p_cap,
        f"图\u00A0{fig_idx}  {clean_title}",
        eq_map,
        size=10.5,
        bold=True,
        cn="黑体",
        cite=False,
    )

    if has_attr:
        p_src = fmt_para(
            doc.add_paragraph(style="Figure Source"),
            lh=14.0,
            al=Al.CENTER,
            pre=0,
            post=8,
            keep=False,
            keep_together=True,
        )
        append_rich_text(
            p_src,
            attribution.strip(),
            eq_map,
            size=9.0,
            bold=False,
            cn="宋体",
            col="5A6673",
            cite=False,
            inline_math_sz=18,
        )


def add_display_equation(
    doc: docx.Document,
    eq_lines: list[str],
    eq_idx: int,
    eq_map: dict[str, ET._Element],
):
    """Render single-line or multi-line display equations with centered math & right-aligned (n)."""
    n_lines = len(eq_lines)
    for k, latex in enumerate(eq_lines):
        is_first = k == 0
        is_last = k == n_lines - 1
        p = doc.add_paragraph(style="Equation" if is_last else "Equation Cont")
        fmt_para(
            p,
            lh=None,
            al=Al.LEFT,
            pre=5 if is_first else 1,
            post=6 if is_last else 1,
            keep=not is_last,
            keep_together=True,
        )
        pf = p.paragraph_format
        pf.line_spacing = 1.12
        pf.tab_stops.add_tab_stop(Mm(TEXT_WIDTH_MM / 2.0), Ta.CENTER)
        if is_last:
            pf.tab_stops.add_tab_stop(Mm(TEXT_WIDTH_MM), Ta.RIGHT)

        set_run_font(p.add_run("\t"), size=11)
        om = deepcopy(eq_map[latex])
        if len(latex) > 85:
            set_omml_font_size(om, 20)
        else:
            set_omml_font_size(om, 22)
        p._p.append(om)
        if is_last:
            set_run_font(p.add_run(f"\t({eq_idx})"), size=11)


def parse_and_build_docx(
    manuscript_path: Path,
    template_path: Path,
    bg_dir: Path,
    mat_dir: Path,
    out_docx: Path,
) -> dict:
    raw = manuscript_path.read_text(encoding="utf-8").strip()
    lines = [ln.rstrip() for ln in raw.splitlines() if ln.strip() and ln.strip() != "==="]
    assert lines and lines[0].startswith("# "), "Manuscript must start with `# <Report Title>`"
    report_title = lines[0][2:].strip()

    eq_map = compile_omml_equations(raw)

    doc = docx.Document(template_path)
    ensure_styles(doc)
    enable_word_settings(doc)
    format_cover_page(doc, report_title)

    toc_inserted = False
    abstract_started = False
    main_body_started = False
    in_references = False
    section_log: list[dict] = [{"index": 0, "name": "封面", "header": None, "page_num": "none"}]

    def start_new_section(
        name: str,
        header_title: str | None,
        show_page_num: bool,
        num_fmt: str = "decimal",
        num_start: int | None = None,
    ):
        sec = doc.add_section(WD_SECTION.NEW_PAGE)
        configure_section_hf(
            sec,
            header_title=header_title,
            show_page_num=show_page_num,
            num_fmt=num_fmt,
            num_start=num_start,
        )
        section_log.append(
            {
                "index": len(section_log),
                "name": name,
                "header": header_title,
                "page_num": f"{num_fmt}({num_start})" if show_page_num else "none",
            }
        )
        return sec

    def insert_toc_section():
        nonlocal toc_inserted
        if toc_inserted:
            return
        toc_inserted = True
        # Dedicated 目录 section: NO chapter header, continuous uppercase Roman page number (II)
        start_new_section(
            "目录",
            header_title=None,
            show_page_num=True,
            num_fmt="upperRoman",
            num_start=None,
        )
        p_title = doc.add_paragraph(style="Front Heading")
        fmt_para(p_title, lh=26, al=Al.CENTER, pre=0, post=12, keep=True)
        set_run_font(p_title.add_run("目    录"), size=16, bold=True, cn="黑体")

        p_toc = doc.add_paragraph(style="Normal")
        fmt_para(p_toc, lh=20, al=Al.LEFT, pre=0, post=0)
        add_toc_field(p_toc)

    ne = 0
    nt = 0
    nf = 0
    bg_used: list[str] = []
    mat_used: list[str] = []

    i = 1  # skip `# <Report Title>`
    while i < len(lines):
        line = lines[i]
        i += 1

        if line.startswith("#T "):
            sec_title = line[3:].strip()
            # Team Division (Sec 1, Roman I) omits chapter header cleanly
            start_new_section(
                sec_title,
                header_title=None,
                show_page_num=True,
                num_fmt="upperRoman",
                num_start=1,
            )
            p = doc.add_paragraph(style="Front Heading")
            fmt_para(p, lh=26, al=Al.CENTER, pre=0, post=10, keep=True)
            set_run_font(p.add_run(sec_title), size=16, bold=True, cn="黑体")

        elif line.startswith(":摘要"):
            insert_toc_section()
            if not abstract_started:
                abstract_started = True
                start_new_section(
                    "摘要",
                    header_title="摘要",
                    show_page_num=True,
                    num_fmt="upperRoman",
                    num_start=None,
                )
                p_h = doc.add_paragraph(style="Heading 1")
                fmt_para(p_h, lh=26, al=Al.CENTER, pre=0, post=10, keep=True)
                set_run_font(p_h.add_run("摘要"), size=16, bold=True, cn="黑体")
            body_text = re.sub(r"^:摘要\s+", "", line).strip()
            if body_text:
                p = fmt_para(
                    doc.add_paragraph(style="Normal"),
                    lh=20,
                    al=Al.JUSTIFY,
                    first=24,
                    post=4,
                )
                append_rich_text(p, body_text, eq_map, size=12, cn="宋体")

        elif line.startswith(":关键词"):
            kw_text = re.sub(r"^:关键词\s+", "", line).strip()
            p = fmt_para(
                doc.add_paragraph(style="Normal"),
                lh=20,
                al=Al.JUSTIFY,
                first=0,
                pre=6,
                post=4,
            )
            set_run_font(p.add_run("关键词："), size=12, bold=True, cn="黑体")
            append_rich_text(p, kw_text, eq_map, size=12, cn="宋体")

        elif line.startswith(":"):
            m = re.match(r"^:(\S+)\s+(.*)$", line)
            if m:
                lab, rest = m.group(1), m.group(2)
                p = fmt_para(
                    doc.add_paragraph(style="Normal"),
                    lh=20,
                    al=Al.JUSTIFY,
                    first=0,
                    pre=4,
                    post=4,
                )
                set_run_font(p.add_run(lab + "："), size=12, bold=True, cn="黑体")
                append_rich_text(p, rest, eq_map, size=12, cn="宋体")

        elif line.startswith("#1 "):
            insert_toc_section()
            ch_title = re.sub(r"\s+", " ", line[3:].strip())
            in_references = ch_title.startswith("参考文献")
            if not main_body_started:
                main_body_started = True
                num_start = 1
            else:
                num_start = None
            start_new_section(
                ch_title,
                header_title=ch_title,
                show_page_num=True,
                num_fmt="decimal",
                num_start=num_start,
            )
            p = doc.add_paragraph(style="Heading 1")
            fmt_para(p, lh=26, al=Al.LEFT, pre=0, post=8, keep=True)
            append_rich_text(
                p,
                ch_title,
                eq_map,
                size=15,
                bold=True,
                cn="黑体",
                cite=False,
                guard_typography=False,
            )

        elif line.startswith("#2 "):
            sub_title = re.sub(r"\s+", " ", line[3:].strip())
            m_sub = re.match(r"^(\d+\.\d+)\s+(.*)$", sub_title)
            if m_sub:
                sub_title = f"{m_sub.group(1)} {apply_typography_guard(m_sub.group(2))}"
            else:
                sub_title = apply_typography_guard(sub_title)
            p = doc.add_paragraph(style="Heading 2")
            fmt_para(p, lh=22, al=Al.LEFT, pre=10, post=4, keep=True)
            append_rich_text(
                p,
                sub_title,
                eq_map,
                size=14,
                bold=True,
                cn="黑体",
                cite=False,
                guard_typography=False,
            )

        elif line.startswith("= "):
            ne += 1
            eq_lines = split_display_latex(line[2:].strip())
            while i < len(lines) and lines[i].startswith("== "):
                eq_lines.extend(split_display_latex(lines[i][3:].strip()))
                i += 1
            add_display_equation(doc, eq_lines, ne, eq_map)

        elif line.startswith("!BG:"):
            nf += 1
            m = re.match(r"^!BG:(\S+)\s+(.*)$", line)
            assert m, f"Invalid !BG tag: {line}"
            fname, rest = m.group(1), m.group(2).strip()
            if "||" in rest:
                cap, attr = [s.strip() for s in rest.split("||", 1)]
            else:
                cap, attr = rest, None
            img_path = bg_dir / fname
            bg_used.append(fname)
            add_figure_block(
                doc, img_path, nf, cap, eq_map, is_bg=True, attribution=attr
            )

        elif line.startswith("!MAT:"):
            nf += 1
            m = re.match(r"^!MAT:(\S+)\s+(.*)$", line)
            assert m, f"Invalid !MAT tag: {line}"
            fid, rest = m.group(1), m.group(2).strip()
            if "||" in rest:
                cap, attr = [s.strip() for s in rest.split("||", 1)]
            else:
                cap, attr = rest, None
            fname = fid if fid.lower().endswith(".png") else f"Fig{fid}.png"
            img_path = mat_dir / fname
            mat_used.append(fname)
            add_figure_block(
                doc, img_path, nf, cap, eq_map, is_bg=False, attribution=attr
            )

        elif line.startswith("@T"):
            cap = line[2:].strip()
            if cap:
                p_cap = fmt_para(
                    doc.add_paragraph(style="Caption"),
                    lh=18,
                    al=Al.CENTER,
                    pre=8,
                    post=4,
                    keep=True,
                    keep_together=True,
                )
                set_run_font(p_cap.add_run(cap), size=11, bold=True, cn="黑体")
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                parts = [c.strip() for c in lines[i].strip("|").split("|")]
                rows.append(parts)
                i += 1
            assert rows, "Empty @T table"
            has_note = i < len(lines) and lines[i].startswith(";")
            add_academic_table(doc, rows, eq_map, is_team_table=True, has_note=has_note)

        elif line.startswith("@"):
            m = re.match(r"^@(\d+)\s+(.*)$", line)
            assert m, f"Invalid table header: {line}"
            nt += 1
            tnum, tcap = int(m.group(1)), m.group(2).strip()
            assert tnum == nt, f"Table numbering mismatch: expected {nt}, got {tnum} in `{line}`"
            p_cap = fmt_para(
                doc.add_paragraph(style="Caption"),
                lh=17,
                al=Al.CENTER,
                pre=8,
                post=3,
                keep=True,
                keep_together=True,
            )
            append_rich_text(
                p_cap,
                f"表\u00A0{nt}  {tcap}",
                eq_map,
                size=10.5,
                bold=True,
                cn="黑体",
                cite=False,
            )
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                parts = [c.strip() for c in lines[i].strip("|").split("|")]
                rows.append(parts)
                i += 1
            assert rows, f"Empty table @{nt}"
            has_note = i < len(lines) and lines[i].startswith(";")
            add_academic_table(doc, rows, eq_map, is_team_table=False, has_note=has_note)

        elif line.startswith(";"):
            note = line[1:].strip()
            p = fmt_para(
                doc.add_paragraph(style="Table Note"),
                lh=14.5,
                al=Al.JUSTIFY,
                pre=3,
                post=7,
                keep_together=True,
            )
            append_rich_text(
                p,
                "注：" + note,
                eq_map,
                size=9.5,
                cn="宋体",
                col="35434C",
                cite=False,
                inline_math_sz=19,
            )

        elif line.startswith("[") and in_references:
            # Exact CQU template rule: 五号 10.5 pt 宋体/TNR, fixed 20 pt line spacing, 21 pt hanging indent
            p = fmt_para(
                doc.add_paragraph(style="References"),
                lh=20.0,
                al=Al.LEFT,
                first=-21,
                pre=0,
                post=0.5,
                keep_together=True,
            )
            p.paragraph_format.left_indent = Pt(21)
            p.paragraph_format.tab_stops.add_tab_stop(Pt(21))
            append_rich_text(
                p,
                line.replace("] ", "]\t", 1),
                eq_map,
                size=10.5,
                cn="宋体",
                cite=False,
                inline_math_sz=21,
            )

        else:
            p = fmt_para(
                doc.add_paragraph(style="Normal"),
                lh=20,
                al=Al.JUSTIFY,
                first=24,
                post=0.5,
            )
            append_rich_text(p, line, eq_map, size=12, cn="宋体")

    doc.core_properties.author = "吴汉鹏、黄鹏峻、叶向阳、王玉珏、代森、周鹏飞"
    doc.core_properties.title = report_title
    doc.core_properties.subject = "现代信号处理课程设计报告（最终修订版）"
    doc.core_properties.last_modified_by = ""

    out_docx.parent.mkdir(parents=True, exist_ok=True)
    doc.save(out_docx)

    return {
        "title": report_title,
        "equations": ne,
        "tables": nt,
        "figures": nf,
        "bg_used": bg_used,
        "mat_used": mat_used,
        "sections": section_log,
    }


def _clean_abs_path(p: Path) -> str:
    s = str(p.resolve())
    if s.startswith("\\\\?\\UNC\\"):
        return "\\\\" + s[8:]
    if s.startswith("\\\\?\\"):
        return s[4:]
    return s


def update_toc_and_export_pdf_word_com(docx_path: Path, pdf_path: Path):
    """Open docx in native MS Word COM, update TOC & all fields twice, save docx, export PDF."""
    docx_abs = _clean_abs_path(docx_path)
    pdf_abs = _clean_abs_path(pdf_path)
    pdf_path.parent.mkdir(parents=True, exist_ok=True)

    ps_script = f"""
$ErrorActionPreference = 'Stop'
$word = $null
$doc = $null
try {{
    $word = New-Object -ComObject Word.Application
    $word.Visible = $false
    $word.DisplayAlerts = 0
    $doc = $word.Documents.Open('{docx_abs}', $false, $false)
    $doc.Repaginate()
    for ($pass = 1; $pass -le 2; $pass++) {{
        if ($doc.TablesOfContents.Count -ge 1) {{
            for ($t = 1; $t -le $doc.TablesOfContents.Count; $t++) {{
                $doc.TablesOfContents.Item($t).Update()
            }}
        }}
        $doc.Fields.Update() | Out-Null
        foreach ($sec in $doc.Sections) {{
            foreach ($hdr in $sec.Headers) {{
                try {{ $hdr.Range.Fields.Update() | Out-Null }} catch {{}}
            }}
            foreach ($ftr in $sec.Footers) {{
                try {{ $ftr.Range.Fields.Update() | Out-Null }} catch {{}}
            }}
        }}
        $doc.Repaginate()
    }}
    $tocCount = $doc.TablesOfContents.Count
    $pageCount = $doc.ComputeStatistics(2)
    $doc.Save()
    $doc.ExportAsFixedFormat('{pdf_abs}', 17, $false, 0)
    Write-Output "WORD_COM_OK toc_count=$tocCount pages=$pageCount"
}} finally {{
    if ($doc -ne $null) {{
        try {{ $doc.Close($false) }} catch {{}}
    }}
    if ($word -ne $null) {{
        try {{ $word.Quit() }} catch {{}}
    }}
}}
"""
    proc = subprocess.run(
        ["powershell", "-NoProfile", "-Command", ps_script],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=True,
    )
    print(proc.stdout.strip())
    if proc.stderr.strip():
        print("Word COM stderr:", proc.stderr.strip(), file=sys.stderr)


def audit_and_render_pdf(pdf_path: Path, render_dir: Path | None = None, dpi: int = 150):
    """Audit headers, footers, TOC, and sparse trailing pages; optionally render PNGs."""
    pdf = pymupdf.open(pdf_path)
    n_pages = len(pdf)
    print(f"\n=== PDF AUDIT: {pdf_path.name} ({n_pages} pages) ===")
    if render_dir is not None:
        render_dir.mkdir(parents=True, exist_ok=True)
        for old in render_dir.glob("page_*.png"):
            old.unlink()

    layout_warnings: list[str] = []
    for idx, page in enumerate(pdf):
        pno = idx + 1
        h = page.rect.height
        blocks = page.get_text("blocks")
        hdr_texts = [b[4].strip().replace("\n", " ") for b in blocks if b[3] < 72 and b[4].strip()]
        ftr_texts = [b[4].strip().replace("\n", " ") for b in blocks if b[1] > h - 75 and b[4].strip()]
        body_blocks = [b for b in blocks if 72 <= b[1] <= h - 75 and b[4].strip()]
        body_lines = sum(
            1 for b in body_blocks for ln in b[4].splitlines() if ln.strip()
        )
        n_imgs = len(page.get_images())
        first_body = body_blocks[0][4].strip().replace("\n", " ")[:44] if body_blocks else ""
        print(
            f"  P{pno:02d} | HDR={hdr_texts!r:<28} | FTR={ftr_texts!r:<8} | "
            f"LINES={body_lines:2d} IMGS={n_imgs} | TOP={first_body!r}"
        )
        if idx >= 3 and body_lines < 6 and n_imgs == 0:
            layout_warnings.append(
                f"P{pno:02d} (FTR={ftr_texts}, HDR={hdr_texts}): only {body_lines} body lines "
                f"and 0 images (almost-blank trailing page?)"
            )
        if render_dir is not None:
            pix = page.get_pixmap(dpi=dpi)
            pix.save(render_dir / f"page_{pno:02d}.png")

    toc_found = False
    issues = []
    for idx, page in enumerate(pdf):
        txt = page.get_text("text")
        if "目    录" in txt or "目录" in txt[:30]:
            toc_found = True
            print(f"\n--- TOC PAGE (P{idx + 1:02d}) TEXT ---")
            print(txt.strip())
        if "$" in txt:
            issues.append(f"P{idx + 1:02d}: stray '$' found in text")
        for bad in ("Error!", "错误!未定义书签", "未找到目录项", "!BG:", "!MAT:"):
            if bad in txt:
                issues.append(f"P{idx + 1:02d}: stray marker/error {bad!r}")
    if not toc_found:
        issues.append("TOC page not found in exported PDF")
    if layout_warnings:
        print("\n!!! LAYOUT WARNINGS (SPARSE TRAILING PAGES) !!!")
        for w in layout_warnings:
            print("  -", w)
    if issues:
        print("\n!!! AUDIT WARNINGS !!!")
        for it in issues:
            print("  -", it)
    else:
        print("\nAUDIT CLEAN: zero stray markers, zero TOC errors.")

    pdf.close()
    return n_pages


def main():
    parser = argparse.ArgumentParser(description="Build formal course design Word report & PDF (v3).")
    parser.add_argument("--input", type=Path, default=DEFAULT_MANUSCRIPT)
    parser.add_argument("--template", type=Path, default=DEFAULT_TEMPLATE)
    parser.add_argument("--bg-dir", type=Path, default=DEFAULT_BG_DIR)
    parser.add_argument("--mat-dir", type=Path, default=DEFAULT_MAT_DIR)
    parser.add_argument("--out-docx", type=Path, default=DEFAULT_OUT_DOCX)
    parser.add_argument("--out-pdf", type=Path, default=DEFAULT_OUT_PDF)
    parser.add_argument("--render-dir", type=Path, default=DEFAULT_RENDER_DIR)
    parser.add_argument("--no-render", action="store_true")
    parser.add_argument(
        "--skip-word-com",
        action="store_true",
        help="Only generate DOCX without launching Word COM PDF export.",
    )
    args = parser.parse_args()

    info = parse_and_build_docx(
        manuscript_path=args.input,
        template_path=args.template,
        bg_dir=args.bg_dir,
        mat_dir=args.mat_dir,
        out_docx=args.out_docx,
    )
    print(
        f"Built DOCX: {args.out_docx}\n"
        f"  Title: {info['title']}\n"
        f"  Equations: {info['equations']}, Tables: {info['tables']}, Figures: {info['figures']}\n"
        f"  BG images: {info['bg_used']}\n"
        f"  MATLAB figures: {info['mat_used']}\n"
        f"  Sections ({len(info['sections'])}):"
    )
    for s in info["sections"]:
        print(f"    Sec {s['index']}: {s['name']} | header={s['header']!r} | pgnum={s['page_num']}")

    if not args.skip_word_com:
        update_toc_and_export_pdf_word_com(args.out_docx, args.out_pdf)
        audit_and_render_pdf(args.out_pdf, None if args.no_render else args.render_dir)


if __name__ == "__main__":
    main()
