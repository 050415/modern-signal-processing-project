"""Comprehensive v3 verification suite for the Modern Signal Processing deliverable.

Explicitly targets `study/revision_v3/现代信号处理课程设计报告_最终修订版.docx` and
`.pdf` (ZERO `next(glob)`!) and uses portable relative paths via `Path(__file__).resolve()`.

Verifies:
  1. Python baselines (`study/data/`) + v3 MATLAB bridge & baselines
     (`study/revision_v3/MATLAB_仿真程序/results/` & `input_data/`):
     - `ch4_course_compare_v3.csv`, `ch3_course_compare_v3.csv`,
       `ch3_n128_compare_v3.csv`, `ch3_aic_mdl_order_v3.csv`,
       `esprit_diagnostics_v3.csv`, `verify_short_window_v3.mat`;
     - ESPRIT controlled-variable factorial counts:
       `1/500`, `4/500`, `47/500`, `77/500`, `209/500`, `392/500`;
     - 128-pt APES (`478/500 = 95.6%`, `68/500 = 13.6%`) and 128-pt projected
       ESPRIT (`499/500 = 99.8%`).
  2. All 8 MATLAB PNGs (`Fig1..Fig8.png`) in `MATLAB_仿真程序/figures/`:
     600 DPI, opaque RGB (`has_alpha=False`), plus non-empty `Fig1..Fig8.pdf`.
  3. DOCX structure:
     10 sections, Cover/Division/TOC zero header, Abstract–Refs unlinked headers,
     Roman front matter + Arabic body starting at 1, `>= 12` inline shapes,
     11 numbered OMML equations, 17 template-compliant references (`10.5 pt`,
     `20 pt` fixed line spacing, `21 pt` hanging indent, `keep_together=True`).
  4. PDF structure & content:
     100% TOC-to-PDF page match, zero stray tokens, zero banned audit/hype terms,
     all 11 figure captions, NASA/Project Kei/Defencie Nederlands CC BY-SA 4.0
     attributions, `[7]=2015`, `[10]=Honig & Xiao`, and trailing almost-blank
     page layout check (flags any page with `< 6` body lines as a layout warning).
"""

from __future__ import annotations

import argparse
import csv
import itertools
import re
import sys
import zipfile
from pathlib import Path

import docx
import numpy as np
import pymupdf
from docx.oxml.ns import qn
from PIL import Image
from scipy.io import loadmat

THIS_DIR = Path(__file__).resolve().parent
REVISION_DIR = THIS_DIR.parent
STUDY_DIR = REVISION_DIR.parent
if str(STUDY_DIR) not in sys.path:
    sys.path.insert(0, str(STUDY_DIR))

DEFAULT_DOCX = REVISION_DIR / "正式提交" / "现代信号处理课程设计报告.docx"
DEFAULT_PDF = REVISION_DIR / "正式提交" / "现代信号处理课程设计报告.pdf"
DEFAULT_DATA_DIR = STUDY_DIR / "data"
DEFAULT_MATLAB_PKG = REVISION_DIR / "正式提交" / "MATLAB_仿真程序"
DEFAULT_MATLAB_RES_DIR = DEFAULT_MATLAB_PKG / "results"
DEFAULT_MATLAB_IN_DIR = DEFAULT_MATLAB_PKG / "input_data"
DEFAULT_MAT_FIG_DIR = DEFAULT_MATLAB_PKG / "figures"

BANNED_PDF_TERMS = (
    "P0",
    "P1",
    "P2",
    "精确修正Bug",
    "彻底厘清根因",
    "证据等级",
    "碳纤维",
    "塑料桨叶",
    "35 Hz 频带保护间隔",
    "从根本上规避",
    ">0.996",
    "> 0.996",
    "统计等价",
    "与 TLS-ESPRIT 等价",
    "拉峰现象",
    "审稿意见",
    "全部问题清零",
    "严格闭环",
    "一次通过",
    "V1",
    "V2",
    "V3",
    "V3.1",
)


def norm_ws(s: str) -> str:
    return re.sub("[\\s\u00A0\u2002\u3000]+", "", s).replace("\u2011", "-")


