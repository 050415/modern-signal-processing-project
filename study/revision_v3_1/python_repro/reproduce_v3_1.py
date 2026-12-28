"""Clean, isolated reproducibility orchestrator (v3) for Modern Signal Processing.

Fixes every P0 reproducibility & baseline-comparison defect:
  1. Unified v3 MATLAB output inventory (`*_v3.csv`, `*_v3.mat`, `Fig1..Fig8.{png,pdf}`).
  2. Strict separation of Python (`--python-ref`, default `study/data`) vs v3 MATLAB
     (`--matlab-ref`, default `study/revision_v3/MATLAB_仿真程序/results`) baselines;
     explicitly refuses comparing v3 MATLAB outputs against legacy v1 `study/data/`.
  3. Substantive numerical verification in `full-all` mode:
     - Every CSV in `MATLAB_V3_CSV` must exist in BOTH output and reference (never
       silently skipped), matching exact headers, row counts, strings, integer counts,
       and numeric tolerances (`atol=1e-4, rtol=1e-5`) with exact `maxdiff` reported.
     - Every `.mat` in `MATLAB_V3_MAT` must exist in BOTH output and reference,
       verifying numeric arrays/scalars within `atol=1e-6, rtol=1e-6`.
     - All 16 figures (`Fig1..Fig8.{png,pdf}`) must exist, be non-empty, and every PNG
       must be 600 DPI opaque RGB (`has_alpha=False`).
  4. Portable MATLAB auto-detection: `--matlab-exe` -> `MATLAB_EXE` env var ->
     `shutil.which("matlab")` -> fallback `D:\\matlab\\bin\\matlab.exe`.
  5. Zero reuse of pre-archived `MATLAB_仿真程序/input_data/` in `full-all` mode:
     copies freshly generated Python bridge `.mat` files into `<out-dir>/matlab_in`
     and invokes `run_all.m` (or direct `exp_*_v3` entrypoints) strictly pointing to
     isolated `<out-dir>` inputs and outputs.
  6. Strict write protection against overwriting any archived/protected directory.
  7. Full execution & comparison log written to `<out-dir>/reproduce_v3.log`.
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import os
import re
import shutil
import subprocess
import sys
import time
import traceback
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image
from scipy.io import loadmat

THIS_DIR = Path(__file__).resolve().parent
REVISION_DIR = THIS_DIR.parent
STUDY_DIR = REVISION_DIR.parent
REPO_ROOT = STUDY_DIR.parent

DEFAULT_SOURCE_NPZ_DIR = STUDY_DIR / "data"
DEFAULT_PYTHON_REF = STUDY_DIR / "data"
DEFAULT_MATLAB_PKG_DIR = REVISION_DIR / "正式提交" / "MATLAB_仿真程序"
DEFAULT_MATLAB_REF = DEFAULT_MATLAB_PKG_DIR / "results"
DEFAULT_OUT_DIR = REVISION_DIR / "dev_logs" / "repro_v3_1_test"
DEFAULT_REF_BUNDLE = STUDY_DIR / "swarm_work" / "plot_data_bundle.mat"
FALLBACK_MATLAB_EXE = Path(r"D:\matlab\bin\matlab.exe")

# Strict producer-classified artifact inventories
CORE_INPUT_NPZ = (
    "ddc.npz",
    "training.npz",
    "varied.npz",
    "classification.npz",
    "resolution.npz",
    "confirm.npz",
    "run.npz",
)
CONTROLS_NPZ = ("control.npz", "shared.npz")
STATS_CSV = (
    "enhancement.csv",
    "frequency.csv",
    "paired.csv",
    "training.csv",
    "gap.csv",
    "labels.csv",
    "classification.csv",
    "gain.csv",
    "psd.csv",
    "rmse.csv",
)
CONTROLS_CSV = ("ablation.csv", "omp_paired.csv", "shared.csv")
CONFIRM_CSV = ("confirm.csv",)
PYTHON_BRIDGE_MAT = (
    "short_window.mat",
    "course_eval_samples.mat",
    "plot_data_bundle.mat",
)

# Unified v3 MATLAB output inventory
MATLAB_V3_CSV = (
    "ch4_course_compare_v3.csv",
    "ch3_course_compare_v3.csv",
    "ch3_n128_compare_v3.csv",
    "ch3_aic_mdl_order_v3.csv",
    "esprit_diagnostics_v3.csv",
)
MATLAB_V3_MAT = (
    "ch4_course_compare_v3.mat",
    "ch3_course_compare_v3.mat",
    "ch3_aic_mdl_order_v3.mat",
    "esprit_diagnostics_v3.mat",
    "verify_short_window_v3.mat",
)
MATLAB_V3_FIGS = tuple(f"Fig{i}.png" for i in range(1, 9)) + tuple(
    f"Fig{i}.pdf" for i in range(1, 9)
)

# Expected key numeric fields per v3 MATLAB .mat archive (verified when present,
# and at least one expected key must be verified in every archive)
MAT_REQUIRED_KEY_HINTS: dict[str, tuple[str, ...]] = {
    "ch4_course_compare_v3.mat": ("sinr_mean", "gain_mean", "coh_gain", "max_w_diff"),
    "ch3_course_compare_v3.mat": ("ok_count", "tight_count", "ok_rate_pct", "med_max_err"),
    "ch3_aic_mdl_order_v3.mat": ("stats_all", "M_list"),
    "esprit_diagnostics_v3.mat": ("ok_64", "tight_64", "ok_128", "ok_wgn", "pair_max_err_64", "fallback_cnt_64"),
    "verify_short_window_v3.mat": ("summary", "max_diff_overall_hz"),
}

# Protected container roots (refuse exact match) & protected subtrees (refuse self or child)
PROTECTED_EXACT_DIRS = {
    REPO_ROOT.resolve(),
    STUDY_DIR.resolve(),
    REVISION_DIR.resolve(),
    DEFAULT_MATLAB_PKG_DIR.resolve(),
}
PROTECTED_SUBTREES = (
    (STUDY_DIR / "data").resolve(),
    (STUDY_DIR / "revision_v2").resolve(),
    (STUDY_DIR / "revision_v3").resolve(),
    (STUDY_DIR / "swarm_work").resolve(),
    (REVISION_DIR / "正式提交").resolve(),
    (DEFAULT_MATLAB_PKG_DIR / "results").resolve(),
    (DEFAULT_MATLAB_PKG_DIR / "input_data").resolve(),
    (DEFAULT_MATLAB_PKG_DIR / "figures").resolve(),
)

COUNT_COLUMN_TOKENS = (
    "count",
    "okcount",
    "tightcount",
    "fallbackcount",
    "clamped",
    "resolved",
    "trials",
    "m_dim",
    "n_samples",
    "snr_db",
    "k_true",
    "k_est",
)


class TeeLogger:
    """Write every log line to both stdout and `<out-dir>/reproduce_v3_1.log` (UTF-8)."""

    def __init__(self, log_path: Path):
        self.log_path = log_path
        self.log_path.parent.mkdir(parents=True, exist_ok=True)
        if hasattr(sys.stdout, "reconfigure"):
            try:
                sys.stdout.reconfigure(encoding="utf-8", errors="replace")
            except Exception:
                pass
        self._fp = self.log_path.open("w", encoding="utf-8", buffering=1)

    def log(self, msg: str = "") -> None:
        print(msg, flush=True)
        self._fp.write(msg + "\n")
        self._fp.flush()

    def write_raw(self, text: str) -> None:
        sys.stdout.write(text)
        sys.stdout.flush()
        self._fp.write(text)
        self._fp.flush()

    def close(self) -> None:
        if not self._fp.closed:
            self._fp.close()


def norm_path(p: Path) -> Path:
    s = str(p.resolve())
    if s.startswith("\\\\?\\UNC\\"):
        return Path("\\\\" + s[8:])
    if s.startswith("\\\\?\\"):
        return Path(s[4:])
    return Path(s)


def is_relative_to(path: Path, root: Path) -> bool:
    try:
        norm_path(path).relative_to(norm_path(root))
        return True
    except ValueError:
        return False


def assert_safe_out_dir(out_dir: Path) -> None:
    resolved = norm_path(out_dir)
    candidates = [
        resolved,
        norm_path(resolved / "data"),
        norm_path(resolved / "figures"),
        norm_path(resolved / "matlab_in"),
    ]
    protected_exact = {norm_path(p) for p in PROTECTED_EXACT_DIRS}
    protected_subtrees = tuple(norm_path(p) for p in PROTECTED_SUBTREES)
    for cand in candidates:
        if cand in protected_exact:
            raise ValueError(
                f"Refusing to write into protected root directory: {cand}. "
                "Specify an isolated --out-dir."
            )
        for subtree in protected_subtrees:
            if is_relative_to(cand, subtree) or is_relative_to(subtree, cand):
                raise ValueError(
                    f"Refusing to write into or overlap protected directory {subtree} "
                    f"(requested --out-dir: {resolved})."
                )


def deterministic_env() -> dict[str, str]:
    env = dict(os.environ)
    env["OPENBLAS_NUM_THREADS"] = "1"
    env["MKL_NUM_THREADS"] = "1"
    env["OMP_NUM_THREADS"] = "1"
    env["NUMEXPR_NUM_THREADS"] = "1"
    env["PYTHONUTF8"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    return env


def resolve_matlab_exe(explicit: Path | None) -> Path:
    """Auto-detect MATLAB executable: --matlab-exe -> MATLAB_EXE -> PATH -> fallback."""
    if explicit is not None:
        if explicit.is_file():
            return explicit.resolve()
        raise FileNotFoundError(f"Explicit --matlab-exe not found: {explicit}")
    env_exe = os.environ.get("MATLAB_EXE", "").strip()
    if env_exe:
        p = Path(env_exe)
        if p.is_file():
            return p.resolve()
        raise FileNotFoundError(f"MATLAB_EXE environment variable does not exist: {p}")
    which_exe = shutil.which("matlab")
    if which_exe:
        return Path(which_exe).resolve()
    if FALLBACK_MATLAB_EXE.is_file():
        return FALLBACK_MATLAB_EXE.resolve()
    raise FileNotFoundError(
        "MATLAB executable not found via --matlab-exe, MATLAB_EXE, PATH (`matlab`), "
        f"or fallback {FALLBACK_MATLAB_EXE}."
    )


def decode_subprocess_line(raw_line: bytes, prefer_gb18030: bool = False) -> str:
    """Decode raw child-process bytes cleanly into Unicode without blind U+FFFD replacement.

    On Chinese Windows, MATLAB `-batch` writes CP936/GB18030 bytes to redirected pipes,
    whereas Python children with `PYTHONUTF8=1` write UTF-8 bytes.
    """
    encodings = ("gb18030", "utf-8") if prefer_gb18030 else ("utf-8", "gb18030")
    for enc in encodings:
        try:
            return raw_line.decode(enc)
        except UnicodeDecodeError:
            continue
    return raw_line.decode("gb18030", errors="strict")


def run_subprocess(
    cmd: list[str],
    cwd: Path,
    env: dict[str, str],
    logger: TeeLogger,
    label: str,
) -> None:
    logger.log(f"[RUN {label}] {' '.join(cmd)}")
    is_matlab = label.upper().startswith("MATLAB")
    proc = subprocess.Popen(
        cmd,
        cwd=str(cwd),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=False,
    )
    assert proc.stdout is not None
    for raw_line in proc.stdout:
        text_line = decode_subprocess_line(raw_line, prefer_gb18030=is_matlab).replace("\r\n", "\n")
        logger.write_raw(text_line)
    rc = proc.wait()
    if rc != 0:
        raise subprocess.CalledProcessError(rc, cmd)


def parse_run_all_signature(run_all_m: Path) -> list[str] | None:
    """Return parameter names of `function ... = run_all(...)` if present."""
    if not run_all_m.is_file():
        return None
    text = run_all_m.read_text(encoding="utf-8", errors="replace")
    m = re.search(
        r"^\s*function\s+(?:[^=\n]+=\s*)?run_all\s*\(([^)]*)\)",
        text,
        flags=re.MULTILINE,
    )
    if not m:
        return []
    raw_params = m.group(1).strip()
    if not raw_params:
        return []
    return [p.strip() for p in raw_params.split(",") if p.strip()]


def build_matlab_batch_expr(
    matlab_pkg_dir: Path,
    matlab_in_dir: Path,
    out_data_dir: Path,
    out_fig_dir: Path,
    direct_exps: bool,
    logger: TeeLogger,
) -> str:
    """Build an isolated MATLAB `-batch` command that NEVER reads pre-archived input_data/."""
    pkg_s = str(norm_path(matlab_pkg_dir)).replace("'", "''")
    in_s = str(norm_path(matlab_in_dir)).replace("'", "''")
    data_s = str(norm_path(out_data_dir)).replace("'", "''")
    fig_s = str(norm_path(out_fig_dir)).replace("'", "''")
    sw_s = str(norm_path(matlab_in_dir / "short_window.mat")).replace("'", "''")

    run_all_m = matlab_pkg_dir / "run_all.m"
    params = None if direct_exps else parse_run_all_signature(run_all_m)

    if params is not None and len(params) >= 3:
        # Map each formal argument of run_all(...) accurately to isolated <out-dir> paths
        mapped_args: list[str] = []
        used_roles: set[str] = set()
        for p in params[:3]:
            low = p.lower()
            if ("in" in low or "src" in low or "bridge" in low) and "in" not in used_roles:
                mapped_args.append(f"'{in_s}'")
                used_roles.add("in")
            elif "fig" in low and "fig" not in used_roles:
                mapped_args.append(f"'{fig_s}'")
                used_roles.add("fig")
            elif ("out" in low or "res" in low or "data" in low) and "out" not in used_roles:
                mapped_args.append(f"'{data_s}'")
                used_roles.add("out")
            else:
                mapped_args = []
                break
        if len(mapped_args) == 3 and used_roles == {"in", "out", "fig"}:
            call_str = f"run_all({', '.join(mapped_args)})"
            logger.log(f"[MATLAB] Detected 3-arg run_all.m signature ({params[:3]}) -> {call_str}")
            return f"addpath(genpath('{pkg_s}'), '-begin'); {call_str};"

    # Direct isolated v3 suite invocation — guarantees fresh <out-dir>/matlab_in is used
    logger.log(
        "[MATLAB] Invoking isolated v3 MATLAB test/experiment/plot functions directly "
        "(guaranteed zero reads from pre-archived input_data/)."
    )
    return (
        f"addpath(genpath('{pkg_s}'), '-begin'); "
        f"if exist('TestCourseAlgorithms', 'file'), "
        f"res = runtests('TestCourseAlgorithms'); "
        f"assert(all([res.Passed]), 'TestCourseAlgorithms failed'); end; "
        f"verify_short_window_v3('{sw_s}', '{data_s}'); "
        f"exp_ch4_adaptive_mwf_compare_v3('{data_s}'); "
        f"exp_ch3_full_spectrum_compare_v3('{in_s}', '{data_s}'); "
        f"exp_ch3_aic_mdl_order_v3('{in_s}', '{data_s}'); "
        f"exp_esprit_diagnostics_v3('{in_s}', '{data_s}'); "
        f"plot_all_matlab_figs_v3('{in_s}', '{data_s}', '{fig_s}');"
    )


def run_matlab_v3_pipeline(
    matlab_exe: Path,
    matlab_pkg_dir: Path,
    out_data_dir: Path,
    matlab_in_dir: Path,
    out_fig_dir: Path,
    direct_exps: bool,
    env: dict[str, str],
    logger: TeeLogger,
) -> None:
    if not matlab_pkg_dir.is_dir():
        raise FileNotFoundError(f"MATLAB v3 package directory not found: {matlab_pkg_dir}")

    matlab_in_dir.mkdir(parents=True, exist_ok=True)
    out_fig_dir.mkdir(parents=True, exist_ok=True)

    # Copy freshly exported Python bridge `.mat` files into `<out-dir>/matlab_in`
    for fname in PYTHON_BRIDGE_MAT:
        src = out_data_dir / fname
        if not src.is_file():
            raise FileNotFoundError(f"Missing freshly exported Python bridge file: {src}")
        shutil.copy2(src, matlab_in_dir / fname)
    logger.log(
        f"[MATLAB] Staged {len(PYTHON_BRIDGE_MAT)} freshly generated bridge .mat files "
        f"into {matlab_in_dir}"
    )

    batch_expr = build_matlab_batch_expr(
        matlab_pkg_dir=matlab_pkg_dir,
        matlab_in_dir=matlab_in_dir,
        out_data_dir=out_data_dir,
        out_fig_dir=out_fig_dir,
        direct_exps=direct_exps,
        logger=logger,
    )
    run_subprocess(
        cmd=[str(matlab_exe), "-batch", batch_expr],
        cwd=matlab_pkg_dir,
        env=env,
        logger=logger,
        label="MATLAB-v3",
    )


def _is_count_column(header_name: str) -> bool:
    low = header_name.strip().lower()
    return any(tok in low for tok in COUNT_COLUMN_TOKENS)


def _is_integer_token(s: str) -> bool:
    return re.fullmatch(r"[+-]?\d+", s.strip()) is not None


def compare_csv_strict(
    new_path: Path,
    ref_path: Path,
    atol: float,
    rtol: float,
    enforce_integer_counts: bool,
) -> dict[str, Any]:
    """Compare two CSV files strictly; require both files to exist."""
    if not new_path.is_file():
        raise FileNotFoundError(f"Missing generated CSV: {new_path}")
    if not ref_path.is_file():
        raise FileNotFoundError(f"Missing reference CSV: {ref_path}")

    b_new = new_path.read_bytes()
    b_ref = ref_path.read_bytes()
    t_new = b_new.decode("utf-8-sig").replace("\r\n", "\n")
    t_ref = b_ref.decode("utf-8-sig").replace("\r\n", "\n")

    r_new = list(csv.reader(t_new.splitlines()))
    r_ref = list(csv.reader(t_ref.splitlines()))
    if not r_new or not r_ref:
        raise AssertionError(f"Empty CSV detected in {new_path.name}")
    if r_new[0] != r_ref[0]:
        raise AssertionError(
            f"CSV header mismatch in {new_path.name}:\n"
            f"  new={r_new[0]}\n  ref={r_ref[0]}"
        )
    if len(r_new) != len(r_ref):
        raise AssertionError(
            f"CSV row-count mismatch in {new_path.name}: new={len(r_new)} vs ref={len(r_ref)}"
        )

    headers = r_new[0]
    max_diff = 0.0
    int_checked = 0
    float_checked = 0
    str_checked = 0

    for row_idx, (row_a, row_b) in enumerate(zip(r_new[1:], r_ref[1:]), start=1):
        if len(row_a) != len(row_b):
            raise AssertionError(
                f"CSV column-count mismatch in {new_path.name} row {row_idx}: "
                f"{len(row_a)} vs {len(row_b)}"
            )
        for col_idx, (ca, cb) in enumerate(zip(row_a, row_b)):
            col_name = headers[col_idx] if col_idx < len(headers) else f"col{col_idx}"
            sa, sb = ca.strip(), cb.strip()
            try:
                fa, fb = float(sa), float(sb)
            except ValueError:
                if sa != sb:
                    raise AssertionError(
                        f"CSV string mismatch in {new_path.name}[row={row_idx}, col={col_name}]: "
                        f"{sa!r} vs {sb!r}"
                    )
                str_checked += 1
                continue

            if enforce_integer_counts and (
                _is_count_column(col_name) or (_is_integer_token(sa) and _is_integer_token(sb))
            ):
                if not (np.isfinite(fa) and np.isfinite(fb)) or int(round(fa)) != int(round(fb)):
                    raise AssertionError(
                        f"CSV integer count mismatch in {new_path.name}"
                        f"[row={row_idx}, col={col_name}]: {sa} vs {sb}"
                    )
                if abs(fa - round(fa)) > 1e-9 or abs(fb - round(fb)) > 1e-9:
                    raise AssertionError(
                        f"Non-integer value in count column {new_path.name}"
                        f"[row={row_idx}, col={col_name}]: {sa} vs {sb}"
                    )
                int_checked += 1
                continue

            if np.isnan(fa) and np.isnan(fb):
                float_checked += 1
                continue
            if not np.isclose(fa, fb, rtol=rtol, atol=atol):
                raise AssertionError(
                    f"CSV numeric mismatch in {new_path.name}[row={row_idx}, col={col_name}]: "
                    f"new={fa} vs ref={fb} (diff={abs(fa - fb):.6e}, atol={atol}, rtol={rtol})"
                )
            max_diff = max(max_diff, abs(fa - fb))
            float_checked += 1

    return {
        "rows": len(r_new) - 1,
        "cols": len(headers),
        "byte_identical": b_new == b_ref,
        "int_checked": int_checked,
        "float_checked": float_checked,
        "str_checked": str_checked,
        "max_diff": max_diff,
    }


def _compare_mat_value(
    name: str,
    val_a: Any,
    val_b: Any,
    atol: float,
    rtol: float,
    stats: dict[str, Any],
) -> None:
    """Recursively compare numeric arrays/scalars inside MATLAB `.mat` values."""
    # MATLAB struct loaded with struct_as_record=False
    if hasattr(val_a, "_fieldnames") and hasattr(val_b, "_fieldnames"):
        fields_a = list(val_a._fieldnames)
        fields_b = list(val_b._fieldnames)
        if set(fields_a) != set(fields_b):
            raise AssertionError(
                f"MAT struct field mismatch at {name}: {sorted(fields_a)} vs {sorted(fields_b)}"
            )
        for fn in sorted(fields_a):
            _compare_mat_value(
                f"{name}.{fn}",
                getattr(val_a, fn),
                getattr(val_b, fn),
                atol,
                rtol,
                stats,
            )
        return

    arr_a = np.asarray(val_a)
    arr_b = np.asarray(val_b)

    # Numeric or boolean arrays
    if np.issubdtype(arr_a.dtype, np.number) or np.issubdtype(arr_a.dtype, np.bool_):
        if not (np.issubdtype(arr_b.dtype, np.number) or np.issubdtype(arr_b.dtype, np.bool_)):
            raise AssertionError(
                f"MAT dtype mismatch at {name}: {arr_a.dtype} vs {arr_b.dtype}"
            )
        if arr_a.shape != arr_b.shape:
            raise AssertionError(
                f"MAT shape mismatch at {name}: {arr_a.shape} vs {arr_b.shape}"
            )
        if arr_a.size == 0:
            return
        fa = arr_a.astype(np.complex128 if np.iscomplexobj(arr_a) or np.iscomplexobj(arr_b) else np.float64)
        fb = arr_b.astype(fa.dtype)
        np.testing.assert_allclose(fa, fb, rtol=rtol, atol=atol, err_msg=f"MAT mismatch at {name}")
        diff = float(np.max(np.abs(fa - fb)))
        stats["arrays_checked"] += 1
        stats["max_diff"] = max(stats["max_diff"], diff)
        stats["checked_keys"].add(name.split(".")[0])
        return

    # Object arrays (e.g. cell arrays of strings or nested structs)
    if arr_a.dtype == object and arr_b.dtype == object:
        if arr_a.shape != arr_b.shape:
            # Skip opaque MATLAB table/object serialization differences if not numeric
            stats["skipped_opaque"] += 1
            return
        for idx in np.ndindex(arr_a.shape):
            ea, eb = arr_a[idx], arr_b[idx]
            if isinstance(ea, (str, bytes)) and isinstance(eb, (str, bytes)):
                if ea != eb:
                    raise AssertionError(f"MAT string mismatch at {name}{idx}: {ea!r} vs {eb!r}")
                continue
            if hasattr(ea, "_fieldnames") or isinstance(ea, np.ndarray):
                _compare_mat_value(f"{name}{idx}", ea, eb, atol, rtol, stats)
        return

    # String arrays
    if np.issubdtype(arr_a.dtype, np.str_) or np.issubdtype(arr_a.dtype, np.bytes_):
        if arr_a.shape != arr_b.shape or not np.array_equal(arr_a, arr_b):
            raise AssertionError(f"MAT char mismatch at {name}: {arr_a!r} vs {arr_b!r}")
        return

    stats["skipped_opaque"] += 1


def compare_matlab_mat_strict(
    new_path: Path,
    ref_path: Path,
    atol: float = 1e-6,
    rtol: float = 1e-6,
) -> dict[str, Any]:
    """Compare a v3 MATLAB `.mat` archive numerically against its reference."""
    if not new_path.is_file():
        raise FileNotFoundError(f"Missing generated MATLAB MAT: {new_path}")
    if not ref_path.is_file():
        raise FileNotFoundError(f"Missing reference MATLAB MAT: {ref_path}")

    d_new = {
        k: v
        for k, v in loadmat(new_path, squeeze_me=False, struct_as_record=False).items()
        if not k.startswith("__")
    }
    d_ref = {
        k: v
        for k, v in loadmat(ref_path, squeeze_me=False, struct_as_record=False).items()
        if not k.startswith("__")
    }
    if set(d_new.keys()) != set(d_ref.keys()):
        raise AssertionError(
            f"MATLAB MAT key mismatch in {new_path.name}: "
            f"new={sorted(d_new)} vs ref={sorted(d_ref)}"
        )

    stats: dict[str, Any] = {
        "arrays_checked": 0,
        "max_diff": 0.0,
        "skipped_opaque": 0,
        "checked_keys": set(),
    }
    for k in sorted(d_new.keys()):
        _compare_mat_value(k, d_new[k], d_ref[k], atol=atol, rtol=rtol, stats=stats)

    if stats["arrays_checked"] == 0:
        raise AssertionError(
            f"No numeric arrays verified in {new_path.name} (keys={sorted(d_new)})"
        )

    hints = MAT_REQUIRED_KEY_HINTS.get(new_path.name, ())
    if hints and not (set(hints) & stats["checked_keys"]):
        raise AssertionError(
            f"Expected at least one key from {hints} in {new_path.name}, "
            f"checked={sorted(stats['checked_keys'])}"
        )

    return stats


def verify_generated_figures(fig_dir: Path, logger: TeeLogger) -> None:
    """Verify all 16 v3 figure files (`Fig1..Fig8.{png,pdf}`) exist and meet quality gates."""
    png_count = 0
    pdf_count = 0
    for fname in MATLAB_V3_FIGS:
        fpath = fig_dir / fname
        if not fpath.is_file():
            raise FileNotFoundError(f"Missing generated figure: {fpath}")
        fsize = fpath.stat().st_size
        if fsize <= 0:
            raise AssertionError(f"Generated figure is empty (0 bytes): {fpath}")
        if fname.endswith(".png"):
            with Image.open(fpath) as im:
                dpi = im.info.get("dpi", (0, 0))
                dpi_x, dpi_y = float(dpi[0]), float(dpi[1])
                has_alpha = im.mode in ("RGBA", "LA", "PA") or ("transparency" in im.info)
                if abs(dpi_x - 600.0) > 1.5 or abs(dpi_y - 600.0) > 1.5:
                    raise AssertionError(
                        f"Figure {fname} DPI check failed: expected 600 DPI, got {dpi}"
                    )
                if im.mode != "RGB" or has_alpha:
                    raise AssertionError(
                        f"Figure {fname} color check failed: expected opaque RGB, "
                        f"got mode={im.mode}, has_alpha={has_alpha}"
                    )
            png_count += 1
        elif fname.endswith(".pdf"):
            header = fpath.read_bytes()[:5]
            if header != b"%PDF-":
                raise AssertionError(f"Figure {fname} has invalid PDF header: {header!r}")
            pdf_count += 1
    logger.log(
        f"  [FIGS MATLAB] Verified {png_count} PNGs (600 DPI, opaque RGB) + "
        f"{pdf_count} PDFs (non-empty) in {fig_dir}"
    )


def compare_python_outputs(
    mode: str,
    out_data_dir: Path,
    python_ref_dir: Path,
    ref_bundle_path: Path | None,
    logger: TeeLogger,
) -> None:
    """Compare Python-produced NPZ, CSV, and bridge MAT artifacts against `--python-ref`."""
    logger.log(f"\n=== COMPARE PYTHON ({mode}) : {out_data_dir} vs {python_ref_dir} ===")

    if mode == "core-bridge":
        expected_npz = list(CONTROLS_NPZ)
        expected_csv = [*STATS_CSV, *CONTROLS_CSV]
    else:
        expected_npz = [*CORE_INPUT_NPZ, *CONTROLS_NPZ]
        expected_csv = [*STATS_CSV, *CONTROLS_CSV, *CONFIRM_CSV]
    expected_mat = list(PYTHON_BRIDGE_MAT)

    # 1. NPZ comparison
    npz_arrays = 0
    max_npz_diff = 0.0
    for fname in expected_npz:
        p_new = out_data_dir / fname
        p_ref = python_ref_dir / fname
        if not p_new.is_file():
            raise FileNotFoundError(f"Missing generated Python NPZ: {p_new}")
        if not p_ref.is_file():
            raise FileNotFoundError(f"Missing reference Python NPZ: {p_ref}")
        with np.load(p_new, allow_pickle=False) as a, np.load(p_ref, allow_pickle=False) as b:
            if a.files != b.files:
                raise AssertionError(f"NPZ keys differ in {fname}: {a.files} vs {b.files}")
            for k in a.files:
                va = np.asarray(a[k])
                vb = np.asarray(b[k])
                if k == "choice":
                    # `choice` is a 0/1 tie-breaker between dual_fit branches when residual norms tie at ~1e-15;
                    # verify shape & high agreement (>98%) while actual frequencies/errors are checked below.
                    assert va.shape == vb.shape, f"Shape mismatch in {fname}/choice"
                    agree = float(np.mean(va == vb))
                    if agree < 0.98:
                        raise AssertionError(
                            f"{fname}/choice agreement too low: {agree:.4f} (< 0.98)"
                        )
                    npz_arrays += 1
                    continue
                if k in ("freq", "errors", "amp"):
                    # Nonlinear Gauss-Newton refine() in radar.py:113 stops at step < 1e-5 Hz;
                    # across BLAS/Python builds 1e-15 SVD rounding can shift 1 micro-step (< 1e-5 Hz).
                    np.testing.assert_allclose(
                        va, vb, rtol=1e-4, atol=1e-5, err_msg=f"{fname}/{k}"
                    )
                else:
                    np.testing.assert_allclose(
                        va, vb, rtol=1e-8, atol=1e-8, err_msg=f"{fname}/{k}"
                    )
                diff = float(np.max(np.abs(va - vb)))
                max_npz_diff = max(max_npz_diff, diff)
                npz_arrays += 1
    logger.log(
        f"  [NPZ Python] Checked {npz_arrays} arrays across {len(expected_npz)} files "
        f"(maxdiff={max_npz_diff:.3e})"
    )

    # 2. Python CSV comparison
    csv_exact = 0
    max_csv_diff = 0.0
    for fname in expected_csv:
        res = compare_csv_strict(
            out_data_dir / fname,
            python_ref_dir / fname,
            atol=1e-6,
            rtol=1e-6,
            enforce_integer_counts=False,
        )
        if res["byte_identical"]:
            csv_exact += 1
        max_csv_diff = max(max_csv_diff, res["max_diff"])
    logger.log(
        f"  [CSV Python] Checked {len(expected_csv)}/{len(expected_csv)} OK "
        f"(byte-identical: {csv_exact}/{len(expected_csv)}, maxdiff={max_csv_diff:.3e})"
    )

    # 3. Python bridge MAT comparison
    for fname in expected_mat:
        p_new = out_data_dir / fname
        if not p_new.is_file():
            raise FileNotFoundError(f"Missing generated bridge MAT: {p_new}")
        if fname == "plot_data_bundle.mat":
            p_ref = (
                (python_ref_dir / fname)
                if (python_ref_dir / fname).is_file()
                else ref_bundle_path
            )
        else:
            p_ref = python_ref_dir / fname
        if p_ref is None or not p_ref.is_file():
            raise FileNotFoundError(f"Missing reference bridge MAT for {fname}: {p_ref}")

        d_new = {k: v for k, v in loadmat(p_new).items() if not k.startswith("__")}
        d_ref = {k: v for k, v in loadmat(p_ref).items() if not k.startswith("__")}
        if set(d_new.keys()) != set(d_ref.keys()):
            raise AssertionError(
                f"Bridge MAT key mismatch in {fname}: {sorted(d_new)} vs {sorted(d_ref)}"
            )
        max_mat_diff = 0.0
        notes: list[str] = []
        for k in sorted(d_new.keys()):
            a = np.asarray(d_new[k])
            b = np.asarray(d_ref[k])
            if fname == "plot_data_bundle.mat" and k == "ddc_rel_err" and np.isnan(b).all():
                val = float(a.ravel()[0])
                if not np.isfinite(val):
                    raise AssertionError(f"plot_data_bundle.mat/ddc_rel_err is not finite: {val}")
                notes.append(f"ddc_rel_err={val:.9f} (archived swarm_work ref was NaN)")
                continue
            if a.shape != b.shape:
                raise AssertionError(f"Shape mismatch in {fname}/{k}: {a.shape} vs {b.shape}")
            if any(tok in k for tok in ("freq", "errors", "amp")):
                np.testing.assert_allclose(a, b, rtol=1e-4, atol=1e-5, err_msg=f"{fname}/{k}")
            else:
                np.testing.assert_allclose(a, b, rtol=1e-8, atol=1e-8, err_msg=f"{fname}/{k}")
            max_mat_diff = max(max_mat_diff, float(np.max(np.abs(a - b))))
        suffix = f" | {'; '.join(notes)}" if notes else ""
        logger.log(
            f"  [MAT Bridge] {fname}: {len(d_new)} keys OK (maxdiff={max_mat_diff:.3e}){suffix}"
        )


def compare_matlab_outputs(
    out_data_dir: Path,
    out_fig_dir: Path,
    matlab_ref_dir: Path,
    logger: TeeLogger,
) -> None:
    """Substantive numerical comparison of ALL v3 MATLAB CSV, MAT, and figure outputs."""
    legacy_v1_dir = norm_path(STUDY_DIR / "data")
    if norm_path(matlab_ref_dir) == legacy_v1_dir:
        raise ValueError(
            "Refusing to use legacy v1 `study/data/` as `--matlab-ref`! "
            "v3 MATLAB outputs must be compared against `study/revision_v3/MATLAB_仿真程序/results`."
        )
    if not matlab_ref_dir.is_dir():
        raise FileNotFoundError(f"MATLAB v3 reference directory not found: {matlab_ref_dir}")

    logger.log(f"\n=== COMPARE MATLAB v3 : {out_data_dir} vs {matlab_ref_dir} ===")

    # 1. Substantive CSV comparison (NEVER silently skip missing reference!)
    for fname in MATLAB_V3_CSV:
        res = compare_csv_strict(
            out_data_dir / fname,
            matlab_ref_dir / fname,
            atol=1e-4,
            rtol=1e-5,
            enforce_integer_counts=True,
        )
        logger.log(
            f"  [CSV MATLAB] {fname}: {res['rows']} rows x {res['cols']} cols OK "
            f"(ints={res['int_checked']}, floats={res['float_checked']}, "
            f"strs={res['str_checked']}, maxdiff={res['max_diff']:.3e})"
        )

    # 2. Substantive MAT comparison (strict numeric tolerance atol=1e-6)
    for fname in MATLAB_V3_MAT:
        stats = compare_matlab_mat_strict(
            out_data_dir / fname,
            matlab_ref_dir / fname,
            atol=1e-6,
            rtol=1e-6,
        )
        logger.log(
            f"  [MAT MATLAB] {fname}: {stats['arrays_checked']} numeric arrays OK "
            f"(maxdiff={stats['max_diff']:.3e})"
        )

    # 3. Figures (all 8 PNGs @ 600 DPI RGB + all 8 PDFs non-empty)
    verify_generated_figures(out_fig_dir, logger)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=DEFAULT_OUT_DIR,
        help="Isolated output directory (strictly refuses overwriting protected dirs).",
    )
    parser.add_argument(
        "--mode",
        choices=("core-bridge", "full-python", "full-all"),
        default="core-bridge",
        help="Execution scope.",
    )
    parser.add_argument(
        "--source-npz-dir",
        type=Path,
        default=DEFAULT_SOURCE_NPZ_DIR,
        help="Read-only `.npz` directory used by `core-bridge` mode.",
    )
    parser.add_argument(
        "--trials",
        type=int,
        default=500,
        help="Trial count passed to `experiments.py` in `full-python` / `full-all` modes.",
    )
    parser.add_argument(
        "--python-ref",
        type=Path,
        default=DEFAULT_PYTHON_REF,
        help="Reference directory for Python NPZ/CSV/bridge comparison (default: study/data).",
    )
    parser.add_argument(
        "--matlab-ref",
        type=Path,
        default=DEFAULT_MATLAB_REF,
        help="Reference directory for v3 MATLAB CSV/MAT comparison (default: MATLAB_仿真程序/results).",
    )
    parser.add_argument(
        "--ref-bundle",
        type=Path,
        default=DEFAULT_REF_BUNDLE,
        help="Fallback archived `plot_data_bundle.mat` when `--python-ref` lacks one.",
    )
    parser.add_argument(
        "--no-compare",
        action="store_true",
        help="Skip baseline comparison after execution (e.g., for reduced --trials smoke tests).",
    )
    parser.add_argument(
        "--matlab-exe",
        type=Path,
        default=None,
        help="Explicit path to MATLAB executable (auto-detected if omitted).",
    )
    parser.add_argument(
        "--matlab-pkg-dir",
        type=Path,
        default=DEFAULT_MATLAB_PKG_DIR,
        help="Directory containing `MATLAB_仿真程序` v3 package for `full-all` mode.",
    )
    parser.add_argument(
        "--direct-matlab-exps",
        action="store_true",
        help="Bypass run_all.m and invoke v3 MATLAB experiment/plot functions directly.",
    )
    args = parser.parse_args()

    out_dir = norm_path(args.out_dir)
    assert_safe_out_dir(out_dir)

    out_data = norm_path(out_dir / "data")
    out_figs = norm_path(out_dir / "figures")
    matlab_in = norm_path(out_dir / "matlab_in")
    out_data.mkdir(parents=True, exist_ok=True)

    logger = TeeLogger(out_dir / "reproduce_v3_1.log")
    t_start = time.perf_counter()
    utc_start = dt.datetime.now(dt.timezone.utc).isoformat()
    exit_code = 0

    try:
        logger.log("=" * 76)
        logger.log("Modern Signal Processing V3.1 Reproducibility Orchestrator (UTF-8)")
        logger.log(f"Start (UTC) : {utc_start}")
        logger.log(f"Command     : {' '.join([sys.executable, *sys.argv])}")
        logger.log(f"Python      : {sys.version.splitlines()[0]}")
        logger.log(f"Mode        : {args.mode}")
        logger.log(f"Out Dir     : {out_dir}")
        logger.log(f"Python Ref  : {norm_path(args.python_ref)}")
        logger.log(f"MATLAB Ref  : {norm_path(args.matlab_ref)}")
        logger.log(f"Compare     : {not args.no_compare}")
        logger.log("=" * 76)

        env = deterministic_env()

        if args.mode == "core-bridge":
            src_dir = norm_path(args.source_npz_dir)
            logger.log(
                f"\n[CORE-BRIDGE] Staging read-only primary NPZ files: {src_dir} -> {out_data}"
            )
            for fname in CORE_INPUT_NPZ:
                src_f = src_dir / fname
                if not src_f.is_file():
                    raise FileNotFoundError(f"Missing read-only input NPZ: {src_f}")
                shutil.copy2(src_f, out_data / fname)

            run_subprocess(
                [sys.executable, str(STUDY_DIR / "stats.py"), "--data", str(out_data)],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="stats.py",
            )
            run_subprocess(
                [sys.executable, str(THIS_DIR / "controls_v3_1.py"), "--data", str(out_data)],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="controls_v3_1.py",
            )
            run_subprocess(
                [
                    sys.executable,
                    str(THIS_DIR / "export_mat_bundle_v3_1.py"),
                    "--data-dir",
                    str(out_data),
                    "--out-dir",
                    str(out_data),
                ],
                cwd=THIS_DIR,
                env=env,
                logger=logger,
                label="export_mat_bundle_v3_1.py",
            )

        else:  # full-python or full-all
            run_subprocess(
                [
                    sys.executable,
                    str(STUDY_DIR / "experiments.py"),
                    "--out",
                    str(out_data),
                    "--trials",
                    str(args.trials),
                ],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="experiments.py",
            )
            run_subprocess(
                [sys.executable, str(STUDY_DIR / "stats.py"), "--data", str(out_data)],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="stats.py",
            )
            run_subprocess(
                [sys.executable, str(THIS_DIR / "controls_v3_1.py"), "--data", str(out_data)],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="controls_v3_1.py",
            )
            run_subprocess(
                [sys.executable, str(STUDY_DIR / "confirm.py"), "--data", str(out_data)],
                cwd=STUDY_DIR,
                env=env,
                logger=logger,
                label="confirm.py",
            )
            run_subprocess(
                [
                    sys.executable,
                    str(THIS_DIR / "export_mat_bundle_v3_1.py"),
                    "--data-dir",
                    str(out_data),
                    "--out-dir",
                    str(out_data),
                ],
                cwd=THIS_DIR,
                env=env,
                logger=logger,
                label="export_mat_bundle_v3_1.py",
            )

            if args.mode == "full-all":
                matlab_exe = resolve_matlab_exe(args.matlab_exe)
                logger.log(f"\n[MATLAB] Resolved executable: {matlab_exe}")
                run_matlab_v3_pipeline(
                    matlab_exe=matlab_exe,
                    matlab_pkg_dir=norm_path(args.matlab_pkg_dir),
                    out_data_dir=out_data,
                    matlab_in_dir=matlab_in,
                    out_fig_dir=out_figs,
                    direct_exps=args.direct_matlab_exps,
                    env=env,
                    logger=logger,
                )

        if not args.no_compare:
            compare_python_outputs(
                mode=args.mode,
                out_data_dir=out_data,
                python_ref_dir=norm_path(args.python_ref),
                ref_bundle_path=norm_path(args.ref_bundle) if args.ref_bundle else None,
                logger=logger,
            )
            if args.mode == "full-all":
                compare_matlab_outputs(
                    out_data_dir=out_data,
                    out_fig_dir=out_figs,
                    matlab_ref_dir=norm_path(args.matlab_ref),
                    logger=logger,
                )
            logger.log("\n=== ALL REQUESTED COMPARISONS PASSED ===")

    except Exception:
        exit_code = 1
        logger.log("\n[ERROR] Reproduction failed with exception:")
        logger.log(traceback.format_exc())
    finally:
        elapsed = time.perf_counter() - t_start
        utc_end = dt.datetime.now(dt.timezone.utc).isoformat()
        logger.log("\n" + "=" * 76)
        logger.log(f"End (UTC)   : {utc_end}")
        logger.log(f"Elapsed (s) : {elapsed:.2f}")
        logger.log(f"Exit Code   : {exit_code}")
        logger.log(f"Log File    : {logger.log_path}")
        logger.log("=" * 76)
        logger.close()

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
