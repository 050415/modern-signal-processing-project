"""Ablations and an independent shared-weight follow-up (v3 audited edition).

Portable, audited v3 edition of `study/controls.py` using relative path resolution
(`Path(__file__).resolve()`) and documenting the exact shared target-free background
front-end calibration protocol:
  - One target-free 1024-pt nominal UAV background training record `rng(41, 0, seed)`
    generated with `receive(g, 1024, FU, AU, 15, target_present=False)`.
  - Independent test records `rng(50 + y, i, seed)` — NOT paired with
    `classification.npz`'s `rng(20 + y, i, seed)` draws.
  - Per-flight homogeneous scaling via `receive(g, 135, f, a, snr)` preserves the
    exact 25 dB clutter-to-signal ratio (CSR) and exact input SNR for each flight.
  - Zero target leakage in the reference channel `u(n)` (and zero target in training).
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

STUDY_DIR = Path(__file__).resolve().parents[2]
if str(STUDY_DIR) not in sys.path:
    sys.path.insert(0, str(STUDY_DIR))

import numpy as np
from scipy.signal import find_peaks

from experiments import receive, rng, root, variable
from radar import AU, FS, FU, design, errors, features, fit, pursuit, weights
from stats import contrast, prop, read, write


def rectangular(z):
    p = abs(np.fft.fft(z, 4096))
    ix = find_peaks(np.r_[p[-1], p, p[0]])[0] - 1
    return np.fft.fftfreq(4096, 1 / FS)[ix[np.argsort(-p[ix])[:4]]]


def control(base: Path):
    r = read("resolution", base)
    T = int(read("run", base)["trials"])
    rows = []
    diff = []
    e0 = r["errors"]
    extra = np.empty((7, T, 3, 2, 4))
    aex = np.empty_like(extra)
    for j, snr in enumerate(r["snr"]):
        for l, n in enumerate(r["N"]):
            for i, z in enumerate(r["signals"][j, :, 1, :n]):
                for k, f in enumerate([rectangular(z), pursuit(z, 4)]):
                    err, ix = errors(f, FU)
                    extra[j, i, l, k] = err
                    aex[j, i, l, k] = abs(fit(z, f))[ix]
            e = np.concatenate([extra[j, :, l], e0[j, :, l]], axis=1)
            a = np.concatenate([aex[j, :, l], r["amp"][j, :, l]], axis=1)
            ok = e[:, :, 1:3].max(axis=-1) < 5.5
            for k, method in enumerate(
                ("rect", "OMP", "raw_TLS", "Hamming", "TLS", "TLS_fit", "dual_fit", "OMP_fit")
            ):
                m = e[:, k, 1:3].max(axis=-1)
                ape = 100 * abs(a[:, k] / AU - 1).mean(-1)
                rows.append(
                    [
                        snr,
                        n,
                        method,
                        sum(ok[:, k]),
                        *prop(ok[:, k]),
                        sum(m < 2),
                        np.median(m),
                        np.quantile(m, 0.90),
                        np.median(ape),
                        ape.mean(),
                    ]
                )
                if k != 7:
                    diff.append([snr, n, method, *contrast(ok[:, 7], ok[:, k])])
    np.savez_compressed(base / "control.npz", errors=extra, amp=aex)
    write(
        "ablation",
        "snr N method resolved pct lo hi within_2Hz median_Hz P90_Hz median_APE_pct mean_APE_pct",
        rows,
        base,
    )
    write("omp_paired", "snr N OMP_fit_minus trials gained lost diff_pp lo hi", diff, base)

    # Shared-weight front-end calibration audit protocol:
    # 1. Single target-free 1024-pt nominal UAV background training record `rng(41, 0, seed)`,
    #    drawn via `receive(g, 1024, FU, AU, 15, target_present=False)`.
    # 2. Independent test records `rng(50 + y, i, seed)` — NOT paired with
    #    `classification.npz`'s `rng(20 + y, i, seed)` draws.
    # 3. Per-flight homogeneous scaling via `receive(g, 135, f, a, snr)` preserves exact
    #    25 dB CSR (clutter-to-signal ratio) and exact input SNR for each flight's own power.
    # 4. Zero target leakage in the reference channel `u(n)` (and zero target in training).
    seed = int(read("run", base)["seed"])
    g = rng(41, 0, seed)
    uu, yy, _ = receive(g, 1024, FU, AU, 15, target_present=False)
    w = weights(uu, yy)
    c = read("classification", base)
    scores = np.zeros((3, 2, T, 2))
    rows = []
    for j, snr in enumerate(c["snr"]):
        for y in range(2):
            for i in range(T):
                g = rng(50 + y, i, seed)
                f, a, p = variable(g, y)
                u, d, s = receive(g, 135, f, a, snr)
                x = d[7:] - design(u, 8) @ w
                scores[j, y, i] = features(x)
        for k in [0, 1]:
            q = scores[j, :, :, k] > c["cut"][1, 2 + k]
            rows.append(
                [
                    snr,
                    ["peak", "band"][k],
                    T - q[0].sum(),
                    q[0].sum(),
                    T - q[1].sum(),
                    q[1].sum(),
                    100 * ((T - q[0].sum()) + q[1].sum()) / (2 * T),
                ]
            )
    np.savez_compressed(base / "shared.npz", scores=scores, weights=w)
    write("shared", "snr score TN FP FN TP accuracy", rows, base)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=root / "data")
    control(parser.parse_args().data)