def _read_csv_dicts(path: Path) -> list[dict[str, str]]:
    if not path.is_file():
        raise FileNotFoundError(f"Required CSV not found: {path}")
    text = path.read_text(encoding="utf-8-sig")
    rows = list(csv.DictReader(text.splitlines()))
    if not rows:
        raise AssertionError(f"CSV has zero data rows: {path}")
    return rows


def _find_col(row: dict[str, str], candidates: tuple[str, ...]) -> str:
    lower_map = {k.lower(): k for k in row.keys()}
    for cand in candidates:
        if cand.lower() in lower_map:
            return lower_map[cand.lower()]
    for cand in candidates:
        for low_k, orig_k in lower_map.items():
            if cand.lower() in low_k:
                return orig_k
    raise KeyError(f"None of {candidates} found in columns {list(row.keys())}")


def _extract_int_or_rate_count(row: dict[str, str], count_cands: tuple[str, ...], rate_cands: tuple[str, ...], total: int = 500) -> int:
    try:
        col = _find_col(row, count_cands)
        return int(round(float(row[col])))
    except KeyError:
        rcol = _find_col(row, rate_cands)
        return int(round(float(row[rcol]) * total / 100.0))


def verify_numerical_baselines(
    data_dir: Path,
    matlab_res_dir: Path,
    matlab_in_dir: Path,
) -> None:
    from radar import FU, FS, errors, phasor, pursuit, refine
    from stats import read

    # 1. Independent off-grid noiseless verification
    f_true = np.array([-88.04, 57.37, 171.72, 184.53])
    q = phasor(f_true, np.arange(128) / FS) @ np.array([1, 0.6j, 0.75, -0.41j])
    f_est, _ = refine(q, pursuit(q, 4))
    assert max(errors(f_est, f_true)[0]) < 1e-3, "Off-grid noiseless refine error >= 1e-3 Hz"

    # 2. Archived Python baselines (`study/data/`)
    c = read("classification", data_dir)
    r = read("resolution", data_dir)
    b = c["scores"][:, :, :, :, 3] > c["cut"][:, 3]
    counts = np.count_nonzero(b == np.arange(2)[None, :, None, None], axis=(1, 2))
    np.testing.assert_equal(counts, [[704, 779], [887, 966], [960, 999]])

    m = read("shared", data_dir)["scores"][:, :, :, 1] > c["cut"][1, 3]
    np.testing.assert_equal(
        np.count_nonzero(m == np.arange(2)[None, :, None], axis=(1, 2)), [790, 967, 997]
    )

    f = r["freq"][:, :, 0, -1]
    err = r["errors"][:, :, 0, -1]
    minimum = np.full(f.shape[:2], np.inf)
    for perm in itertools.permutations(range(4)):
        sse = (((f[:, :, perm] - FU + 500) % 1000 - 500) ** 2).sum(-1)
        minimum = np.minimum(minimum, sse)
    np.testing.assert_allclose(minimum, (err**2).sum(-1), atol=1e-8)
    np.testing.assert_equal((err[:, :, 1:3].max(-1) < 5.5).sum(1), [151, 291, 385, 448, 475, 481, 483])

    ddc = read("ddc", data_dir)
    np.testing.assert_allclose(ddc["ideal"], FU, atol=0.001, rtol=0)
    np.testing.assert_allclose(ddc["offset"] - ddc["ideal"], -12.0, atol=0.001, rtol=0)
    assert round(100 * float(ddc["rel"]), 4) == 0.0653

    conf = read("confirm", data_dir)["errors"][:, :, :, 1:3].max(-1) < 5.5
    np.testing.assert_equal(conf.sum(axis=1), [[334, 738], [725, 947]])
    np.testing.assert_equal((conf[:, :, 1] & ~conf[:, :, 0]).sum(1), [419, 228])
    np.testing.assert_equal((conf[:, :, 0] & ~conf[:, :, 1]).sum(1), [15, 6])

    # 3. MATLAB v3 input_data bridge files (zero-diff vs study/data + finite ddc_rel_err)
    for fname in ("short_window.mat", "course_eval_samples.mat", "plot_data_bundle.mat"):
        p = matlab_in_dir / fname
        if not p.is_file():
            raise FileNotFoundError(f"Missing v3 MATLAB input_data bridge file: {p}")

    pb = loadmat(matlab_in_dir / "plot_data_bundle.mat")
    ddc_mat = float(pb["ddc_rel_err"].ravel()[0])
    assert np.isfinite(ddc_mat) and abs(ddc_mat - float(ddc["rel"])) == 0.0, (
        f"plot_data_bundle.mat/ddc_rel_err mismatch: {ddc_mat} vs {float(ddc['rel'])}"
    )
    for fname in ("short_window.mat", "course_eval_samples.mat"):
        a = {k: v for k, v in loadmat(matlab_in_dir / fname).items() if not k.startswith("__")}
        b_ref = {k: v for k, v in loadmat(data_dir / fname).items() if not k.startswith("__")}
        assert set(a) == set(b_ref), f"Bridge keys mismatch in {fname}"
        for k in a:
            assert float(np.max(np.abs(a[k] - b_ref[k]))) == 0.0, f"Bridge diff in {fname}/{k}"

    # 4. v3 MATLAB results CSV & MAT baselines
    # 4a. verify_short_window_v3.mat
    sw_v3_path = matlab_res_dir / "verify_short_window_v3.mat"
    if not sw_v3_path.is_file():
        raise FileNotFoundError(f"Missing v3 short-window verification MAT: {sw_v3_path}")
    sw_v3 = loadmat(sw_v3_path)
    summary = np.asarray(sw_v3["summary"], dtype=np.float64)
    np.testing.assert_equal(np.round(summary[:, 1:3]).astype(int), [[385, 157], [481, 360]])
    max_diff_hz = float(np.asarray(sw_v3["max_diff_overall_hz"]).ravel()[0])
    assert np.isfinite(max_diff_hz) and max_diff_hz < 1e-5, (
        f"verify_short_window_v3 max_diff_overall_hz={max_diff_hz}"
    )

    # 4b. ch4_course_compare_v3.csv
    ch4_rows = _read_csv_dicts(matlab_res_dir / "ch4_course_compare_v3.csv")
    assert len(ch4_rows) >= 8, f"Expected >= 8 methods in ch4_course_compare_v3.csv, got {len(ch4_rows)}"
    m_col4 = _find_col(ch4_rows[0], ("Method",))
    sinr_col4 = _find_col(ch4_rows[0], ("Output_SINR_dB", "SINR"))
    mwf_rows = [row for row in ch4_rows if "MWF" in row[m_col4]]
    assert mwf_rows, "MWF row missing in ch4_course_compare_v3.csv"
    mwf_sinr = float(mwf_rows[0][sinr_col4])
    assert 10.75 <= mwf_sinr <= 10.90, f"Unexpected MWF Output SINR: {mwf_sinr} dB"

    # 4c. ch3_course_compare_v3.csv (64-pt 500 frames)
    ch3_rows = _read_csv_dicts(matlab_res_dir / "ch3_course_compare_v3.csv")
    m_col3 = _find_col(ch3_rows[0], ("Method",))
    r15_col3 = _find_col(ch3_rows[0], ("Rate15dB_Pct", "15dB"))
    t15_col3 = _find_col(ch3_rows[0], ("Tight15dB_Count", "Tight"))
    omp_row = next((row for row in ch3_rows if "OMP" in row[m_col3]), None)
    rmusic_row = next((row for row in ch3_rows if "Root-MUSIC" in row[m_col3]), None)
    fbapes_row = next((row for row in ch3_rows if "FB-APES" in row[m_col3] or ("APES" in row[m_col3] and "FB" in row[m_col3] and "noFB" not in row[m_col3])), None)
    assert omp_row is not None and abs(float(omp_row[r15_col3]) - 96.2) < 1e-6 and int(round(float(omp_row[t15_col3]))) == 360, (
        f"ch3_course_compare_v3.csv OMP mismatch: {omp_row}"
    )
    assert rmusic_row is not None and abs(float(rmusic_row[r15_col3]) - 86.0) < 1e-6 and int(round(float(rmusic_row[t15_col3]))) == 227, (
        f"ch3_course_compare_v3.csv Root-MUSIC mismatch: {rmusic_row}"
    )
    assert fbapes_row is not None and abs(float(fbapes_row[r15_col3]) - 47.8) < 1e-6, (
        f"ch3_course_compare_v3.csv FB-APES mismatch: {fbapes_row}"
    )

    # 4d. ch3_n128_compare_v3.csv (128-pt dual-metric: APES 478/500=95.6%, 68/500=13.6%; Projected ESPRIT 499/500=99.8%)
    n128_rows = _read_csv_dicts(matlab_res_dir / "ch3_n128_compare_v3.csv")
    m_col128 = _find_col(n128_rows[0], ("Method",))
    ok_rate_cands = ("OK_Pct", "OkRate_Pct", "Rate_Pct", "Rate15dB_Pct", "Resolved_Pct", "Rate")
    ok_cnt_cands = ("OK_Count", "OkCount", "ResolvedCount", "Resolved", "Ok_Count")
    tight_rate_cands = ("Tight2Hz_Pct", "TightRate_Pct", "Tight_Pct", "Within2Hz_Pct")
    tight_cnt_cands = ("Tight2Hz_Count", "TightCount", "Tight15dB_Count", "Tight_Count", "Within2Hz_Count")

    apes128_row = next(
        (
            row
            for row in n128_rows
            if "APES" in row[m_col128] and ("FB" in row[m_col128] or "秩-2" in row[m_col128]) and "noFB" not in row[m_col128]
        ),
        None,
    )
    assert apes128_row is not None, f"FB-APES row not found in ch3_n128_compare_v3.csv: {[r[m_col128] for r in n128_rows]}"
    apes128_ok = _extract_int_or_rate_count(apes128_row, ok_cnt_cands, ok_rate_cands)
    apes128_tight = _extract_int_or_rate_count(apes128_row, tight_cnt_cands, tight_rate_cands)
    assert apes128_ok == 478, f"128-pt FB-APES ok_count expected 478 (95.6%), got {apes128_ok} ({apes128_row})"
    assert apes128_tight == 68, f"128-pt FB-APES tight_count expected 68 (13.6%), got {apes128_tight} ({apes128_row})"

    proj_esprit128_row = next(
        (
            row
            for row in n128_rows
            if "ESPRIT" in row[m_col128] and ("投影" in row[m_col128] or "Proj" in row[m_col128] or "proj" in row[m_col128])
        ),
        None,
    )
    assert proj_esprit128_row is not None, (
        f"Projected ESPRIT row not found in ch3_n128_compare_v3.csv: {[r[m_col128] for r in n128_rows]}"
    )
    proj128_ok = _extract_int_or_rate_count(proj_esprit128_row, ok_cnt_cands, ok_rate_cands)
    assert proj128_ok == 499, (
        f"128-pt Projected ESPRIT ok_count expected 499 (99.8%), got {proj128_ok} ({proj_esprit128_row})"
    )

    # 4e. ch3_aic_mdl_order_v3.csv
    aic_rows = _read_csv_dicts(matlab_res_dir / "ch3_aic_mdl_order_v3.csv")
    assert len(aic_rows) >= 16, f"Expected >= 16 rows in ch3_aic_mdl_order_v3.csv, got {len(aic_rows)}"
    m_dims = {int(round(float(row[_find_col(row, ("M_dim", "M"))]))) for row in aic_rows}
    assert {16, 32}.issubset(m_dims), f"ch3_aic_mdl_order_v3.csv missing M=16/32: {m_dims}"

    # 4f. esprit_diagnostics_v3.csv (6 factorial counts: 1, 4, 47, 77, 209, 392 out of 500)
    esp_rows = _read_csv_dicts(matlab_res_dir / "esprit_diagnostics_v3.csv")
    esp_counts = {
        _extract_int_or_rate_count(row, ok_cnt_cands, ok_rate_cands)
        for row in esp_rows
    }
    expected_factorial_counts = {1, 4, 47, 77, 209, 392}
    missing_counts = expected_factorial_counts - esp_counts
    assert not missing_counts, (
        f"esprit_diagnostics_v3.csv missing expected factorial counts {sorted(missing_counts)}; "
        f"found counts={sorted(esp_counts)}"
    )

    print(
        "[NUMERICS OK] Python + v3 MATLAB baselines verified:\n"
        f"  - Bridge MATs zero-diff vs study/data/ (ddc_rel_err={ddc_mat:.9f})\n"
        f"  - verify_short_window_v3.mat: [385/157, 481/360], max_diff={max_diff_hz:.3e} Hz\n"
        f"  - ch4 MWF SINR={mwf_sinr:.2f} dB; ch3 64-pt OMP=96.2% (360), Root-MUSIC=86.0% (227), FB-APES=47.8%\n"
        f"  - ch3 128-pt FB-APES={apes128_ok}/500 (95.6%), <2Hz={apes128_tight}/500 (13.6%); "
        f"Projected ESPRIT={proj128_ok}/500 (99.8%)\n"
        f"  - ESPRIT factorial counts verified: {sorted(expected_factorial_counts)}"
    )


