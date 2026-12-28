function out = exp_ch3_full_spectrum_compare_v3(in_data_dir, out_dir)
% EXP_CH3_FULL_SPECTRUM_COMPARE_V3 第3章全谱系 + 128点8方法全指标对照（500帧完全同帧，v3 独立可移植版）
% 相对 v2 升级：
%   1) 100% 相对路径（默认读取 <pkg_root>/input_data，输出至 <pkg_root>/results）；
%   2) 保留 N=64 全部 13 种方法 500 帧完全同帧对照；
%   3) 升级 N=128 (15 dB, 500 帧) 为全部 8 种代表方法同帧全口径对照：
%      AR(24)、MVDR 功率谱、MVDR 幅度谱、前向 APES、前后向 APES、投影 ESPRIT (M=32, FB)、
%      Root-MUSIC、OMP + 联合拟合；完整记录逐帧 e180/e191/emax、<5.5 Hz 与 <2 Hz 计数/比例/95%CI、
%      中位与 P90 误差、已分辨帧符号偏差、估计间距中位/均值以及原生/补LS双口径幅误，
%      并额外导出独立表格 ch3_n128_compare_v3.csv。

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

    cfg = config_params('formal_suite');
    S = load(fullfile(in_data_dir, 'course_eval_samples.mat'));
    snrs = S.snr(:).'; % [6, 15]
    fs   = cfg.fs;
    N    = cfg.spec.N_short;
    nfft = cfg.spec.nfft;
    K    = cfg.uav.K;
    truth_f = cfg.uav.freqs_hz; % [40, 180, 191, -100]
    truth_a = cfg.uav.amps;
    P_perm  = perms(1:K);

    M_mvdr64   = cfg.spec.M_mvdr_64;       % 24
    M_mvdr128  = cfg.spec.M_mvdr_128;      % 32
    M_music    = cfg.spec.M_sub_music;     % 32
    M_esp311   = cfg.spec.M_sub_esprit311; % 16

    method_names = { ...
        '矩形窗周期图 (3.1.2节)', ...
        '海明窗周期图 (3.1.2节)', ...
        'Welch 平均周期图 (3.1.4节)', ...
        'AR(16) 参数谱 (算法3.2-3.3)', ...
        'MVDR 功率谱 (算法3.6, M=24, FB)', ...
        'MVDR 幅度谱 (Capon, M=24, FB)', ...
        'APES 幅相联合 (算法3.7, M=24, noFB)', ...
        'APES 幅相联合 (修正FB-APES, M=24, FB)', ...
        'Root-MUSIC (算法3.9, M=32, FB)', ...
        'ESPRIT (算法3.11, M=16, noFB)', ...
        'ESPRIT (算法3.11投影子空间, M=32, FB)', ...
        'TLS-ESPRIT (前后向平滑, M=32, FB)', ...
        'OMP + 连续频率联合拟合'};
    n_methods = numel(method_names);
    T = size(S.signals_cancel, 2); % 500

    ok_count           = zeros(2, n_methods);
    tight_count        = zeros(2, n_methods);
    wilson_lo          = zeros(2, n_methods);
    wilson_hi          = zeros(2, n_methods);
    med_max_err        = zeros(2, n_methods);
    p90_max_err        = zeros(2, n_methods);
    med_amp_err_native = zeros(2, n_methods);
    med_amp_err_ls     = zeros(2, n_methods);

    all_pair_max_err       = zeros(2, n_methods, T);
    all_amp_rel_err_native = zeros(2, n_methods, T);
    all_amp_rel_err_ls     = zeros(2, n_methods, T);

    fb_apes_clamped_total   = zeros(2, 1);
    nofb_apes_clamped_total = zeros(2, 1);
    esprit311_fallback_cnt  = zeros(2, 1);

    % 额外诊断：TLS-ESPRIT (M=16, noFB) 与算法3.11同口径对比
    tls16_pair_err = zeros(2, T);
    tls16_amp_err  = zeros(2, T);

    frame1 = struct();
    f_axis = (-nfft/2 : nfft/2 - 1) * (fs / nfft);
    w_hamm = 0.54 - 0.46 * cos(2 * pi * (0:N-1) / (N - 1));
    w_hamm_pow = sum(w_hamm.^2);

    for si = 1:2
        for tr = 1:T
            x = reshape(S.signals_cancel(si, tr, 1:N), 1, N);

            % 1) 矩形窗周期图
            P_rect = abs(fftshift(fft(x, nfft))).^2 / N;
            f1 = pick_top_k_peaks(P_rect, f_axis, K);
            a1_ls = abs(fit_complex_amps(x, f1, fs));

            % 2) 海明窗周期图
            P_hamm = abs(fftshift(fft(x .* w_hamm, nfft))).^2 / w_hamm_pow;
            f2 = pick_top_k_peaks(P_hamm, f_axis, K);
            a2_ls = abs(fit_complex_amps(x, f2, fs));

            % 3) Welch & 4) AR(16)
            cl = spec_classic_ar(x, fs, nfft, struct( ...
                'welch_win', cfg.spec.welch_win, ...
                'welch_overlap', cfg.spec.welch_overlap, ...
                'ar_order', cfg.spec.ar_order));
            f3 = pick_top_k_peaks(cl.S_welch, cl.f_hz, K);
            a3_ls = abs(fit_complex_amps(x, f3, fs));

            f4 = pick_top_k_peaks(cl.S_ar, cl.f_hz, K);
            a4_ls = abs(fit_complex_amps(x, f4, fs));

            % 5) MVDR 功率谱 & 6) MVDR 幅度谱 & 8) 修正秩-2 FB-APES ([12] Li & Stoica 1996)
            ma_fb = spec_mvdr_apes(x, M_mvdr64, fs, nfft, true);
            fb_apes_clamped_total(si) = fb_apes_clamped_total(si) + ma_fb.n_clamped;

            [f5, idx5] = pick_top_k_peaks(ma_fb.P_mvdr, ma_fb.f_hz, K);
            a5_nat = ma_fb.amp_mvdr(idx5);
            a5_ls  = abs(fit_complex_amps(x, f5, fs));

            [f6, idx6] = pick_top_k_peaks(ma_fb.amp_mvdr, ma_fb.f_hz, K);
            a6_nat = ma_fb.amp_mvdr(idx6);
            a6_ls  = abs(fit_complex_amps(x, f6, fs));

            % 7) 忠实讲义前向 APES (算法3.7, M=24, noFB)
            ma_nofb = spec_mvdr_apes(x, M_mvdr64, fs, nfft, false);
            nofb_apes_clamped_total(si) = nofb_apes_clamped_total(si) + ma_nofb.n_clamped;

            [f7, idx7] = pick_top_k_peaks(ma_nofb.amp_apes, ma_nofb.f_hz, K);
            a7_nat = ma_nofb.amp_apes(idx7);
            a7_ls  = abs(fit_complex_amps(x, f7, fs));

            % 8) 修正秩-2 FB-APES (M=24, FB)
            [f8, idx8] = pick_top_k_peaks(ma_fb.amp_apes, ma_fb.f_hz, K);
            a8_nat = ma_fb.amp_apes(idx8);
            a8_ls  = abs(fit_complex_amps(x, f8, fs));

            % 9) Root-MUSIC (算法3.9, M=32, FB) & 11) ESPRIT 投影子空间 (M=32, FB)
            sub32 = freq_subspace(x, M_music, K, fs, nfft, true);
            f9    = sub32.f_rootmusic_hz;
            a9_ls = abs(fit_complex_amps(x, f9, fs));

            f11    = sub32.f_esprit_proj_hz;
            a11_ls = abs(fit_complex_amps(x, f11, fs));

            % 10) 忠实讲义 ESPRIT (算法3.11, M=16, noFB)
            sub16 = freq_subspace(x, M_esp311, K, fs, nfft, false);
            f10    = sub16.f_esprit_hz;
            a10_ls = abs(fit_complex_amps(x, f10, fs));
            if sub16.fallback_used
                esprit311_fallback_cnt(si) = esprit311_fallback_cnt(si) + 1;
            end

            % 12) TLS-ESPRIT (前后向平滑, M=32, FB)
            f12    = tls_esprit_core(x, K, M_music, fs, true);
            a12_ls = abs(fit_complex_amps(x, f12, fs));

            % 13) OMP + 连续频率联合拟合
            [f13, a13_omp] = omp_joint_fit(x, K, fs);

            % 诊断：TLS-ESPRIT (M=16, noFB)
            f_tls16 = tls_esprit_core(x, K, M_esp311, fs, false);
            a_tls16 = abs(fit_complex_amps(x, f_tls16, fs));
            [e_t16, p_t16] = match_errors(f_tls16, truth_f, fs, P_perm);
            tls16_pair_err(si, tr) = max(e_t16(2:3));
            tls16_amp_err(si, tr)  = mean(abs(a_tls16(p_t16) - truth_a) ./ truth_a) * 100;

            f_cell     = {f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12, f13};
            a_nat_cell = {a1_ls, a2_ls, a3_ls, a4_ls, a5_nat, a6_nat, a7_nat, a8_nat, a9_ls, a10_ls, a11_ls, a12_ls, a13_omp};
            a_ls_cell  = {a1_ls, a2_ls, a3_ls, a4_ls, a5_ls,  a6_ls,  a7_ls,  a8_ls,  a9_ls, a10_ls, a11_ls, a12_ls, a13_omp};

            for mi = 1:n_methods
                [err_f, perm_idx] = match_errors(f_cell{mi}, truth_f, fs, P_perm);
                pair_max = max(err_f(2:3));
                all_pair_max_err(si, mi, tr) = pair_max;

                a_nat_m = a_nat_cell{mi}(perm_idx);
                a_ls_m  = a_ls_cell{mi}(perm_idx);
                all_amp_rel_err_native(si, mi, tr) = mean(abs(a_nat_m - truth_a) ./ truth_a) * 100;
                all_amp_rel_err_ls(si, mi, tr)     = mean(abs(a_ls_m  - truth_a) ./ truth_a) * 100;
            end

            if si == 2 && tr == 1
                frame1.f_hz          = f_axis;
                frame1.P_rect        = P_rect;
                frame1.P_welch       = cl.S_welch;
                frame1.P_ar          = cl.S_ar;
                frame1.P_mvdr        = ma_fb.P_mvdr;
                frame1.amp_mvdr      = ma_fb.amp_mvdr;
                frame1.amp_apes_nofb = ma_nofb.amp_apes;
                frame1.amp_apes_fb   = ma_fb.amp_apes;
                frame1.P_music       = sub32.P_music;
                frame1.f_est         = f_cell;
                frame1.a_est_native  = a_nat_cell;
                frame1.a_est_ls      = a_ls_cell;
                frame1.truth_f       = truth_f;
                frame1.truth_a       = truth_a;
            end
        end

        for mi = 1:n_methods
            pm     = squeeze(all_pair_max_err(si, mi, :));
            ae_nat = squeeze(all_amp_rel_err_native(si, mi, :));
            ae_ls  = squeeze(all_amp_rel_err_ls(si, mi, :));
            ok = sum(pm < 5.5);
            tg = sum(pm < 2.0);
            [lo, hi] = wilson_ci(ok, T);
            ok_count(si, mi)           = ok;
            tight_count(si, mi)        = tg;
            wilson_lo(si, mi)          = lo * 100;
            wilson_hi(si, mi)          = hi * 100;
            med_max_err(si, mi)        = median(pm);
            p90_max_err(si, mi)        = calc_percentile(pm, 90);
            med_amp_err_native(si, mi) = median(ae_nat);
            med_amp_err_ls(si, mi)     = median(ae_ls);
        end
    end

    fprintf('\n=== 第3章全谱系 v3 500 帧完全同帧对照 (N=64, 双频180/191 Hz, 间隔11 Hz) ===\n');
    fprintf('%-38s | 6dB成功 | 15dB成功 [95%%CI]     | <2Hz    | 15dB中位 | 原生幅误 | 补LS幅误\n', '方法');
    fprintf('%s\n', repmat('-', 1, 126));
    for mi = 1:n_methods
        fprintf('%-38s | %5.1f%%  | %5.1f%% [%4.1f,%4.1f] | %3d/500 | %6.2fHz | %6.2f%%  | %6.2f%%\n', ...
            method_names{mi}, ...
            ok_count(1, mi)/T*100, ok_count(2, mi)/T*100, wilson_lo(2, mi), wilson_hi(2, mi), ...
            tight_count(2, mi), med_max_err(2, mi), med_amp_err_native(2, mi), med_amp_err_ls(2, mi));
    end

    fprintf('\n[诊断] FB-APES n_clamped 总计: 6dB=%d, 15dB=%d; noFB-APES n_clamped 总计: 6dB=%d, 15dB=%d\n', ...
        fb_apes_clamped_total(1), fb_apes_clamped_total(2), nofb_apes_clamped_total(1), nofb_apes_clamped_total(2));
    fprintf('[诊断] ESPRIT 算法3.11 (M=16, noFB) 奇异回退次数: 6dB=%d/500, 15dB=%d/500\n', ...
        esprit311_fallback_cnt(1), esprit311_fallback_cnt(2));

    tls16_diag = struct();
    for si = 1:2
        pm16 = tls16_pair_err(si, :);
        tls16_diag.ok_count(si)    = sum(pm16 < 5.5);
        tls16_diag.ok_rate_pct(si) = mean(pm16 < 5.5) * 100;
        tls16_diag.tight_count(si) = sum(pm16 < 2.0);
        tls16_diag.med_err_hz(si)  = median(pm16);
        tls16_diag.p90_err_hz(si)  = calc_percentile(pm16, 90);
        tls16_diag.med_amp_ls(si)  = median(tls16_amp_err(si, :));
    end
    fprintf('[诊断] TLS-ESPRIT (M=16, noFB): 6dB=%.1f%% (%d/500), 15dB=%.1f%% (%d/500), 15dB<2Hz=%d/500, 中位误差=%.2f Hz, 补LS幅误=%.2f%%\n', ...
        tls16_diag.ok_rate_pct(1), tls16_diag.ok_count(1), ...
        tls16_diag.ok_rate_pct(2), tls16_diag.ok_count(2), ...
        tls16_diag.tight_count(2), tls16_diag.med_err_hz(2), tls16_diag.med_amp_ls(2));

    % -------------------------------------------------------------------------
    % 升级补充对照：N=128 (15 dB, 500 帧) — 全部 8 种代表方法完整同帧评测
    % -------------------------------------------------------------------------
    N128 = cfg.spec.N_long;
    n128_names = { ...
        'AR(24)', ...
        'MVDR 功率谱 (M=32, FB)', ...
        'MVDR 幅度谱 (M=32, FB)', ...
        '前向 APES (M=32, noFB)', ...
        '前后向 APES (M=32, FB)', ...
        '投影 ESPRIT (M=32, FB)', ...
        'Root-MUSIC (M=32, FB)', ...
        'OMP + 联合拟合'};
    n_m128 = numel(n128_names);
    e180_128      = zeros(n_m128, T);
    e191_128      = zeros(n_m128, T);
    emax_128      = zeros(n_m128, T);
    s180_128      = zeros(n_m128, T);
    s191_128      = zeros(n_m128, T);
    gap_128       = zeros(n_m128, T);
    amp128_native = zeros(n_m128, T);
    amp128_ls     = zeros(n_m128, T);
    n128_fb_clamped = 0;

    for tr = 1:T
        x128 = reshape(S.signals_cancel(2, tr, 1:N128), 1, N128);

        % 1) AR(24)
        cl128 = spec_classic_ar(x128, fs, nfft, struct('welch_win', 64, 'welch_overlap', 32, 'ar_order', cfg.spec.ar_order_128));
        f_ar = pick_top_k_peaks(cl128.S_ar, cl128.f_hz, K);
        a_ar = abs(fit_complex_amps(x128, f_ar, fs));

        % 2) MVDR 功率谱, 3) MVDR 幅度谱, 5) 前后向 APES
        ma128_fb = spec_mvdr_apes(x128, M_mvdr128, fs, nfft, true);
        n128_fb_clamped = n128_fb_clamped + ma128_fb.n_clamped;

        [f_mvp, idx_mvp] = pick_top_k_peaks(ma128_fb.P_mvdr, ma128_fb.f_hz, K);
        a_mvp_nat = ma128_fb.amp_mvdr(idx_mvp);
        a_mvp_ls  = abs(fit_complex_amps(x128, f_mvp, fs));

        [f_mva, idx_mva] = pick_top_k_peaks(ma128_fb.amp_mvdr, ma128_fb.f_hz, K);
        a_mva_nat = ma128_fb.amp_mvdr(idx_mva);
        a_mva_ls  = abs(fit_complex_amps(x128, f_mva, fs));

        % 4) 前向 APES
        ma128_nofb = spec_mvdr_apes(x128, M_mvdr128, fs, nfft, false);
        [f_apn, idx_apn] = pick_top_k_peaks(ma128_nofb.amp_apes, ma128_nofb.f_hz, K);
        a_apn_nat = ma128_nofb.amp_apes(idx_apn);
        a_apn_ls  = abs(fit_complex_amps(x128, f_apn, fs));

        % 5) 前后向 APES
        [f_apf, idx_apf] = pick_top_k_peaks(ma128_fb.amp_apes, ma128_fb.f_hz, K);
        a_apf_nat = ma128_fb.amp_apes(idx_apf);
        a_apf_ls  = abs(fit_complex_amps(x128, f_apf, fs));

        % 6) 投影 ESPRIT (M=32, FB) & 7) Root-MUSIC (M=32, FB)
        sub128 = freq_subspace(x128, M_mvdr128, K, fs, nfft, true);
        f_ep   = sub128.f_esprit_proj_hz;
        a_ep   = abs(fit_complex_amps(x128, f_ep, fs));
        f_rm   = sub128.f_rootmusic_hz;
        a_rm   = abs(fit_complex_amps(x128, f_rm, fs));

        % 8) OMP + 联合拟合
        [f_omp, a_omp] = omp_joint_fit(x128, K, fs);

        f128_c = {f_ar, f_mvp, f_mva, f_apn, f_apf, f_ep, f_rm, f_omp};
        an128  = {a_ar, a_mvp_nat, a_mva_nat, a_apn_nat, a_apf_nat, a_ep, a_rm, a_omp};
        al128  = {a_ar, a_mvp_ls,  a_mva_ls,  a_apn_ls,  a_apf_ls,  a_ep, a_rm, a_omp};

        for mi = 1:n_m128
            [ee, pp] = match_errors(f128_c{mi}, truth_f, fs, P_perm);
            f_m = f128_c{mi}(pp);
            e180_128(mi, tr)      = ee(2);
            e191_128(mi, tr)      = ee(3);
            emax_128(mi, tr)      = max(ee(2:3));
            s180_128(mi, tr)      = wrap_signed_diff(f_m(2), 180, fs);
            s191_128(mi, tr)      = wrap_signed_diff(f_m(3), 191, fs);
            gap_128(mi, tr)       = wrap_signed_diff(f_m(3), f_m(2), fs);
            amp128_native(mi, tr) = mean(abs(an128{mi}(pp) - truth_a) ./ truth_a) * 100;
            amp128_ls(mi, tr)     = mean(abs(al128{mi}(pp) - truth_a) ./ truth_a) * 100;
        end
    end

    n128_compare = struct();
    n128_compare.method_names          = n128_names;
    n128_compare.fb_apes_clamped_total = n128_fb_clamped;
    n128_compare.e180                  = e180_128;
    n128_compare.e191                  = e191_128;
    n128_compare.emax                  = emax_128;
    n128_compare.s180                  = s180_128;
    n128_compare.s191                  = s191_128;
    n128_compare.est_gap               = gap_128;
    n128_compare.amp_native_pct        = amp128_native;
    n128_compare.amp_ls_pct            = amp128_ls;

    fprintf('\n=== 升级补充对照 N=128 (15 dB, 500 帧, 8方法全口径统计) ===\n');
    fprintf('%-26s | <5.5Hz [95%%CI]       | <2Hz [95%%CI]         | Med/P90(Hz) | Bias180/191(已分辨均值) | Gap中位/均值 | 原生/补LS幅误\n', '方法');
    fprintf('%s\n', repmat('-', 1, 146));
    for mi = 1:n_m128
        em   = emax_128(mi, :);
        mask = (em < 5.5);
        ok128 = sum(mask);
        tg128 = sum(em < 2.0);
        [ok_lo, ok_hi] = wilson_ci(ok128, T);
        [tg_lo, tg_hi] = wilson_ci(tg128, T);

        me128  = median(em);
        p90128 = calc_percentile(em, 90);
        amn128 = median(amp128_native(mi, :));
        aml128 = median(amp128_ls(mi, :));

        if ok128 > 0
            b180_mean = mean(s180_128(mi, mask));
            b180_med  = median(s180_128(mi, mask));
            b191_mean = mean(s191_128(mi, mask));
            b191_med  = median(s191_128(mi, mask));
            gap_med   = median(gap_128(mi, mask));
            gap_mean  = mean(gap_128(mi, mask));
            amn_res   = median(amp128_native(mi, mask));
            aml_res   = median(amp128_ls(mi, mask));
        else
            b180_mean = NaN; b180_med = NaN; b191_mean = NaN; b191_med = NaN;
            gap_med = NaN; gap_mean = NaN; amn_res = NaN; aml_res = NaN;
        end

        n128_compare.ok_count(mi)              = ok128;
        n128_compare.ok_pct(mi)                = ok128 / T * 100;
        n128_compare.ok_ci_lo(mi)              = ok_lo * 100;
        n128_compare.ok_ci_hi(mi)              = ok_hi * 100;
        n128_compare.tight_count(mi)           = tg128;
        n128_compare.tight_pct(mi)             = tg128 / T * 100;
        n128_compare.tight_ci_lo(mi)           = tg_lo * 100;
        n128_compare.tight_ci_hi(mi)           = tg_hi * 100;
        n128_compare.med_err_hz(mi)            = me128;
        n128_compare.p90_err_hz(mi)            = p90128;
        n128_compare.bias180_res_mean(mi)      = b180_mean;
        n128_compare.bias180_res_med(mi)       = b180_med;
        n128_compare.bias191_res_mean(mi)      = b191_mean;
        n128_compare.bias191_res_med(mi)       = b191_med;
        n128_compare.gap_res_med(mi)           = gap_med;
        n128_compare.gap_res_mean(mi)          = gap_mean;
        n128_compare.med_amp_native_pct(mi)    = amn128;
        n128_compare.med_amp_ls_pct(mi)        = aml128;
        n128_compare.med_amp_native_res_pct(mi)= amn_res;
        n128_compare.med_amp_ls_res_pct(mi)    = aml_res;

        fprintf('%-26s | %5.1f%% [%4.1f,%4.1f]  | %5.1f%% [%4.1f,%4.1f]  | %4.2f / %5.2f | %+5.2f / %+5.2f Hz       | %5.2f / %5.2f | %5.2f%% / %5.2f%%\n', ...
            n128_names{mi}, ...
            ok128/T*100, ok_lo*100, ok_hi*100, ...
            tg128/T*100, tg_lo*100, tg_hi*100, ...
            me128, p90128, b180_mean, b191_mean, gap_med, gap_mean, amn128, aml128);
    end
    fprintf('[诊断] N=128 FB-APES n_clamped 总计 = %d\n', n128_fb_clamped);

    % 汇总输出并保存
    out.cfg_profile             = cfg.profile;
    out.method_names            = method_names;
    out.snrs                    = snrs;
    out.T                       = T;
    out.ok_rate_pct             = ok_count / T * 100;
    out.ok_count                = ok_count;
    out.tight_count             = tight_count;
    out.wilson_lo               = wilson_lo;
    out.wilson_hi               = wilson_hi;
    out.med_max_err             = med_max_err;
    out.p90_max_err             = p90_max_err;
    out.med_amp_err_native      = med_amp_err_native;
    out.med_amp_err_ls          = med_amp_err_ls;
    out.all_pair_max_err        = all_pair_max_err;
    out.all_amp_rel_err_native  = all_amp_rel_err_native;
    out.all_amp_rel_err_ls      = all_amp_rel_err_ls;
    out.fb_apes_clamped_total   = fb_apes_clamped_total;
    out.nofb_apes_clamped_total = nofb_apes_clamped_total;
    out.esprit311_fallback_cnt  = esprit311_fallback_cnt;
    out.tls_esprit_m16_nofb     = tls16_diag;
    out.n128_compare            = n128_compare;
    out.frame1                  = frame1;

    save(fullfile(out_dir, 'ch3_course_compare_v3.mat'), '-struct', 'out');

    Tbl64 = table(method_names(:), ...
        out.ok_rate_pct(1,:).', out.ok_rate_pct(2,:).', wilson_lo(2,:).', wilson_hi(2,:).', ...
        tight_count(2,:).', med_max_err(2,:).', p90_max_err(2,:).', ...
        med_amp_err_native(2,:).', med_amp_err_ls(2,:).', ...
        'VariableNames', {'Method','Rate6dB_Pct','Rate15dB_Pct','CI15_Lo','CI15_Hi', ...
        'Tight15dB_Count','MedErr15dB_Hz','P90Err15dB_Hz', ...
        'MedAmpErr15dB_Native_Pct','MedAmpErr15dB_LS_Pct'});
    writetable(Tbl64, fullfile(out_dir, 'ch3_course_compare_v3.csv'), 'Encoding', 'UTF-8');

    Tbl128 = table(n128_names(:), ...
        n128_compare.ok_count(:), n128_compare.ok_pct(:), n128_compare.ok_ci_lo(:), n128_compare.ok_ci_hi(:), ...
        n128_compare.tight_count(:), n128_compare.tight_pct(:), n128_compare.tight_ci_lo(:), n128_compare.tight_ci_hi(:), ...
        n128_compare.med_err_hz(:), n128_compare.p90_err_hz(:), ...
        n128_compare.bias180_res_mean(:), n128_compare.bias180_res_med(:), ...
        n128_compare.bias191_res_mean(:), n128_compare.bias191_res_med(:), ...
        n128_compare.gap_res_med(:), n128_compare.gap_res_mean(:), ...
        n128_compare.med_amp_native_pct(:), n128_compare.med_amp_ls_pct(:), ...
        n128_compare.med_amp_native_res_pct(:), n128_compare.med_amp_ls_res_pct(:), ...
        'VariableNames', {'Method','OK_Count','OK_Pct','OK_CI_Lo','OK_CI_Hi', ...
        'Tight2Hz_Count','Tight2Hz_Pct','Tight2Hz_CI_Lo','Tight2Hz_CI_Hi', ...
        'MedErr_Hz','P90Err_Hz','Bias180_ResMean_Hz','Bias180_ResMed_Hz', ...
        'Bias191_ResMean_Hz','Bias191_ResMed_Hz','EstGap_ResMed_Hz','EstGap_ResMean_Hz', ...
        'MedAmpErr_Native_Pct','MedAmpErr_LS_Pct','MedAmpErr_Native_Res_Pct','MedAmpErr_LS_Res_Pct'});
    writetable(Tbl128, fullfile(out_dir, 'ch3_n128_compare_v3.csv'), 'Encoding', 'UTF-8');
