function out = exp_ch4_adaptive_mwf_compare_v3(out_dir)
% EXP_CH4_ADAPTIVE_MWF_COMPARE_V3 第4章核心算法全口径对照实验（v3 独立可移植版，MATLAB R2024b）
% 相对 v2 升级：
%   1) 100% 相对路径（仅依托包内 src/ 与 config_params.m），默认输出至 <pkg_root>/results；
%   2) 保持固定种子 20261224 与 500 帧实验完全一致；
%   3) 同步计算并保存：
%      - 理论前级 AR(3) + 35 dB 参考噪声 M=8 相关矩阵 R_u 特征值、累积能量与条件数 kappa(R_u)；
%      - 实际过 400 Hz DDC 低通滤波后 500 帧训练段样本 R_u 平均特征值、累积能量与条件数。

    exp_dir  = fileparts(mfilename('fullpath'));
    pkg_root = fileparts(exp_dir);
    if nargin < 1 || isempty(out_dir)
        out_dir = fullfile(pkg_root, 'results');
    end
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end

    addpath(pkg_root, '-begin');
    addpath(fullfile(pkg_root, 'src'), '-begin');

    cfg = config_params('formal_suite');
    rng(cfg.seed, 'twister');

    % 与物理模型 100% 对齐的参数（来自 config_params('formal_suite')）
    fs    = cfg.fs;
    f_uav = cfg.uav.freqs_hz;
    a_uav = cfg.uav.amps;
    ar_a  = cfg.clutter.ar_a;
    h_ch  = cfg.clutter.channel_h(:).';
    h_lpf = firwin_hamming(cfg.ddc_fir_order, cfg.ddc_cutoff);
    h_int = firwin_hamming(cfg.ddc_fir_order, cfg.interp_cutoff);

    N_train  = cfg.filt.N_train;
    N_test   = cfg.filt.N_test;
    M        = cfg.filt.M;
    D_mwf    = cfg.filt.D_mwf;
    snr_db   = cfg.clutter.snr_db_default;
    csr_db   = cfg.clutter.csr_db;
    ref_snr  = cfg.clutter.ref_snr_db;
    N_trials = cfg.mc.N_trials;
    N_learn  = cfg.filt.N_mc_learn;

    % -------------------------------------------------------------------------
    % 0. 理论前级 AR(3) + 35 dB 参考噪声 M=8 Toeplitz 相关矩阵解析特征谱（不消耗随机数）
    % -------------------------------------------------------------------------
    [Ru_theory_eigs, Ru_theory_cum_pct, Ru_theory_kappa] = calc_ar3_theory_ru(ar_a, M, ref_snr);

    % -------------------------------------------------------------------------
    % 1. 严格数值等价核验：讲义算法4.3（阻塞矩阵递推） vs Krylov子空间MWF（[10] Honig & Xiao 2001）
    % -------------------------------------------------------------------------
    [u_chk, d_chk, ~] = gen_real_if_pair(N_train, f_uav, a_uav, ar_a, h_ch, h_lpf, h_int, snr_db, csr_db, ref_snr);
    max_w_diff = zeros(1, M);
    max_e_diff = zeros(1, M);
    for D_k = 1:M
        res_43 = filter_mwf('data', u_chk, d_chk, M, D_k);
        w_kry  = mwf_krylov_weights(u_chk, d_chk, M, D_k);
        U_mat  = build_tap_matrix(u_chk, M);
        e_kry  = d_chk(M:end) - w_kry' * U_mat(:, M:end);
        max_w_diff(D_k) = norm(res_43.w_equiv - w_kry);
        max_e_diff(D_k) = max(abs(res_43.e0(M:end) - e_kry));
    end
    fprintf('[MWF等价核验] D=1..%d 讲义算法4.3与Krylov实现最大权向量差=%.3e, 最大残差差=%.3e\n', ...
        M, max(max_w_diff), max(max_e_diff));

    % -------------------------------------------------------------------------
    % 2. 500 帧独立训练/测试全方法对照（第4章全谱系）
    % -------------------------------------------------------------------------
    method_names = { ...
        '定步长 LMS (算法4.1)', ...
        '归一化 NLMS (4.4.5节)', ...
        '变步长 VSS-LMS (4.4.5节)', ...
        '泄漏 LMS (4.4.5节)', ...
        '单通道 LP 白化 (4.6节)', ...
        '全秩维纳 (4.2.2节)', ...
        '对角加载维纳', ...
        '四级 MWF (算法4.3)'};
    n_methods = numel(method_names);

    sinr_in   = zeros(N_trials, 1);
    sinr_out  = zeros(N_trials, n_methods);
    coh_ratio = zeros(N_trials, n_methods, 4);
    f_probe   = [-100, 40, 180, 191];
    E_probe   = exp(1j * 2 * pi * (0:N_test-1).' * (f_probe / fs));

    mse_lms   = zeros(1, N_train);
    mse_nlms  = zeros(1, N_train);
    mse_vss   = zeros(1, N_train);
    mse_leaky = zeros(1, N_train);
    jmin_ref  = 0;

    Ru_postlpf_eigs_all      = zeros(N_trials, M);
    Ru_postlpf_eigs_norm_all = zeros(N_trials, M);
    Ru_postlpf_R_sum         = zeros(M, M);

    P_s_theory = sum(a_uav.^2);
    p_lp = cfg.filt.lp_order;

    for tr = 1:N_trials
        [u_tr, d_tr, ~]    = gen_real_if_pair(N_train, f_uav, a_uav, ar_a, h_ch, h_lpf, h_int, snr_db, csr_db, ref_snr);
        [u_te, d_te, s_te] = gen_real_if_pair(N_test + M - 1, f_uav, a_uav, ar_a, h_ch, h_lpf, h_int, snr_db, csr_db, ref_snr);

        U_te   = build_tap_matrix(u_te, M);
        U_te_v = U_te(:, M:end);
        d_te_v = d_te(M:end);
        s_te_v = s_te(M:end);

        sinr_in(tr) = 20 * log10(norm(s_te_v) / norm(d_te_v - s_te_v));

        P_u  = mean(abs(u_tr).^2);
        tr_R = M * P_u;

        % 1) 定步长 LMS（算法4.1）
        mu_lms = cfg.filt.lms_mu_scale / tr_R;
        r_lms = filter_wiener_lms(u_tr, d_tr, M, 'lms', struct('mu', mu_lms));
        % 2) 归一化 NLMS（4.4.5节）
        r_nlms = filter_wiener_lms(u_tr, d_tr, M, 'nlms', struct('mu', cfg.filt.nlms_mu, 'eps', cfg.filt.nlms_eps));
        % 3) 变步长 VSS-LMS（4.4.5节）
        r_vss = filter_wiener_lms(u_tr, d_tr, M, 'vss_lms', struct( ...
            'alpha', cfg.filt.vss_alpha, 'gamma', cfg.filt.vss_gamma_scale / (P_u / 100), ...
            'mu_max', cfg.filt.vss_mu_max_scale / tr_R, 'mu_min', cfg.filt.vss_mu_min_scale / tr_R));
        % 4) 泄漏 LMS（4.4.5节）
        r_leaky = filter_wiener_lms(u_tr, d_tr, M, 'leaky_lms', struct('mu', mu_lms, 'alpha', cfg.filt.leaky_alpha));
        % 5) 单通道线性预测 LP 白化（4.6节，无参考通道）
        r_lp = filter_wiener_lms(d_tr, d_tr, p_lp, 'lp_whiten', struct());
        % 6) 全秩维纳滤波（4.2.2节）
        r_wiener = filter_wiener_lms(u_tr, d_tr, M, 'wiener', struct('reg', 0));
        % 7) 对角加载维纳滤波（同时记录过 LPF 后的实际样本相关矩阵 R_u 特征谱）
        U_tr_v = build_tap_matrix(u_tr, M);
        R_tr   = (U_tr_v(:, M:end) * U_tr_v(:, M:end)') / (N_train - M + 1);
        R_tr   = 0.5 * (R_tr + R_tr');
        ev_tr  = sort(real(eig(R_tr)), 'descend');
        Ru_postlpf_eigs_all(tr, :)      = ev_tr.';
        Ru_postlpf_eigs_norm_all(tr, :) = (ev_tr / (sum(ev_tr) / M)).';
        Ru_postlpf_R_sum                = Ru_postlpf_R_sum + R_tr;

        reg_dl = cfg.filt.dl_reg_scale * real(trace(R_tr)) / M;
        r_dl   = filter_wiener_lms(u_tr, d_tr, M, 'wiener', struct('reg', reg_dl));
        % 8) 四级 MWF（讲义算法4.3 阻塞矩阵前后向递推）
        r_mwf4 = filter_mwf('data', u_tr, d_tr, M, D_mwf);

        if tr <= N_learn
            mse_lms   = mse_lms   + r_lms.mse   / N_learn;
            mse_nlms  = mse_nlms  + r_nlms.mse  / N_learn;
            mse_vss   = mse_vss   + r_vss.mse   / N_learn;
            mse_leaky = mse_leaky + r_leaky.mse / N_learn;
            jmin_ref  = jmin_ref  + mean(abs(r_mwf4.e0(M:end)).^2) / N_learn;
        end

        % 冻结训练权值，在独立测试记录上评分
        x_list = cell(1, n_methods);
        x_list{1} = d_te_v - r_lms.w'    * U_te_v;
        x_list{2} = d_te_v - r_nlms.w'   * U_te_v;
        x_list{3} = d_te_v - r_vss.w'    * U_te_v;
        x_list{4} = d_te_v - r_leaky.w'  * U_te_v;
        U_lp_te = zeros(p_lp, N_test + M - 1);
        for kk = 1:p_lp
            U_lp_te(kk, kk+1:end) = d_te(1 : end - kk);
        end
        x_list{5} = d_te_v - r_lp.w' * U_lp_te(:, M:end);
        x_list{6} = d_te_v - r_wiener.w' * U_te_v;
        x_list{7} = d_te_v - r_dl.w'     * U_te_v;
        x_list{8} = d_te_v - r_mwf4.w_equiv' * U_te_v;

        c_true = E_probe \ s_te_v.';
        for m_idx = 1:n_methods
            xm = x_list{m_idx};
            sinr_out(tr, m_idx) = 20 * log10(norm(s_te_v) / norm(xm - s_te_v));
            c_est = E_probe \ xm.';
            coh_ratio(tr, m_idx, :) = (c_est ./ c_true).';
        end
    end

    t_crit    = 1.9647; % df=499 双侧95%
    sinr_mean = mean(sinr_out, 1);
    sinr_ci   = t_crit * std(sinr_out, 0, 1) / sqrt(N_trials);
    gain_mat  = sinr_out - sinr_in;
    gain_mean = mean(gain_mat, 1);
    gain_ci   = t_crit * std(gain_mat, 0, 1) / sqrt(N_trials);
    coh_gain  = squeeze(abs(mean(coh_ratio, 1)));

    % 过 LPF 后样本 R_u 特征谱汇总
    Ru_postlpf_eigs_mean      = mean(Ru_postlpf_eigs_all, 1).';
    Ru_postlpf_eigs_norm_mean = mean(Ru_postlpf_eigs_norm_all, 1).';
    Ru_postlpf_cum_pct        = cumsum(Ru_postlpf_eigs_mean) / sum(Ru_postlpf_eigs_mean) * 100;
    Ru_postlpf_kappa_all      = Ru_postlpf_eigs_all(:, 1) ./ Ru_postlpf_eigs_all(:, end);
    Ru_postlpf_kappa_mean     = mean(Ru_postlpf_kappa_all);
    Ru_postlpf_kappa_median   = median(Ru_postlpf_kappa_all);
    Ru_postlpf_R_mean         = Ru_postlpf_R_sum / N_trials;
    Ru_postlpf_eigs_of_meanR  = sort(real(eig(Ru_postlpf_R_mean)), 'descend');
    Ru_postlpf_kappa_of_meanR = Ru_postlpf_eigs_of_meanR(1) / Ru_postlpf_eigs_of_meanR(end);

    fprintf('\n=== 第4章全方法 500 帧独立测试汇总 (v3, SNR=15 dB, CSR=25 dB, N_train=1024, N_test=128) ===\n');
    fprintf('输入平均 SINR = %.2f dB\n', mean(sinr_in));
    fprintf('%-26s | 输出SINR(dB) | 增益(dB)  | 相干保幅(-100, 40, 180, 191 Hz)\n', '滤波方法');
    fprintf('%s\n', repmat('-', 1, 92));
    for m_idx = 1:n_methods
        fprintf('%-26s | %6.2f ± %.2f | %6.2f    | %.4f, %.4f, %.4f, %.4f\n', ...
            method_names{m_idx}, sinr_mean(m_idx), sinr_ci(m_idx), gain_mean(m_idx), ...
            coh_gain(m_idx, 1), coh_gain(m_idx, 2), coh_gain(m_idx, 3), coh_gain(m_idx, 4));
    end

    fprintf('\n=== 参考通道 M=8 协方差 R_u 特征谱对比（理论前级 AR(3) vs 500帧实际过LPF样本） ===\n');
    fprintf('理论前级 AR(3)+35dB: kappa = %.4e | 特征值 = %s\n', ...
        Ru_theory_kappa, mat2str(Ru_theory_eigs.', 5));
    fprintf('  累积能量(%%)      : %s\n', mat2str(Ru_theory_cum_pct.', 5));
    fprintf('实际过LPF样本(均值): 逐帧均值kappa = %.4e (中位 %.4e), 平均矩阵kappa = %.4e\n', ...
        Ru_postlpf_kappa_mean, Ru_postlpf_kappa_median, Ru_postlpf_kappa_of_meanR);
    fprintf('  归一化均值特征值 : %s\n', mat2str(Ru_postlpf_eigs_norm_mean.', 5));
    fprintf('  原始均值特征值   : %s\n', mat2str(Ru_postlpf_eigs_mean.', 5));
    fprintf('  累积能量(%%)      : %s\n', mat2str(Ru_postlpf_cum_pct.', 5));

    out.cfg_profile               = cfg.profile;
    out.seed                      = cfg.seed;
    out.method_names              = method_names;
    out.max_w_diff                = max_w_diff;
    out.max_e_diff                = max_e_diff;
    out.sinr_in_mean              = mean(sinr_in);
    out.sinr_mean                 = sinr_mean;
    out.sinr_ci                   = sinr_ci;
    out.gain_mean                 = gain_mean;
    out.gain_ci                   = gain_ci;
    out.coh_gain                  = coh_gain;
    out.f_probe                   = f_probe;
    out.mse_lms                   = mse_lms;
    out.mse_nlms                  = mse_nlms;
    out.mse_vss                   = mse_vss;
    out.mse_leaky                 = mse_leaky;
    out.jmin_ref                  = jmin_ref;
    out.P_s_theory                = P_s_theory;
    out.Ru_theory_eigs            = Ru_theory_eigs;
    out.Ru_theory_cum_energy_pct  = Ru_theory_cum_pct;
    out.Ru_theory_kappa           = Ru_theory_kappa;
    out.Ru_postlpf_eigs_all       = Ru_postlpf_eigs_all;
    out.Ru_postlpf_eigs_mean      = Ru_postlpf_eigs_mean;
    out.Ru_postlpf_eigs_norm_mean = Ru_postlpf_eigs_norm_mean;
    out.Ru_postlpf_cum_energy_pct = Ru_postlpf_cum_pct;
    out.Ru_postlpf_kappa_mean     = Ru_postlpf_kappa_mean;
    out.Ru_postlpf_kappa_median   = Ru_postlpf_kappa_median;
    out.Ru_postlpf_eigs_of_meanR  = Ru_postlpf_eigs_of_meanR;
    out.Ru_postlpf_kappa_of_meanR = Ru_postlpf_kappa_of_meanR;

    save(fullfile(out_dir, 'ch4_course_compare_v3.mat'), '-struct', 'out');

    T = table(method_names(:), sinr_mean(:), sinr_ci(:), gain_mean(:), gain_ci(:), ...
        coh_gain(:,1), coh_gain(:,2), coh_gain(:,3), coh_gain(:,4), ...
        'VariableNames', {'Method','Output_SINR_dB','SINR_CI95','Gain_dB','Gain_CI95', ...
        'Gain_m100Hz','Gain_40Hz','Gain_180Hz','Gain_191Hz'});
    writetable(T, fullfile(out_dir, 'ch4_course_compare_v3.csv'), 'Encoding', 'UTF-8');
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

function [r_bb, d_bb, s_bb] = gen_real_if_pair(N, freqs, amps, ar_a, h_ch, h_lpf, h_int, snr_db, csr_db, ref_snr_db)
    L = N + 64;
    phases = 2 * pi * rand(1, numel(freqs));
    t_if = (0:(4*L - 1)) / 4000;
    s_if = zeros(1, 4*L);
    for k = 1:numel(freqs)
        s_if = s_if + amps(k) * exp(1j * (2 * pi * freqs(k) * t_if + phases(k)));
    end

    w_ar = (randn(1, L + 504) + 1j * randn(1, L + 504)) / sqrt(2);
    c_all = filter(1, ar_a, w_ar);
    c = c_all(501:end);
    d_c_all = filter(h_ch, 1, c);
    d_c = d_c_all(5:end);
    c_u = c(5:end);

    scale = norm(amps) * 10^(csr_db / 20) * sqrt(L) / norm(d_c);
    u_base = scale * c_u;
    u_base = u_base + ((randn(1, L) + 1j * randn(1, L)) / sqrt(2)) * (norm(u_base) / sqrt(L)) * 10^(-ref_snr_db / 20);
    d_base = scale * d_c;

    u_up = upsample_fir(u_base, 4, h_int);
    d_up = upsample_fir(d_base, 4, h_int) + s_if;

    osc = repmat([1, 1j, -1, -1j], 1, L);
    y_ref = real(u_up .* osc);
    y_main = real(d_up .* osc);

    sigma_if = norm(amps) * 10^(-snr_db / 20) / (2 * norm(h_lpf));
    y_main = y_main + sigma_if * randn(1, 4*L);

    r_all = downsample_fir(2 * y_ref .* conj(osc), 4, h_lpf);
    d_all = downsample_fir(2 * y_main .* conj(osc), 4, h_lpf);
    s_all = s_if(1:4:end);

    r_bb = r_all(33 : end - 32);
    d_bb = d_all(33 : end - 32);
    s_bb = s_all(33 : end - 32);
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

function y = upsample_fir(x, up, h)
    N = numel(x);
    z = zeros(1, N * up);
    z(1:up:end) = x * up;
    tau = (numel(h) - 1) / 2;
    yf = conv(z, h);
    y = yf(tau + 1 : tau + N * up);
end

function y = downsample_fir(x, down, h)
    N = numel(x);
    tau = (numel(h) - 1) / 2;
    yf = conv(x, h);
    y_flt = yf(tau + 1 : tau + N);
    y = y_flt(1:down:end);
end

function U = build_tap_matrix(u, M)
    N = numel(u);
    U = zeros(M, N);
    for k = 1:M
        U(k, k:N) = u(1 : N - k + 1);
    end
end

function w = mwf_krylov_weights(u, d, M, D)
    % 按 d_hat(n) = w^H * u(n) 约定直接构造 Krylov 子空间降秩维纳权向量（[10] Honig & Xiao 2001）
    U   = build_tap_matrix(u, M);
    U_v = U(:, M:end); % M x L
    z   = d(M:end).';  % L x 1
    L   = size(U_v, 2);
    R0  = (U_v * U_v') / L;
    p0  = (U_v * conj(z)) / L;

    V = zeros(M, D);
    v = p0;
    for i = 1:D
        for pass = 1:2
            if i > 1
                v = v - V(:, 1:i-1) * (V(:, 1:i-1)' * v);
            end
        end
        V(:, i) = v / norm(v);
        v = R0 * V(:, i);
    end
    B_mat = (V' * U_v)'; % L x D
    c = B_mat \ conj(z);
    w = V * c;
end
