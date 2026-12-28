function out = exp_ch3_aic_mdl_order_v3(in_data_dir, out_dir)
% EXP_CH3_AIC_MDL_ORDER_V3 第3章 3.6.5节 AIC 与 MDL 信号源个数自动估计实验（v3 独立可移植版）
% 对比「四级MWF对消输出（含微弱残余相关干扰与400 Hz LPF带限色噪声）」与「同等SNR理想纯白噪声对照」下，
% M=16（主基线）与 M=32（孔径灵敏度诊断）在 N=64, 128 与 6/15 dB 下的 AIC/MDL 定阶分布。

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
    snrs   = S.snr(:).'; % [6, 15]
    T      = size(S.signals_cancel, 2); % 500
    N_list = cfg.mc.N_list; % [64, 128]
    M_list = [cfg.spec.M_aic_mdl, cfg.spec.M_aic_mdl_diag]; % [16, 32]
    K_true = cfg.uav.K;
    fs     = cfg.fs;
    nfft   = cfg.spec.nfft;
    P_s    = sum(cfg.uav.amps.^2);

    rows = {};
    stats_all = struct();

    for mi = 1:numel(M_list)
        M = M_list(mi);
        % 两种孔径采用完全相同的随机种子，使理想白噪声样本严格配对
        rng(cfg.seed, 'twister');
        for si = 1:2
            snr_db = snrs(si);
            for ni = 1:numel(N_list)
                N = N_list(ni);
                L = N - M + 1;
                for kind = 1:2 % 1: MWF对消输出; 2: 理想白噪声对照
                    K_aic = zeros(T, 1);
                    K_mdl = zeros(T, 1);
                    for tr = 1:T
                        if kind == 1
                            x = reshape(S.signals_cancel(si, tr, 1:N), 1, N);
                        else
                            s_clean = reshape(S.signals_clean(si, tr, 1:N), 1, N);
                            sig2 = P_s / 10^(snr_db / 10);
                            x = s_clean + sqrt(sig2 / 2) * (randn(1, N) + 1j * randn(1, N));
                        end
                        R_hat = build_fb_cov(x, M);
                        res_sn = est_source_num(R_hat, L);
                        K_aic(tr) = res_sn.K_aic;
                        K_mdl(tr) = res_sn.K_mdl;
                    end

                    kind_str = 'MWF对消输出';
                    if kind == 2, kind_str = '理想白噪声对照'; end

                    aic_exact = mean(K_aic == K_true) * 100;
                    aic_under = mean(K_aic <  K_true) * 100;
                    aic_over  = mean(K_aic >  K_true) * 100;
                    mdl_exact = mean(K_mdl == K_true) * 100;
                    mdl_under = mean(K_mdl <  K_true) * 100;
                    mdl_over  = mean(K_mdl >  K_true) * 100;

                    rows(end+1, :) = {M, snr_db, N, kind_str, aic_exact, aic_under, aic_over, ...
                        mdl_exact, mdl_under, mdl_over}; %#ok<AGROW>
                    key = sprintf('M%d_snr%d_N%d_k%d', M, snr_db, N, kind);
                    stats_all.(key) = struct('K_aic', K_aic, 'K_mdl', K_mdl, ...
                        'aic_exact', aic_exact, 'mdl_exact', mdl_exact, ...
                        'aic_mean', mean(K_aic), 'mdl_mean', mean(K_mdl));
                end
            end
        end
    end

    Tbl = cell2table(rows, 'VariableNames', ...
        {'M_dim','SNR_dB','N_samples','Condition','AIC_Exact_Pct','AIC_Under_Pct','AIC_Over_Pct', ...
         'MDL_Exact_Pct','MDL_Under_Pct','MDL_Over_Pct'});
    disp('=== 第3章 3.6.5节 AIC / MDL 信源数自动估计统计 v3 (真值 K=4, M=16 & M=32, 500帧) ===');
    disp(Tbl);
    writetable(Tbl, fullfile(out_dir, 'ch3_aic_mdl_order_v3.csv'), 'Encoding', 'UTF-8');

    % 典型单帧（15 dB 首帧, N=64）阶数错配对 MUSIC 伪谱影响对照（K_hat = 3, 4, 6）
    x_demo = reshape(S.signals_cancel(2, 1, 1:64), 1, 64);
    sub_k3 = freq_subspace(x_demo, 24, 3, fs, nfft, true);
    sub_k4 = freq_subspace(x_demo, 24, 4, fs, nfft, true);
    sub_k6 = freq_subspace(x_demo, 24, 6, fs, nfft, true);

    out.cfg_profile   = cfg.profile;
    out.M_list        = M_list;
    out.summary_table = Tbl;
    out.stats_all     = stats_all;
    out.demo_f_hz     = sub_k4.f_hz;
    out.demo_music_k3 = sub_k3.P_music;
    out.demo_music_k4 = sub_k4.P_music;
    out.demo_music_k6 = sub_k6.P_music;
    save(fullfile(out_dir, 'ch3_aic_mdl_order_v3.mat'), '-struct', 'out');
end

function R_hat = build_fb_cov(x, M)
    N = numel(x);
    L = N - M + 1;
    X = zeros(M, L);
    for l = 1:L
        n_idx = M + l - 1;
        X(:, l) = x(n_idx : -1 : n_idx - M + 1).';
    end
    R = (X * X') / L;
    J = fliplr(eye(M));
    R_hat = 0.5 * (R + J * conj(R) * J);
    R_hat = 0.5 * (R_hat + R_hat');
end