end

function d = wrap_signed_diff(a, b, fs)
    d = mod(a - b + fs / 2, fs) - fs / 2;
end

function [f_pks, idx_out] = pick_top_k_peaks(P, f_hz, K)
    P = real(P(:).');
    P_prev = [P(end), P(1:end-1)];
    P_next = [P(2:end), P(1)];
    pk = find((P > P_prev) & (P >= P_next));
    if isempty(pk)
        [~, idx_max] = max(P);
        idx_out = repmat(idx_max, 1, K);
        f_pks = f_hz(idx_out);
        return;
    end
    [~, ord] = sort(P(pk), 'descend');
    pk_sorted = pk(ord);
    if numel(pk_sorted) >= K
        idx_out = pk_sorted(1:K);
    else
        idx_out = [pk_sorted, repmat(pk_sorted(1), 1, K - numel(pk_sorted))];
    end
    f_pks = f_hz(idx_out);
end

function a = fit_complex_amps(x, f_hz, fs)
    n = (0:(numel(x) - 1)).' / fs;
    E = exp(1j * 2 * pi * n * f_hz(:).');
    a = (pinv(E, 1e-6) * x(:)).';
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

function [f, amp] = omp_joint_fit(x, K, fs)
    z = x(:);
    n = numel(z); m = 4096;
    axisf = [0:m/2-1, -m/2:-1].' * (fs / m);
    t = ((0:n-1).' - (n - 1) / 2) / fs;
    f = zeros(1, 0); r = z;
    for k = 1:K
        q = abs(fft(r, m));
        for j = 1:k-1
            q(abs(mod(axisf - f(j) + fs/2, fs) - fs/2) < 0.2 * fs / n) = 0;
        end
        [~, idx] = max(q);
        f = [f, axisf(idx)]; %#ok<AGROW>
        A = exp(2i * pi * t * f);
        r = z - A * (A \ z);
    end
    for it = 1:5
        A = exp(2i * pi * t * f);
        a = A \ z;
        r = z - A * a;
        D = bsxfun(@times, A, (2i * pi * t) * a.');
        B = D - A * (A \ D);
        step = [real(B); imag(B)] \ [real(r); imag(r)];
        step = min(max(step, -fs / (2 * n)), fs / (2 * n));
        if max(abs(step)) < 1e-5, break; end
        accept = false;
        for alpha = 2.^(0:-1:-4)
            v = mod(f + alpha * step.' + fs/2, fs) - fs/2;
            dist = abs(mod(bsxfun(@minus, v, v.') + fs/2, fs) - fs/2) + fs * eye(K);
            if min(dist(:)) < 0.2 * fs / n, continue; end
            V = exp(2i * pi * t * v);
            if norm(z - V * (V \ z)) < norm(r)
                f = v; accept = true; break;
            end
        end
        if ~accept, break; end
    end
    A = exp(2i * pi * t * f);
    amp = abs((A \ z).');
end

function [err_matched, best_perm] = match_errors(f_est, truth_f, fs, P_perm)
    f_est = f_est(:).';
    delta = abs(mod(bsxfun(@minus, f_est(P_perm), truth_f) + fs/2, fs) - fs/2);
    [~, j] = min(sum(delta.^2, 2));
    err_matched = delta(j, :);
    best_perm = P_perm(j, :);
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
