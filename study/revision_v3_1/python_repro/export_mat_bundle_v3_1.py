"""Deterministic MATLAB bridge exporter (v3) for the Modern Signal Processing project.

Portable relative-path exporter that builds all three MATLAB `.mat` bridge files
from Python `.npz` outputs without modifying any files in the read-only input dir:
  1. `short_window.mat`        (exact match to `study/export_check.py`)
  2. `course_eval_samples.mat` (SNR = [6, 15] dB main/cancel/clean 128-pt records)
  3. `plot_data_bundle.mat`    (all 13 arrays for v3 MATLAB plotting, including
                                real finite `ddc_rel_err` from `ddc.npz`)
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from scipy.io import loadmat, savemat

THIS_DIR = Path(__file__).resolve().parent
REVISION_DIR = THIS_DIR.parent
STUDY_DIR = REVISION_DIR.parent
REPO_ROOT = STUDY_DIR.parent

DEFAULT_DATA_DIR = STUDY_DIR / "data"
DEFAULT_OUT_DIR = REVISION_DIR / "dev_logs" / "exported_mat"
DEFAULT_REF_BUNDLE = STUDY_DIR / "swarm_work" / "plot_data_bundle.mat"


def load_npz(data_dir: Path, name: str) -> dict[str, np.ndarray]:
    path = data_dir / f"{name}.npz"
    if not path.is_file():
        raise FileNotFoundError(f"Required input archive not found: {path}")
    with np.load(path, allow_pickle=False) as z:
        return {k: z[k] for k in z.files}


def norm_path(p: Path) -> Path:
    s = str(p.resolve())
    if s.startswith("\\\\?\\UNC\\"):
        return Path("\\\\" + s[8:])
    if s.startswith("\\\\?\\"):
        return Path(s[4:])
    return Path(s)


def export_all_mat_bundles(data_dir: Path, out_dir: Path) -> dict[str, Path]:
    """Export all 3 MATLAB bridge `.mat` files from `data_dir` into `out_dir`."""
    data_dir = norm_path(data_dir)
    out_dir = norm_path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    res = load_npz(data_dir, "resolution")
    cls = load_npz(data_dir, "classification")
    conf = load_npz(data_dir, "confirm")
    ctrl = load_npz(data_dir, "control")
    trn = load_npz(data_dir, "training")
    var = load_npz(data_dir, "varied")
    ddc = load_npz(data_dir, "ddc")

    snr_arr = np.asarray(res["snr"]).ravel()
    idx_6_arr = np.where(snr_arr == 6)[0]
    idx_15_arr = np.where(snr_arr == 15)[0]
    if len(idx_6_arr) != 1 or len(idx_15_arr) != 1:
        raise ValueError(f"Expected SNR values 6 and 15 in resolution.npz, got {snr_arr}")
    idx_6 = int(idx_6_arr[0])
    idx_15 = int(idx_15_arr[0])
    pair_idx = [idx_6, idx_15]

    # 1. short_window.mat (exact match to study/export_check.py)
    short_window_path = out_dir / "short_window.mat"
    short_window_payload = {
        "samples": np.ascontiguousarray(res["signals"][pair_idx, :, 1, :64]),
        "snr": np.ascontiguousarray(res["snr"][pair_idx]),
        "py_freq": np.ascontiguousarray(res["freq"][pair_idx, :, 0, 5, :]),
    }
    savemat(short_window_path, short_window_payload, do_compression=True)

    # 2. course_eval_samples.mat (SNR=[6,15] dB main/cancel/clean 128-pt records)
    course_eval_path = out_dir / "course_eval_samples.mat"
    course_eval_payload = {
        "snr": np.ascontiguousarray(res["snr"][pair_idx], dtype=np.float64),
        "signals_main": np.ascontiguousarray(res["signals"][pair_idx, :, 0, :]),
        "signals_cancel": np.ascontiguousarray(res["signals"][pair_idx, :, 1, :]),
        "signals_clean": np.ascontiguousarray(res["signals"][pair_idx, :, 2, :]),
    }
    savemat(course_eval_path, course_eval_payload, do_compression=True)

    # 3. plot_data_bundle.mat (all 13 keys, with real finite ddc_rel_err instead of NaN)
    ddc_rel_val = float(ddc["rel"])
    if not np.isfinite(ddc_rel_val):
        raise ValueError(f"ddc.npz['rel'] must be finite, got {ddc_rel_val}")

    plot_bundle_path = out_dir / "plot_data_bundle.mat"
    plot_bundle_payload = {
        "cls_cut": np.ascontiguousarray(cls["cut"], dtype=np.float64),
        "cls_scores": np.ascontiguousarray(cls["scores"], dtype=np.float64),
        "confirm_errors": np.ascontiguousarray(conf["errors"], dtype=np.float64),
        "ctrl_errors": np.ascontiguousarray(ctrl["errors"], dtype=np.float64),
        "ddc_rel_err": np.array([[ddc_rel_val]], dtype=np.float64),
        "res_errors": np.ascontiguousarray(res["errors"], dtype=np.float64),
        "res_freq_15dB_frame1": np.ascontiguousarray(res["freq"][idx_15, 0, 0, 5, :], dtype=np.float64),
        "res_signals_15dB": np.ascontiguousarray(res["signals"][idx_15]),
        "res_sinr": np.ascontiguousarray(res["sinr"], dtype=np.float64),
        "res_snr": np.ascontiguousarray(res["snr"], dtype=np.float64),
        "train_sinr": np.ascontiguousarray(trn["sinr"], dtype=np.float64),
        "varied_errors": np.ascontiguousarray(var["errors"], dtype=np.float64),
        "varied_params": np.ascontiguousarray(var["params"], dtype=np.float64),
    }
    savemat(plot_bundle_path, plot_bundle_payload, do_compression=True)

    return {
        "short_window.mat": short_window_path,
        "course_eval_samples.mat": course_eval_path,
        "plot_data_bundle.mat": plot_bundle_path,
    }


def verify_against_archived(
    out_dir: Path,
    ref_data_dir: Path,
    ref_bundle_path: Path | None = None,
) -> dict[str, dict[str, float]]:
    """Verify exported `.mat` files have maxdiff == 0.0 against archived references."""
    report: dict[str, dict[str, float]] = {}

    def compare_mat(new_path: Path, ref_path: Path, skip_nan_keys: set[str] | None = None):
        skip_nan_keys = skip_nan_keys or set()
        new_d = {k: v for k, v in loadmat(new_path).items() if not k.startswith("__")}
        ref_d = {k: v for k, v in loadmat(ref_path).items() if not k.startswith("__")}
        if set(new_d.keys()) != set(ref_d.keys()):
            raise AssertionError(
                f"Key mismatch in {new_path.name}: new={sorted(new_d)} vs ref={sorted(ref_d)}"
            )
        diffs: dict[str, float] = {}
        for k in sorted(new_d.keys()):
            a = np.asarray(new_d[k])
            b = np.asarray(ref_d[k])
            if k in skip_nan_keys and np.isnan(b).all():
                if not np.isfinite(a).all():
                    raise AssertionError(f"{new_path.name}/{k}: expected finite value, got {a}")
                diffs[k] = float(a.ravel()[0])
                continue
            if a.shape != b.shape:
                raise AssertionError(
                    f"Shape mismatch in {new_path.name}/{k}: new={a.shape} vs ref={b.shape}"
                )
            diff = float(np.max(np.abs(a - b)))
            if diff != 0.0:
                raise AssertionError(f"Non-zero diff in {new_path.name}/{k}: maxdiff={diff}")
            diffs[k] = diff
        report[new_path.name] = diffs

    compare_mat(out_dir / "short_window.mat", ref_data_dir / "short_window.mat")
    compare_mat(out_dir / "course_eval_samples.mat", ref_data_dir / "course_eval_samples.mat")
    if ref_bundle_path is not None and ref_bundle_path.is_file():
        compare_mat(
            out_dir / "plot_data_bundle.mat",
            ref_bundle_path,
            skip_nan_keys={"ddc_rel_err"},
        )
    return report


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--data-dir",
        type=Path,
        default=DEFAULT_DATA_DIR,
        help="Read-only directory containing Python `.npz` outputs.",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=DEFAULT_OUT_DIR,
        help="Target directory for exported `.mat` bridge files.",
    )
    parser.add_argument(
        "--verify-ref-dir",
        type=Path,
        default=None,
        help="Optional archived `study/data` directory to assert maxdiff == 0.0.",
    )
    parser.add_argument(
        "--verify-ref-bundle",
        type=Path,
        default=DEFAULT_REF_BUNDLE,
        help="Optional archived `plot_data_bundle.mat` to verify the 12 non-NaN keys.",
    )
    args = parser.parse_args()

    exported = export_all_mat_bundles(args.data_dir, args.out_dir)
    bundle = loadmat(exported["plot_data_bundle.mat"])
    ddc_val = float(bundle["ddc_rel_err"].ravel()[0])
    print(f"Exported 3 MATLAB bridge files to {args.out_dir.resolve()}:")
    for name, path in exported.items():
        print(f"  - {name} ({path.stat().st_size:,} bytes)")
    print(f"  plot_data_bundle.mat/ddc_rel_err = {ddc_val:.12f} (finite={np.isfinite(ddc_val)})")

    if args.verify_ref_dir is not None:
        rep = verify_against_archived(
            args.out_dir.resolve(),
            args.verify_ref_dir.resolve(),
            args.verify_ref_bundle.resolve() if args.verify_ref_bundle else None,
        )
        print("Reference verification passed (maxdiff == 0.0 on all valid keys):")
        for fname, kmap in rep.items():
            summary = ", ".join(
                f"{k}={'VALUE=' + f'{v:.9f}' if (fname == 'plot_data_bundle.mat' and k == 'ddc_rel_err') else f'{v:.1f}'}"
                for k, v in kmap.items()
            )
            print(f"  [{fname}] {summary}")


if __name__ == "__main__":
    main()