def verify_matlab_figures(mat_dir: Path) -> None:
    if not mat_dir.is_dir():
        raise FileNotFoundError(f"MATLAB figure directory not found: {mat_dir}")
    for k in range(1, 9):
        fpath = mat_dir / f"Fig{k}.png"
        if not fpath.is_file():
            raise FileNotFoundError(f"Missing MATLAB figure: {fpath}")
        with Image.open(fpath) as im:
            dpi = im.info.get("dpi", (0, 0))
            dpi_x, dpi_y = float(dpi[0]), float(dpi[1])
            has_alpha = im.mode in ("RGBA", "LA", "PA") or ("transparency" in im.info)
            if abs(dpi_x - 600.0) > 1.5 or abs(dpi_y - 600.0) > 1.5:
                raise AssertionError(f"{fpath.name}: expected 600 DPI, got {dpi}")
            if im.mode != "RGB" or has_alpha:
                raise AssertionError(
                    f"{fpath.name}: expected opaque RGB (has_alpha=False), "
                    f"got mode={im.mode}, has_alpha={has_alpha}"
                )
        pdf_fig = mat_dir / f"Fig{k}.pdf"
        if not pdf_fig.is_file() or pdf_fig.stat().st_size == 0:
            raise AssertionError(f"Missing or empty MATLAB PDF figure: {pdf_fig}")
    print(
        f"[FIGURES OK] All 8 MATLAB PNGs (600 DPI, opaque RGB, has_alpha=False) + "
        f"8 PDFs verified in {mat_dir}."
    )


