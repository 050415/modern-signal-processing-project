"""Independent standalone-package & SHA-256 archive-integrity verification (V3.1).

Copies `study/revision_v3_1/正式提交/MATLAB_仿真程序` to an isolated path containing
both Chinese characters and spaces, records SHA-256 hashes of all read-only archived
files (`input_data/`, `results/`, `figures/`), verifies:
  1. Protected-directory rejection (`run_all('results', 'figures')` raises `MSP:ProtectedOutputDir`).
  2. Default `run_all()` creates `rerun/run_<timestamp>/{results,figures}` cleanly.
  3. Zero byte changes in `input_data/`, `results/`, `figures/` (SHA-256 before == after).
  4. Substantive numerical equality of newly generated CSV/MAT/8 PNG/8 PDF outputs vs
     the read-only reference archive.
  5. Pure UTF-8 log output with zero U+FFFD replacement characters.
"""

from __future__ import annotations

import hashlib
import shutil
import subprocess
import sys
import time
from pathlib import Path

THIS_DIR = Path(__file__).resolve().parent
REVISION_DIR = THIS_DIR.parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import reproduce_v3_1 as r31


def hash_tree(root: Path, subdirs=("input_data", "results", "figures")) -> dict[str, str]:
    out: dict[str, str] = {}
    for sd in subdirs:
        base = root / sd
        for p in sorted(base.rglob("*")):
            if p.is_file():
                rel = str(p.relative_to(root)).replace("\\", "/")
                out[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
    return out


def run_matlab_utf8(matlab_exe: Path, cwd: Path, expr: str) -> tuple[int, str]:
    proc = subprocess.Popen(
        [str(matlab_exe), "-batch", expr],
        cwd=str(cwd),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=False,
    )
    lines: list[str] = []
    assert proc.stdout is not None
    for raw in proc.stdout:
        lines.append(r31.decode_subprocess_line(raw, prefer_gb18030=True).replace("\r\n", "\n"))
    rc = proc.wait()
    return rc, "".join(lines)


def main() -> int:
    src_pkg = REVISION_DIR / "正式提交" / "MATLAB_仿真程序"
    scratch_root = Path(
        r"C:\Users\whp\.gemini\antigravity\brain\15b96fc2-7a39-455d-8604-5e6bb1f09fdd\scratch"
    )
    dst_base = scratch_root / "v3_1_standalone 独立测试"
    dst_pkg = dst_base / "MATLAB_仿真程序"
    if dst_pkg.exists():
        dst_pkg = dst_base / f"MATLAB_仿真程序_{int(time.time())}"

    log_path = REVISION_DIR / "dev_logs" / "standalone_default_isolation_verify.log"
    log_path.parent.mkdir(parents=True, exist_ok=True)

    shutil.copytree(src_pkg, dst_pkg, ignore=shutil.ignore_patterns("rerun", "__pycache__"))
    h_before = hash_tree(dst_pkg)

    matlab_exe = r31.resolve_matlab_exe(None)
    pkg_s = str(dst_pkg).replace("'", "''")

    t0 = time.perf_counter()
    expr = (
        f"cd('{pkg_s}'); "
        "protected_rejected = false; "
        "try, run_all('results', 'figures'); "
        "catch ME, "
        "if strcmp(ME.identifier, 'MSP:ProtectedOutputDir'), "
        "protected_rejected = true; "
        "fprintf('[PROTECTION OK] 拒绝覆盖只读存档目录: %s\\n', ME.message); "
        "else, rethrow(ME); end; end; "
        "assert(protected_rejected, 'Protected directory check failed!'); "
        "res = run_all(); "
        "fprintf('[ISOLATION OK] run_id=%s | out_res=%s | out_fig=%s\\n', "
        "res.run_id, res.out_results_dir, res.out_figures_dir);"
    )
    rc, out_txt = run_matlab_utf8(matlab_exe, dst_pkg, expr)
    elapsed = time.perf_counter() - t0
    h_after = hash_tree(dst_pkg)

    ufffd_count = out_txt.count("\ufffd")
    hashes_match = h_before == h_after
    rerun_dirs = sorted((dst_pkg / "rerun").glob("run_*")) if (dst_pkg / "rerun").is_dir() else []

    logger = r31.TeeLogger(log_path)
    try:
        logger.log("=" * 76)
        logger.log("Standalone Default-Isolation + SHA-256 Archive Integrity Verification (V3.1)")
        logger.log(f"Source Package       : {src_pkg}")
        logger.log(f"Isolated Test Path   : {dst_pkg}")
        logger.log(f"MATLAB Executable    : {matlab_exe}")
        logger.log(f"MATLAB Exit Code     : {rc}")
        logger.log(f"Wall Elapsed (s)     : {elapsed:.2f}")
        logger.log(f"Archived Files Hashed: {len(h_before)} files (input_data + results + figures)")
        logger.log(f"SHA-256 Before==After: {hashes_match}")
        logger.log(f"U+FFFD Garbled Count : {ufffd_count}")
        logger.log(f"Generated Rerun Dirs : {[str(p) for p in rerun_dirs]}")
        logger.log("=" * 76)
        logger.log("\n--- ARCHIVED FILE SHA-256 DIGESTS (BEFORE == AFTER) ---")
        for rel, dig in h_before.items():
            logger.log(f"  {dig}  {rel}")
        logger.log("\n--- MATLAB BATCH OUTPUT (DECODED UTF-8) ---")
        logger.log(out_txt)

        if rc != 0:
            raise RuntimeError(f"MATLAB exited with non-zero code {rc}")
        if ufffd_count != 0:
            raise AssertionError(f"Found {ufffd_count} U+FFFD garbled characters in UTF-8 log!")
        if not hashes_match:
            diff_keys = [k for k in set(h_before) | set(h_after) if h_before.get(k) != h_after.get(k)]
            raise AssertionError(f"Archived files were altered! Changed keys: {diff_keys}")
        if len(rerun_dirs) != 1:
            raise AssertionError(f"Expected 1 rerun dir, found {rerun_dirs}")

        # Verify summary UTF-8 log written by run_all.m itself
        sum_logs = list(rerun_dirs[0].glob("run_summary_*.log"))
        assert len(sum_logs) == 1, f"Missing run_summary_*.log in {rerun_dirs[0]}"
        sum_txt = sum_logs[0].read_text(encoding="utf-8")
        assert "\ufffd" not in sum_txt and "单元测试" in sum_txt, "run_summary_*.log UTF-8 check failed"
        logger.log(f"\n[SUMMARY LOG OK] Verified UTF-8 run_all summary: {sum_logs[0]}")

        # Substantively compare newly generated rerun outputs vs read-only archive results
        r31.compare_matlab_outputs(
            out_data_dir=rerun_dirs[0] / "results",
            out_fig_dir=rerun_dirs[0] / "figures",
            matlab_ref_dir=dst_pkg / "results",
            logger=logger,
        )
        logger.log("\n=== STANDALONE DEFAULT-ISOLATION & SHA-256 VERIFICATION PASSED ===")
    finally:
        logger.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
