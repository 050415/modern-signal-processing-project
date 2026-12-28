function out = exp_esprit_diagnostics_v3(in_data_dir, out_dir)
% EXP_ESPRIT_DIAGNOSTICS_V3 ESPRIT 全因子控制变量分解与色噪声/AR(3)特征谱解析诊断（v3 独立可移植版）
% 完整覆盖：
%   1) MWF 对消输出 500 帧完全同帧控制变量矩阵（6 dB & 15 dB, N=64, K=4）：
%      3 种算法 [原始全维 ESPRIT(算法3.11) / 信号子空间投影 ESPRIT / TLS-ESPRIT]
%      x 2 种孔径 [M=16, M=32] x 2 种平滑 [FB=off, FB=on] = 12 组/SNR (共 24 组)
%   2) 严格配对增量对比（M=16->32、FB=off->on、全维->投影、投影->TLS，含精确双侧 McNemar 检验 p 值）
%   3) N=128, 15 dB 500 帧对比（算法3.11 M=32 noFB/FB、投影 ESPRIT M=32 FB、TLS-ESPRIT M=32 FB）
%   4) 理想 15 dB 复高斯白噪声 N=64 500 帧基线（固定 rng(20261224,'twister')，全 12 组合）
%   5) MWF vs WGN 500 帧 M=16 FB 噪声子空间特征值比 eig(5)/eig(16) 与全谱特征值比 eig(1)/eig(16)
%   6) 解析 400 Hz DDC 低通 4 倍抽取纯白噪声 M=16 Toeplitz 相关矩阵特征值比 (~149.13)
%   7) 解析前级 AR(3) + 35 dB 参考噪声 M=8 Toeplitz 相关矩阵特征值、累积能量与条件数 (~2.4818e4)

    exp_dir  = fileparts(mfilename('fullpath'));
    pkg_root = fileparts(exp_dir);

    if nargin < 1 || isempty(in_data_dir)
        in_data_dir = fullfile(pkg_root, 'input_data');
    end
    if nargin < 2 || isempty(out_dir)
        out_dir = fullfile(pkg_root, 'results');
    end
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end

    addpath(pkg_root, '-begin');
    addpath(fullfile(pkg_root, 'src'), '-begin');

    cfg     = config_params('formal_suite');
    S       = load(fullfile(in_data_dir, 'course_eval_samples.mat'));
    snrs    = S.snr(:).'; % [6, 15]
    T       = size(S.signals_cancel, 2); % 500
    fs      = cfg.fs;
    nfft    = cfg.spec.nfft;
    K       = cfg.uav.K;
    truth_f = cfg.uav.freqs_hz; % [40, 180, 191, -100]
    P_perm  = perms(1:K);
    P_s     = sum(cfg.uav.amps.^2);

    M_vals  = cfg.spec.M_esprit_diag; % [16, 32]
    fb_vals = [false, true];
    alg_names = { ...
        '原始全维 ESPRIT (算法3.11)', ...
        '信号子空间投影 ESPRIT', ...
        'TLS-ESPRIT'};
    alg_codes = {'Alg311_Full', 'Alg311_Proj', 'TLS_ESPRIT'};

    % =========================================================================
    % 1. MWF 对消输出 N=64 控制变量全因子矩阵 (2 SNR x 3 Algo x 2 M x 2 FB)
    % =========================================================================
    N64 = cfg.spec.N_short;
    % 维度: (si, ai, mi, fi, tr)
    f_est_64   = zeros(2, 3, 2, 2, T, K);
    err_64     = zeros(2, 3, 2, 2, T);
    ok_64      = false(2, 3, 2, 2, T);
    tight_64   = false(2, 3, 2, 2, T);
    fb_cnt_64  = zeros(2, 3, 2, 2);

    % 同步记录 MWF M=16 FB 特征值诊断（N=64）
    mwf_eig_n64_m16 = zeros(2, T, 16);

    for si = 1:2
        for mi = 1:2
            M = M_vals(mi);
            for fi = 1:2
                fb = fb_vals(fi);
                for tr = 1:T
                    x = reshape(S.signals_cancel(si, tr, 1:N64), 1, N64);

                    % 一次调用 freq_subspace 同时获得 Alg3.11 (受 alg311_fb=fb 控制) 与 Proj (受 fb_avg=fb 控制)
                    sub = freq_subspace(x, M, K, fs, nfft, fb, fb);
                    f_alg  = sub.f_esprit_hz;
                    f_proj = sub.f_esprit_proj_hz;
                    f_tls  = tls_esprit_core(x, K, M, fs, fb);

                    if M == 16 && fb
                        mwf_eig_n64_m16(si, tr, :) = sub.eigvals(:).';
                    end

                    if sub.fallback_used
                        fb_cnt_64(si, 1, mi, fi) = fb_cnt_64(si, 1, mi, fi) + 1;
                    end

                    f_list = {f_alg, f_proj, f_tls};
                    for ai = 1:3
                        fk = sort(f_list{ai}(:).');
                        f_est_64(si, ai, mi, fi, tr, :) = fk;
                        ee = match_pair_err(fk, truth_f, fs, P_perm);
                        err_64(si, ai, mi, fi, tr)   = ee;
                        ok_64(si, ai, mi, fi, tr)    = (ee < 5.5);
                        tight_64(si, ai, mi, fi, tr) = (ee < 2.0);
                    end
                end
            end
        end
    end

    % =========================================================================
    % 2. N=128, 15 dB 500 帧对照 + MWF M=16 FB 特征值诊断 (N=128)
    % =========================================================================
    N128 = cfg.spec.N_long;
    n128_cfgs = { ...
        '原始全维 ESPRIT (算法3.11)', 'Alg311_Full', 32, false; ...
        '原始全维 ESPRIT (算法3.11)', 'Alg311_Full', 32, true; ...
        '信号子空间投影 ESPRIT',      'Alg311_Proj', 32, true; ...
        'TLS-ESPRIT',                 'TLS_ESPRIT',  32, true};
    n_c128 = size(n128_cfgs, 1);
    f_est_128  = zeros(n_c128, T, K);
    err_128    = zeros(n_c128, T);
    ok_128     = false(n_c128, T);
    tight_128  = false(n_c128, T);
    fb_cnt_128 = zeros(n_c128, 1);
    mwf_eig_n128_m16 = zeros(2, T, 16);

    for tr = 1:T
        x128_15 = reshape(S.signals_cancel(2, tr, 1:N128), 1, N128);
        x128_06 = reshape(S.signals_cancel(1, tr, 1:N128), 1, N128);

        sub_nf = freq_subspace(x128_15, 32, K, fs, nfft, false, false);
        sub_fb = freq_subspace(x128_15, 32, K, fs, nfft, true,  true);
        f_tls  = tls_esprit_core(x128_15, K, 32, fs, true);

        if sub_nf.fallback_used, fb_cnt_128(1) = fb_cnt_128(1) + 1; end
        if sub_fb.fallback_used, fb_cnt_128(2) = fb_cnt_128(2) + 1; end

        f128_list = {sub_nf.f_esprit_hz, sub_fb.f_esprit_hz, sub_fb.f_esprit_proj_hz, f_tls};
        for ci = 1:n_c128
            fk = sort(f128_list{ci}(:).');
            f_est_128(ci, tr, :) = fk;
            ee = match_pair_err(fk, truth_f, fs, P_perm);
            err_128(ci, tr)   = ee;
            ok_128(ci, tr)    = (ee < 5.5);
            tight_128(ci, tr) = (ee < 2.0);
        end

        % M=16 FB 特征值 (N=128, 6 dB & 15 dB)
        mwf_eig_n128_m16(1, tr, :) = build_fb_eigs(x128_06, 16).';
        mwf_eig_n128_m16(2, tr, :) = build_fb_eigs(x128_15, 16).';
    end

    % =========================================================================
    % 3. 理想 15 dB 复高斯白噪声 N=64 500 帧对照基线（固定 rng(20261224,'twister')）
    % =========================================================================
    rng(cfg.seed, 'twister');
    sig2_15 = P_s / 10^(15 / 10);
    X_wgn15 = zeros(T, N64);
    for tr = 1:T
        s_clean = reshape(S.signals_clean(2, tr, 1:N64), 1, N64);
        X_wgn15(tr, :) = s_clean + sqrt(sig2_15 / 2) * (randn(1, N64) + 1j * randn(1, N64));
    end

    f_est_wgn  = zeros(3, 2, 2, T, K);
    err_wgn    = zeros(3, 2, 2, T);
    ok_wgn     = false(3, 2, 2, T);
    tight_wgn  = false(3, 2, 2, T);
    fb_cnt_wgn = zeros(3, 2, 2);
    wgn_eig_n64_m16 = zeros(T, 16);

    for mi = 1:2
        M = M_vals(mi);
        for fi = 1:2
            fb = fb_vals(fi);
            for tr = 1:T
                x = X_wgn15(tr, :);
                sub = freq_subspace(x, M, K, fs, nfft, fb, fb);
                f_tls = tls_esprit_core(x, K, M, fs, fb);

                if M == 16 && fb
                    wgn_eig_n64_m16(tr, :) = sub.eigvals(:).';
                end
                if sub.fallback_used
                    fb_cnt_wgn(1, mi, fi) = fb_cnt_wgn(1, mi, fi) + 1;
                end

                f_list = {sub.f_esprit_hz, sub.f_esprit_proj_hz, f_tls};
                for ai = 1:3
                    fk = sort(f_list{ai}(:).');
                    f_est_wgn(ai, mi, fi, tr, :) = fk;
                    ee = match_pair_err(fk, truth_f, fs, P_perm);
                    err_wgn(ai, mi, fi, tr)   = ee;
                    ok_wgn(ai, mi, fi, tr)    = (ee < 5.5);
                    tight_wgn(ai, mi, fi, tr) = (ee < 2.0);
                end
            end
        end
    end

    % =========================================================================
    % 4. 汇总表格（MWF N=64 全因子 + MWF N=128 + WGN N=64）
    % =========================================================================
    rows = {};
    for si = 1:2
        for ai = 1:3
            for mi = 1:2
                for fi = 1:2
                    rows(end+1, :) = make_summary_row('MWF', snrs(si), N64, ...
                        alg_names{ai}, alg_codes{ai}, M_vals(mi), fb_vals(fi), ...
                        squeeze(err_64(si, ai, mi, fi, :)), ...
                        squeeze(ok_64(si, ai, mi, fi, :)), ...
                        squeeze(tight_64(si, ai, mi, fi, :)), ...
                        fb_cnt_64(si, ai, mi, fi), T); %#ok<AGROW>
                end
            end
        end
    end
    for ci = 1:n_c128
        rows(end+1, :) = make_summary_row('MWF', 15, N128, ...
            n128_cfgs{ci, 1}, n128_cfgs{ci, 2}, n128_cfgs{ci, 3}, n128_cfgs{ci, 4}, ...
            err_128(ci, :).', ok_128(ci, :).', tight_128(ci, :).', fb_cnt_128(ci), T); %#ok<AGROW>
    end
    for ai = 1:3
        for mi = 1:2
            for fi = 1:2
                rows(end+1, :) = make_summary_row('WGN', 15, N64, ...
                    alg_names{ai}, alg_codes{ai}, M_vals(mi), fb_vals(fi), ...
                    squeeze(err_wgn(ai, mi, fi, :)), ...
                    squeeze(ok_wgn(ai, mi, fi, :)), ...
                    squeeze(tight_wgn(ai, mi, fi, :)), ...
                    fb_cnt_wgn(ai, mi, fi), T); %#ok<AGROW>
            end
        end
    end

    Tbl_all = cell2table(rows, 'VariableNames', { ...
        'Dataset','SNR_dB','N_samples','Algorithm','AlgoCode','M_dim','FB_Avg', ...
        'OK_Count','OK_Pct','OK_CI_Lo','OK_CI_Hi', ...
        'Tight2Hz_Count','Tight2Hz_Pct','Tight2Hz_CI_Lo','Tight2Hz_CI_Hi', ...
        'MedErr_Hz','P90Err_Hz','Fallback_Count'});

    % =========================================================================
    % 5. 严格配对控制变量增量对比（500 帧精确同帧配对 + 双侧精确 McNemar 检验）
    % =========================================================================
    c_rows = {};
    for si = 1:2
        % (A) 孔径效应: M=16 -> M=32（固定 Algo & FB）
        for ai = 1:3
            for fi = 1:2
                fb_str = 'off'; if fb_vals(fi), fb_str = 'on'; end
                a_ok = squeeze(ok_64(si, ai, 1, fi, :));
                b_ok = squeeze(ok_64(si, ai, 2, fi, :));
                c_rows(end+1, :) = make_contrast_row(snrs(si), 'M:16->32', ...
                    sprintf('%s (FB=%s)', alg_codes{ai}, fb_str), a_ok, b_ok, T); %#ok<AGROW>
            end
        end
        % (B) 前后向平滑效应: FB=off -> FB=on（固定 Algo & M）
        for ai = 1:3
            for mi = 1:2
                a_ok = squeeze(ok_64(si, ai, mi, 1, :));
                b_ok = squeeze(ok_64(si, ai, mi, 2, :));
                c_rows(end+1, :) = make_contrast_row(snrs(si), 'FB:off->on', ...
                    sprintf('%s (M=%d)', alg_codes{ai}, M_vals(mi)), a_ok, b_ok, T); %#ok<AGROW>
            end
        end
        % (C) 子空间投影效应: Alg3.11 全维 -> 投影 ESPRIT（固定 M & FB）
        for mi = 1:2
            for fi = 1:2
                fb_str = 'off'; if fb_vals(fi), fb_str = 'on'; end
                a_ok = squeeze(ok_64(si, 1, mi, fi, :));
                b_ok = squeeze(ok_64(si, 2, mi, fi, :));
                c_rows(end+1, :) = make_contrast_row(snrs(si), 'Full->Proj', ...
                    sprintf('M=%d, FB=%s', M_vals(mi), fb_str), a_ok, b_ok, T); %#ok<AGROW>
            end
        end
        % (D) 投影 ESPRIT -> TLS-ESPRIT（固定 M & FB）
        for mi = 1:2
            for fi = 1:2
                fb_str = 'off'; if fb_vals(fi), fb_str = 'on'; end
                a_ok = squeeze(ok_64(si, 2, mi, fi, :));
                b_ok = squeeze(ok_64(si, 3, mi, fi, :));
                c_rows(end+1, :) = make_contrast_row(snrs(si), 'Proj->TLS', ...
                    sprintf('M=%d, FB=%s', M_vals(mi), fb_str), a_ok, b_ok, T); %#ok<AGROW>
            end
        end
    end
    Tbl_contrasts = cell2table(c_rows, 'VariableNames', { ...
        'SNR_dB','Factor','Condition','RateA_Pct','RateB_Pct','Delta_Pct','Gain_n01','Loss_n10','McNemar_p'});

    % =========================================================================
    % 6. 色噪声与前级 AR(3) 特征谱解析诊断
    % =========================================================================
    eig_diag = struct();
    eig_diag.mwf_n64_6dB_m16_fb   = summarize_eig_ratios(squeeze(mwf_eig_n64_m16(1, :, :)));
    eig_diag.mwf_n64_15dB_m16_fb  = summarize_eig_ratios(squeeze(mwf_eig_n64_m16(2, :, :)));
    eig_diag.mwf_n128_6dB_m16_fb  = summarize_eig_ratios(squeeze(mwf_eig_n128_m16(1, :, :)));
    eig_diag.mwf_n128_15dB_m16_fb = summarize_eig_ratios(squeeze(mwf_eig_n128_m16(2, :, :)));
    eig_diag.wgn_n64_15dB_m16_fb  = summarize_eig_ratios(wgn_eig_n64_m16);

    % 解析 400 Hz LPF 4倍抽取纯白噪声 M=16 Toeplitz 协方差矩阵特征值比
    h_lpf = firwin_hamming(cfg.ddc_fir_order, cfg.ddc_cutoff);
    r_full = conv(h_lpf, fliplr(h_lpf));
    center = cfg.ddc_fir_order + 1;
    r_dec = zeros(16, 1);
    for lag = 0:15
        idx = center + cfg.decim * lag;
        if idx <= numel(r_full)
            r_dec(lag + 1) = r_full(idx);
        end
    end
    ev_lpf16 = sort(real(eig(toeplitz(r_dec))), 'descend');
    eig_diag.lpf400_decim4_m16_eigs  = ev_lpf16;
    eig_diag.lpf400_decim4_m16_ratio = ev_lpf16(1) / ev_lpf16(end);

    % 解析前级 AR(3) + 35 dB 参考噪声 M=8 Toeplitz 协方差矩阵特征值与条件数
    [ev_ar3, cum_ar3, kappa_ar3] = calc_ar3_theory_ru(cfg.clutter.ar_a, cfg.filt.M, cfg.clutter.ref_snr_db);
    eig_diag.ar3_ref35_m8_eigs    = ev_ar3;
    eig_diag.ar3_ref35_m8_cum_pct = cum_ar3;
    eig_diag.ar3_ref35_m8_kappa   = kappa_ar3;

    % =========================================================================
    % 7. 打印完整可读报告 & 保存文件
    % =========================================================================
    fprintf('\n=== ESPRIT 控制变量全因子诊断总表 (v3, 500 帧完全同帧, K=4) ===\n');
    disp(Tbl_all);

    fprintf('\n=== 严格配对控制变量增量对比 (500 帧同帧配对, <5.5 Hz 门限) ===\n');
    disp(Tbl_contrasts);

    fprintf('\n=== 色噪声子空间特征值比 (M=16, FB) 与解析理论基准 ===\n');
    print_eig_line('MWF  N=64   6 dB', eig_diag.mwf_n64_6dB_m16_fb);
    print_eig_line('MWF  N=64  15 dB', eig_diag.mwf_n64_15dB_m16_fb);
    print_eig_line('MWF  N=128  6 dB', eig_diag.mwf_n128_6dB_m16_fb);
    print_eig_line('MWF  N=128 15 dB', eig_diag.mwf_n128_15dB_m16_fb);
    print_eig_line('WGN  N=64  15 dB', eig_diag.wgn_n64_15dB_m16_fb);
    fprintf('解析 400 Hz LPF 4倍抽取纯白噪声 M=16 特征值比 eig(1)/eig(16) = %.4f (max=%.6e, min=%.6e)\n', ...
        eig_diag.lpf400_decim4_m16_ratio, ev_lpf16(1), ev_lpf16(end));
    fprintf('解析前级 AR(3) + 35 dB 参考噪声 M=8 条件数 kappa(R_u) = %.6e\n', kappa_ar3);
    fprintf('  AR(3) 理论特征值  : %s\n', mat2str(ev_ar3.', 6));
    fprintf('  AR(3) 累积能量(%%) : %s\n', mat2str(cum_ar3.', 6));

    % 保存紧凑摘要文件
    summary_out = struct();
    summary_out.cfg_profile    = cfg.profile;
    summary_out.seed           = cfg.seed;
    summary_out.T              = T;
    summary_out.summary_table  = Tbl_all;
    summary_out.contrasts_table = Tbl_contrasts;
    summary_out.eig_diag       = eig_diag;
    save(fullfile(out_dir, 'esprit_diagnostics_summary_v3.mat'), '-struct', 'summary_out');

    % 保存完整逐帧数据 + 摘要
    out = summary_out;
    out.M_vals         = M_vals;
    out.fb_vals        = fb_vals;
    out.alg_names      = alg_names;
    out.alg_codes      = alg_codes;
    out.snrs           = snrs;
    out.f_est_64       = f_est_64;
    out.pair_max_err_64 = err_64;
    out.ok_64          = ok_64;
    out.tight_64       = tight_64;
    out.fallback_cnt_64 = fb_cnt_64;
    out.n128_cfgs      = n128_cfgs;
    out.f_est_128      = f_est_128;
    out.pair_max_err_128 = err_128;
    out.ok_128         = ok_128;
    out.tight_128      = tight_128;
    out.fallback_cnt_128 = fb_cnt_128;
    out.f_est_wgn      = f_est_wgn;
    out.pair_max_err_wgn = err_wgn;
    out.ok_wgn         = ok_wgn;
    out.tight_wgn      = tight_wgn;
    out.fallback_cnt_wgn = fb_cnt_wgn;
    out.mwf_eig_n64_m16  = mwf_eig_n64_m16;
    out.mwf_eig_n128_m16 = mwf_eig_n128_m16;
    out.wgn_eig_n64_m16  = wgn_eig_n64_m16;

    save(fullfile(out_dir, 'esprit_diagnostics_v3.mat'), '-struct', 'out');
    writetable(Tbl_all, fullfile(out_dir, 'esprit_diagnostics_v3.csv'), 'Encoding', 'UTF-8');
end

function row = make_summary_row(dataset, snr_db, N, alg_name, alg_code, M, fb, err_vec, ok_vec, tg_vec, fb_cnt, T)
    ok_c = sum(ok_vec);
    tg_c = sum(tg_vec);
    [ok_lo, ok_hi] = wilson_ci(ok_c, T);
    [tg_lo, tg_hi] = wilson_ci(tg_c, T);
    fb_str = 'off';
    if fb, fb_str = 'on'; end
    row = {dataset, snr_db, N, alg_name, alg_code, M, fb_str, ...
        ok_c, ok_c/T*100, ok_lo*100, ok_hi*100, ...
        tg_c, tg_c/T*100, tg_lo*100, tg_hi*100, ...
        median(err_vec), calc_percentile(err_vec, 90), fb_cnt};
end

function row = make_contrast_row(snr_db, factor_str, cond_str, a_ok, b_ok, T)
    n01 = sum(~a_ok &  b_ok);
    n10 = sum( a_ok & ~b_ok);
    p_val = mcnemar_exact_p(n01, n10);
    ra = mean(a_ok) * 100;
    rb = mean(b_ok) * 100;
    row = {snr_db, factor_str, cond_str, ra, rb, rb - ra, n01, n10, p_val};
end

function p = mcnemar_exact_p(n01, n10)
    % 精确双侧 McNemar 二项检验（纯基础 MATLAB gammaln 实现，零工具箱依赖）
    n = n01 + n10;
    if n == 0
        p = 1.0;
        return;
    end
    k = min(n01, n10);
    i = (0:k).';
    log_p = gammaln(n + 1) - gammaln(i + 1) - gammaln(n - i + 1) - n * log(2);
    p = min(1.0, 2 * sum(exp(log_p)));
end

function s = summarize_eig_ratios(E_mat)
    % E_mat: T x 16 降序特征值矩阵
    r_noise = E_mat(:, 5) ./ max(E_mat(:, 16), 1e-15);
    r_full  = E_mat(:, 1) ./ max(E_mat(:, 16), 1e-15);
    s.noise_ratio_median = median(r_noise);
    s.noise_ratio_mean   = mean(r_noise);
    s.noise_ratio_p10    = calc_percentile(r_noise, 10);
    s.noise_ratio_p90    = calc_percentile(r_noise, 90);
    s.full_ratio_median  = median(r_full);
    s.full_ratio_mean    = mean(r_full);
    s.full_ratio_p10     = calc_percentile(r_full, 10);
    s.full_ratio_p90     = calc_percentile(r_full, 90);
end

function print_eig_line(label, s)
    fprintf('%-16s | eig(5)/eig(16): med=%7.2f, mean=%7.2f [p10=%6.2f, p90=%7.2f] | eig(1)/eig(16): med=%8.2f, mean=%8.2f [p10=%7.2f, p90=%9.2f]\n', ...
        label, s.noise_ratio_median, s.noise_ratio_mean, s.noise_ratio_p10, s.noise_ratio_p90, ...
        s.full_ratio_median, s.full_ratio_mean, s.full_ratio_p10, s.full_ratio_p90);
end

function ev = build_fb_eigs(x, M)
    N = numel(x);
    L = N - M + 1;
    X = zeros(M, L);
    for l = 1:L
        n_idx = M + l - 1;
        X(:, l) = x(n_idx : -1 : n_idx - M + 1).';
    end
    R = (X * X') / L;
    J = fliplr(eye(M));
    R_fb = 0.5 * (R + J * conj(R) * J);
    R_fb = 0.5 * (R_fb + R_fb');
    ev = sort(real(eig(R_fb)), 'descend');
end

function f_est = tls_esprit_core(x, K, M, fs, fb_avg)
    x = x(:);
    N = numel(x);
    L = N - M + 1;
    X = zeros(M, L);
    for l = 1:L
        X(:, l) = x(l : l + M - 1);
    end
    R = (X * X') / L;
    if fb_avg
        J = fliplr(eye(M));
        R = 0.5 * (R + J * conj(R) * J);
    end
    R = 0.5 * (R + R');
    [V, D_mat] = eig(R);
    [~, ord] = sort(real(diag(D_mat)), 'descend');
    Us = V(:, ord(1:K));
    [~, ~, W] = svd([Us(1:M-1, :), Us(2:M, :)], 'econ');
    W12 = W(1:K, K+1:end);
    W22 = W(K+1:end, K+1:end);
    Phi = -W12 / W22;
    lam = eig(Phi);
    f_est = (angle(lam).' * fs / (2 * pi));
end

function pair_max = match_pair_err(f_est, truth_f, fs, P_perm)
    f_est = f_est(:).';
    delta = abs(mod(bsxfun(@minus, f_est(P_perm), truth_f) + fs/2, fs) - fs/2);
    [~, j] = min(sum(delta.^2, 2));
    ee = delta(j, :);
    pair_max = max(ee(2:3));
end

function [lo, hi] = wilson_ci(k, n)
    z = 1.959963984540054;
    p = k / n;
    denom = 1 + z^2 / n;
    center = (p + z^2 / (2 * n)) / denom;
    half = z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n) / denom;
    lo = max(0, center - half);
    hi = min(1, center + half);
end

function q = calc_percentile(x, p)
    % 纯基础 MATLAB 百分位数（与 prctile 线性插值口径完全一致，零工具箱依赖）
    xs = sort(double(x(:)));
    n = numel(xs);
    pos = (p / 100) * n + 0.5;
    if pos <= 1
        q = xs(1);
    elseif pos >= n
        q = xs(n);
    else
        i0 = floor(pos);
        w  = pos - i0;
        q  = (1 - w) * xs(i0) + w * xs(i0 + 1);
    end
end

function h = firwin_hamming(order, fc_norm)
    M = order; tau = M / 2; k = 0:M; m = k - tau;
    wc = pi * fc_norm;
    h_id = zeros(1, M + 1);
    h_id(m == 0) = wc / pi;
    h_id(m ~= 0) = sin(wc * m(m ~= 0)) ./ (pi * m(m ~= 0));
    win = 0.54 - 0.46 * cos(2 * pi * k / M);
    h = h_id .* win;
    h = h / sum(h);
end

function [ev, cum_pct, kappa] = calc_ar3_theory_ru(ar_a, M, ref_snr_db)
    p = numel(ar_a) - 1;
    F = [-ar_a(2:end); eye(p - 1), zeros(p - 1, 1)];
    Q = zeros(p); Q(1, 1) = 1;
    P_lyap = reshape((eye(p^2) - kron(F, F)) \ Q(:), p, p);
    r_ar = zeros(M, 1);
    r_ar(1:p) = P_lyap(1, 1:p).';
    for lag = (p + 1):M
        r_ar(lag) = -ar_a(2:end) * r_ar(lag - 1 : -1 : lag - p);
    end
    R_u = toeplitz(r_ar / r_ar(1)) + 10^(-ref_snr_db / 10) * eye(M);
    ev = sort(real(eig(R_u)), 'descend');
    cum_pct = cumsum(ev) / sum(ev) * 100;
    kappa = ev(1) / ev(end);
end