def verify_docx_structure(docx_path: Path) -> list[dict]:
    if not docx_path.is_file():
        raise FileNotFoundError(f"DOCX not found: {docx_path}")
    with zipfile.ZipFile(docx_path) as zf:
        bad = zf.testzip()
        if bad is not None:
            raise AssertionError(f"Corrupt ZIP entry in DOCX: {bad}")
        doc_xml = zf.read("word/document.xml").decode("utf-8", errors="replace")

    if 'TOC \\o "1-2"' not in doc_xml:
        raise AssertionError('Native Word TOC field (`TOC \\o "1-2"`) missing in DOCX XML')

    doc = docx.Document(docx_path)
    n_secs = len(doc.sections)
    if n_secs != 10:
        raise AssertionError(
            f"Expected 10 sections (Cover, Division, TOC, Abstract, Ch1..Ch5, Refs), got {n_secs}"
        )

    sec_info: list[dict] = []
    for idx, sec in enumerate(doc.sections):
        hdr_text = "".join(p.text for p in sec.header.paragraphs).strip()
        ftr_xml = sec.footer._element.xml
        has_page_field = "PAGE" in ftr_xml
        pg_el = sec._sectPr.find(qn("w:pgNumType"))
        pg_fmt = pg_el.get(qn("w:fmt")) if pg_el is not None else None
        pg_start = pg_el.get(qn("w:start")) if pg_el is not None else None

        if idx > 0 and sec.header.is_linked_to_previous:
            raise AssertionError(f"Section {idx} header must be unlinked")
        if idx > 0 and sec.footer.is_linked_to_previous:
            raise AssertionError(f"Section {idx} footer must be unlinked")

        if idx == 0:
            assert hdr_text == "", f"Cover (Sec 0) must have empty header, got {hdr_text!r}"
            assert not has_page_field, "Cover (Sec 0) must not have a page number"
        elif idx == 1:
            assert hdr_text == "", f"Team Division (Sec 1) must have empty header, got {hdr_text!r}"
            assert has_page_field and pg_fmt == "upperRoman" and pg_start == "1", (
                f"Sec 1 must use upperRoman starting at 1, got fmt={pg_fmt}, start={pg_start}"
            )
        elif idx == 2:
            assert hdr_text == "", f"TOC (Sec 2) must have empty header, got {hdr_text!r}"
            assert has_page_field and pg_fmt == "upperRoman", (
                f"Sec 2 must continue upperRoman, got fmt={pg_fmt}"
            )
        elif idx == 3:
            assert hdr_text == "摘要", f"Abstract (Sec 3) header must be '摘要', got {hdr_text!r}"
            assert has_page_field and pg_fmt == "upperRoman", (
                f"Sec 3 must continue upperRoman, got fmt={pg_fmt}"
            )
        else:
            assert hdr_text != "", f"Main body Sec {idx} must have a chapter header"
            assert has_page_field and pg_fmt in (None, "decimal"), (
                f"Main body Sec {idx} must use decimal page numbers, got fmt={pg_fmt}"
            )
            if idx == 4:
                assert pg_start == "1", f"Chapter 1 (Sec 4) must restart page numbering at 1, got {pg_start}"

        sec_info.append(
            {
                "sec": idx,
                "header": hdr_text,
                "pg_fmt": pg_fmt,
                "pg_start": pg_start,
                "has_page_field": has_page_field,
            }
        )

    # Embedded figures: 1 CQU cover emblem + 11 report figures (3 BG + 8 MATLAB) => >= 12
    n_shapes = len(doc.inline_shapes)
    if n_shapes < 12:
        raise AssertionError(
            f"Expected >= 12 inline shapes (1 CQU emblem + 3 BG + 8 MATLAB), got {n_shapes}"
        )

    # Numbered OMML equations: exactly 11
    eq_paras = [p for p in doc.paragraphs if p.style.name == "Equation"]
    if len(eq_paras) != 11:
        raise AssertionError(f"Expected 11 numbered OMML equations, got {len(eq_paras)}")
    for k, p in enumerate(eq_paras, 1):
        assert f"({k})" in p.text, f"Equation {k} missing number `({k})`: {p.text!r}"
        assert len(list(p._p.iter(qn("m:oMath")))) >= 1, f"Equation {k} missing OMML node"

    # References: exactly 17, template-compliant (10.5 pt, 20 pt fixed line spacing, 21 pt hanging indent, keep_together)
    ref_paras = [p for p in doc.paragraphs if p.style.name == "References"]
    if len(ref_paras) != 17:
        raise AssertionError(f"Expected 17 reference entries, got {len(ref_paras)}")
    for idx_r, rp in enumerate(ref_paras, 1):
        pf = rp.paragraph_format
        assert pf.line_spacing == docx.shared.Pt(20), f"Ref [{idx_r}] line spacing != 20 pt: {pf.line_spacing}"
        assert pf.left_indent == docx.shared.Pt(21), f"Ref [{idx_r}] left indent != 21 pt: {pf.left_indent}"
        assert pf.first_line_indent == docx.shared.Pt(-21), (
            f"Ref [{idx_r}] hanging indent != -21 pt: {pf.first_line_indent}"
        )
        assert pf.keep_together is True, f"Ref [{idx_r}] keep_together must be True"

    print(
        f"[DOCX OK] {docx_path.name}: {n_secs} sections, {n_shapes} inline shapes, "
        f"{len(eq_paras)} numbered OMML equations, {len(ref_paras)} template-compliant references."
    )
    return sec_info


def verify_pdf_content_and_toc(pdf_path: Path, strict_layout: bool = False) -> list[str]:
    if not pdf_path.is_file():
        raise FileNotFoundError(f"PDF not found: {pdf_path}")

    pdf = pymupdf.open(pdf_path)
    n_pages = len(pdf)
    full_texts: list[str] = []
    page_by_footer: dict[str, int] = {}
    toc_page_idx: int | None = None
    layout_warnings: list[str] = []

    bad_tokens = (
        "$",
        "Error!",
        "!BG:",
        "!MAT:",
        "错误!未定义书签",
        "未找到目录项",
        "待填",
        "XXXX",
        "\ufffd",
        "□",
    )

    for idx, page in enumerate(pdf):
        h = page.rect.height
        txt = page.get_text("text")
        full_texts.append(txt)

        for tok in bad_tokens:
            if tok in txt:
                raise AssertionError(f"PDF page {idx + 1} contains forbidden token {tok!r}")

        txt_norm = norm_ws(txt)
        for banned in BANNED_PDF_TERMS:
            if banned in txt or norm_ws(banned) in txt_norm:
                raise AssertionError(
                    f"PDF page {idx + 1} contains banned internal audit/hype term {banned!r}"
                )

        blocks = page.get_text("blocks")
        hdr_texts = [b[4].strip().replace("\n", " ") for b in blocks if b[3] < 72 and b[4].strip()]
        ftr_texts = [b[4].strip().replace("\n", " ") for b in blocks if b[1] > h - 75 and b[4].strip()]
        body_blocks = [b for b in blocks if 72 <= b[1] <= h - 75 and b[4].strip()]
        body_lines = sum(
            1 for b in body_blocks for ln in b[4].splitlines() if ln.strip()
        )
        n_imgs = len(page.get_images())

        if idx == 0:
            assert not ftr_texts, f"Cover page (P1) must have no footer, got {ftr_texts}"
        else:
            assert len(ftr_texts) == 1, f"P{idx + 1} expected single footer page number, got {ftr_texts}"
            ftr_label = ftr_texts[0].strip()
            page_by_footer[ftr_label] = idx

        # Front-matter header omission on Cover (P1, excluding CQU score box), Division (I), TOC (II)
        hdr_check = [t for t in hdr_texts if not (idx == 0 and "课程成绩" in t)]
        if idx == 0 or (ftr_texts and ftr_texts[0].strip() in ("I", "II")):
            if hdr_check:
                raise AssertionError(
                    f"Front-matter page P{idx + 1} (footer={ftr_texts}) must have NO header, got {hdr_check}"
                )

        if "目    录" in txt or norm_ws(txt).startswith("目录"):
            toc_page_idx = idx

        # Trailing almost-blank page check on Abstract..References (pages after Cover/Division/TOC)
        if idx >= 3 and body_lines < 6:
            msg = (
                f"P{idx + 1:02d} (footer={ftr_texts}, header={hdr_texts}): "
                f"only {body_lines} body lines (images={n_imgs})"
            )
            layout_warnings.append(msg)

    if toc_page_idx is None:
        raise AssertionError("TOC page not found in exported PDF")

    # Parse TOC entries & verify 100% match against actual PDF pages
    toc_text = full_texts[toc_page_idx]
    toc_entries: list[tuple[str, str]] = []
    for raw_ln in toc_text.splitlines():
        ln = raw_ln.strip()
        if not ln or norm_ws(ln) == "目录" or ln in ("I", "II", "III"):
            continue
        m = re.match("^(.*?)[\\.\\s\u2026\\t]+([IVXLCDM]+|\\d+)$", ln)
        if m:
            title = m.group(1).rstrip(". \t\u2026").strip()
            pg_lbl = m.group(2).strip()
            if title:
                toc_entries.append((title, pg_lbl))

    if len(toc_entries) < 12:
        raise AssertionError(f"Expected >= 12 TOC entries, parsed only {len(toc_entries)}: {toc_entries}")

    for title, pg_lbl in toc_entries:
        if pg_lbl not in page_by_footer:
            raise AssertionError(f"TOC entry {title!r} points to non-existent page label {pg_lbl!r}")
        target_idx = page_by_footer[pg_lbl]
        target_norm = norm_ws(full_texts[target_idx])
        title_norm = norm_ws(title)
        if title_norm not in target_norm:
            raise AssertionError(
                f"TOC mismatch: {title!r} lists page {pg_lbl!r} (PDF P{target_idx + 1}), "
                f"but heading not found on that page!"
            )

    all_text = "\n".join(full_texts)
    all_norm = norm_ws(all_text)

    # All 11 figure captions
    for k in range(1, 12):
        if f"图{k}" not in all_norm:
            raise AssertionError(f"Figure caption `图 {k}` missing in PDF")

    # Required background attributions
    for req_attr in ("NASA", "Project Kei", "Defencie Nederlands", "CC BY-SA 4.0"):
        if req_attr not in all_text:
            raise AssertionError(f"Required background attribution {req_attr!r} missing in PDF")

    refs_pages = [t for t in full_texts if "\n[1]" in t or "\n[14]" in t or "参考文献" in t.splitlines()[:3]]
    refs_text = "\n".join(refs_pages) if refs_pages else all_text

    # Reference [7] (张贤达, 2015, NOT 2024)
    m_ref7 = re.search(r"^\[7\]\s+[^\n]*(?:\n(?!\[\d+\])[^\n]*)*", refs_text, re.MULTILINE)
    if not m_ref7:
        raise AssertionError("Reference [7] not found in PDF bibliography")
    ref7_block = m_ref7.group(0)
    if "张贤达" not in ref7_block or "2015" not in ref7_block or "2024" in ref7_block:
        raise AssertionError(f"Reference [7] must cite 张贤达 2015 (not 2024), got: {ref7_block!r}")

    # Reference [10] (Honig & Xiao)
    m_ref10 = re.search(r"^\[10\]\s+[^\n]*(?:\n(?!\[\d+\])[^\n]*)*", refs_text, re.MULTILINE)
    if not m_ref10:
        raise AssertionError("Reference [10] not found in PDF bibliography")
    ref10_block = m_ref10.group(0)
    if "honig" not in ref10_block.lower() or "xiao" not in ref10_block.lower():
        raise AssertionError(f"Reference [10] must cite Honig & Xiao, got: {ref10_block!r}")

    # Key numerical headline baselines
    for headline in ("96.2%", "99.9%", "94.7%", "0.0653%"):
        if headline not in all_text:
            raise AssertionError(f"Key numerical baseline {headline!r} missing in PDF text")

    pdf.close()

    if layout_warnings:
        print("[LAYOUT WARNING] Pages with < 6 body lines detected (check for almost-blank trailing pages):")
        for w in layout_warnings:
            print(f"  - {w}")
        if strict_layout:
            raise AssertionError(
                f"Strict layout check failed: {len(layout_warnings)} page(s) have < 6 body lines."
            )
    else:
        print("[LAYOUT OK] Zero pages with < 6 body lines (no almost-blank trailing chapter pages).")

    print(
        f"[PDF OK] {pdf_path.name}: {n_pages} pages, {len(toc_entries)} TOC entries 100% matched, "
        "zero stray tokens, zero banned terms, 11 figure captions, all CC BY-SA 4.0 / NASA "
        "attributions, [7]=2015, [10]=Honig & Xiao verified."
    )
    return layout_warnings


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--docx", type=Path, default=DEFAULT_DOCX)
    parser.add_argument("--pdf", type=Path, default=DEFAULT_PDF)
    parser.add_argument("--data-dir", type=Path, default=DEFAULT_DATA_DIR)
    parser.add_argument("--matlab-res-dir", type=Path, default=DEFAULT_MATLAB_RES_DIR)
    parser.add_argument("--matlab-in-dir", type=Path, default=DEFAULT_MATLAB_IN_DIR)
    parser.add_argument("--mat-dir", type=Path, default=DEFAULT_MAT_FIG_DIR)
    parser.add_argument(
        "--numerics-only",
        action="store_true",
        help="Verify only Python + v3 MATLAB numerical baselines (before DOCX/PDF build).",
    )
    parser.add_argument(
        "--strict-layout",
        action="store_true",
        help="Treat any body page with < 6 lines as a hard verification failure.",
    )
    args = parser.parse_args()

    verify_numerical_baselines(args.data_dir, args.matlab_res_dir, args.matlab_in_dir)
    if not args.numerics_only:
        verify_matlab_figures(args.mat_dir)
        verify_docx_structure(args.docx)
        verify_pdf_content_and_toc(args.pdf, strict_layout=args.strict_layout)
    print("\nALL V3.1 VERIFICATION CHECKS PASSED.")


if __name__ == "__main__":
    main()
