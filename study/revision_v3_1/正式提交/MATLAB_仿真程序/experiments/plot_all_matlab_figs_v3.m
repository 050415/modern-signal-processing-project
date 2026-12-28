function plot_all_matlab_figs_v3(in_data_dir, res_dir, out_fig_dir)
% PLOT_ALL_MATLAB_FIGS_V3 一线顶刊（IEEE TSP / TWC / Nature Comm. 级）极简原生 MATLAB R2024b 仿真图脚本 (v3)
%
% 用法：
%   plot_all_matlab_figs_v3()
%   plot_all_matlab_figs_v3(in_data_dir, res_dir, out_fig_dir)
%
% 默认路径（全部由 mfilename('fullpath') 动态推导）：
%   in_data_dir = <pkg_root>/input_data
%   res_dir     = <pkg_root>/results
%   out_fig_dir = <pkg_root>/figures
%
% v3 升级要点：
%   1) 严格继承极简顶刊美学规范（600 DPI 不透明 RGB .png + 矢量 .pdf，零数值标签/零置信区间/零漂浮注释）；
%   2) 升级 Fig6(b) 为「128 点下 MDL 双孔径对照 (M=16 vs M=32)」，4 组极简横轴
%      (白噪声 6 dB / 白噪声 15 dB / MWF 6 dB / MWF 15 dB)，直观呈现白噪声 6 dB 下
%      M=16 -> M=32 孔径跃升 (1.6% -> 98.8%) 与 MWF 色噪声残余下双孔径持续过估计 (0.0% / 0.4%)。

    exp_dir  = fileparts(mfilename('fullpath'));
    pkg_root = fileparts(exp_dir);
    if nargin < 1 || isempty(in_data_dir)
        in_data_dir = fullfile(pkg_root, 'input_data');
    end
    if nargin < 2 || isempty(res_dir)
        res_dir = fullfile(pkg_root, 'results');
    end
    if nargin < 3 || isempty(out_fig_dir)
        out_fig_dir = fullfile(pkg_root, 'figures');
    end
    if ~exist(out_fig_dir, 'dir'), mkdir(out_fig_dir); end

    % 统一载入输入基准包与 v3 实验输出
    B    = load(fullfile(in_data_dir, 'plot_data_bundle.mat'));
    d4   = load(fullfile(res_dir, 'ch4_course_compare_v3.mat'));
    d3   = load(fullfile(res_dir, 'ch3_course_compare_v3.mat'));
    dord = load(fullfile(res_dir, 'ch3_aic_mdl_order_v3.mat'));

    % 统一低饱和现代顶刊色系
    C.blue    = [0.12, 0.35, 0.57]; % 深海蓝 #1F5A92 (主色)
    C.red     = [0.77, 0.31, 0.32]; % 典雅砖红 #C44E52 (强调对比色)
    C.teal    = [0.16, 0.55, 0.51]; % 青松绿 #2A8C82 (辅助色1)
    C.slate   = [0.32, 0.36, 0.42]; % 柔和石板灰 #525C6B (辅助色2)
    C.lblue   = [0.56, 0.72, 0.85]; % 浅海蓝 #8FB8D9 (次要柱/对照组)
    C.silver  = [0.76, 0.80, 0.84]; % 浅银灰 #C2CCD6 (未对消对照柱)
    C.amber   = [0.82, 0.55, 0.24]; % 柔和琥珀 #D18C3D (单通道对照)
    C.axis    = [0.18, 0.18, 0.18]; % 深炭灰轻盈边框
    C.grid    = [0.86, 0.86, 0.86]; % 超淡发丝网格

    fs   = 1000;
    nfft = 4096;
    f_ax = (-nfft/2 : nfft/2 - 1) * (fs / nfft);

    fprintf('开始以极简顶刊原生 MATLAB 规范绘制 v3 版 Fig1 ~ Fig8 ...\n');
    fprintf('  输入数据: %s\n  仿真结果: %s\n  成图输出: %s\n', in_data_dir, res_dir, out_fig_dir);

    % =========================================================================
    % Fig1: 强杂波下的频谱与时域波形 (4.1 节)
    % =========================================================================
    f1  = new_fig(15.5, 9.8);
    tl1 = tiledlayout(f1, 2, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    sig15 = B.res_signals_15dB; % 500 x 3 x 128
    N128  = size(sig15, 3);
    w_ham = hamming_manual(N128);
    X_bef = squeeze(sig15(:, 1, :));
    X_aft = squeeze(sig15(:, 2, :));
    P_bef = mean(abs(fftshift(fft(X_bef .* w_ham, nfft, 2), 2)).^2, 1) / (fs * sum(w_ham.^2));
    P_aft = mean(abs(fftshift(fft(X_aft .* w_ham, nfft, 2), 2)).^2, 1) / (fs * sum(w_ham.^2));

    ax1a = nexttile(tl1, [1, 2]);
    hold(ax1a, 'on');
    plot(ax1a, f_ax, 10*log10(P_bef), '--', 'Color', C.slate, 'LineWidth', 1.20, ...
        'DisplayName', cn_en('对消前'));
    plot(ax1a, f_ax, 10*log10(P_aft), '-',  'Color', C.blue,  'LineWidth', 1.45, ...
        'DisplayName', cn_en('四级 MWF 输出'));
    xlim(ax1a, [-145, 240]); ylim(ax1a, [-50, 24]);
    xticks(ax1a, [-100, -50, 0, 40, 100, 150, 200]);
    yticks(ax1a, [-40, -20, 0, 20]);
    xlabel(ax1a, cn_en('基带频率 (Hz)'), 'Interpreter', 'tex');
    ylabel(ax1a, cn_en('功率谱密度 (dB/Hz)'), 'Interpreter', 'tex');
    title(ax1a, cn_en('(a) 500 帧平均功率谱密度'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax1a, C, 'both');
    style_clean_legend(ax1a, 'northwest', 1);

    t64   = 0:63;
    s_bef = real(squeeze(sig15(1, 1, 1:64)));
    s_aft = real(squeeze(sig15(1, 2, 1:64)));
    s_cln = real(squeeze(sig15(1, 3, 1:64)));

    ax1b = nexttile(tl1);
    hold(ax1b, 'on');
    plot(ax1b, t64, s_bef, '-',  'Color', C.slate, 'LineWidth', 1.25, 'DisplayName', cn_en('对消前'));
    plot(ax1b, t64, s_cln, '--', 'Color', C.red,   'LineWidth', 1.15, 'DisplayName', cn_en('无噪目标'));
    xlim(ax1b, [0, 64]); ylim(ax1b, [-16, 26]);
    xticks(ax1b, [0, 16, 32, 48, 64]); yticks(ax1b, [-10, 0, 10, 20]);
    xlabel(ax1b, cn_en('时间 (ms)'), 'Interpreter', 'tex');
    ylabel(ax1b, cn_en('同相分量 (a.u.)'), 'Interpreter', 'tex');
    title(ax1b, cn_en('(b) 对消前时域波形'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax1b, C, 'both');
    style_clean_legend(ax1b, 'northeast', 2);

    ax1c = nexttile(tl1);
    hold(ax1c, 'on');
    plot(ax1c, t64, s_aft, '-',  'Color', C.blue, 'LineWidth', 1.30, 'DisplayName', cn_en('四级 MWF'));
    plot(ax1c, t64, s_cln, '--', 'Color', C.red,  'LineWidth', 1.15, 'DisplayName', cn_en('无噪目标'));
    xlim(ax1c, [0, 64]); ylim(ax1c, [-3.1, 4.1]);
    xticks(ax1c, [0, 16, 32, 48, 64]); yticks(ax1c, [-3, -1.5, 0, 1.5, 3]);
    xlabel(ax1c, cn_en('时间 (ms)'), 'Interpreter', 'tex');
    ylabel(ax1c, cn_en('同相分量 (a.u.)'), 'Interpreter', 'tex');
    title(ax1c, cn_en('(c) 对消后时域波形'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax1c, C, 'both');
    style_clean_legend(ax1c, 'northeast', 2);

    export_pair(f1, out_fig_dir, 'Fig1');

    % =========================================================================
    % Fig2: MWF 分解级数、训练长度与目标保幅特性 (4.2 节)
    % =========================================================================
    f2  = new_fig(15.5, 6.4);
    tl2 = tiledlayout(f2, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    ax2a = nexttile(tl2);
    hold(ax2a, 'on');
    tr_sinr = B.train_sinr; % 500 x 6 x 6
    x_stg   = 1:5;
    cfg2 = { ...
        1, '32 点',   C.slate, ':',  's', 1.20; ...
        2, '64 点',   C.red,   '--', '^', 1.25; ...
        3, '128 点',  C.teal,  '-.', 'd', 1.30; ...
        6, '1024 点', C.blue,  '-',  'o', 1.45};
    for k = 1:size(cfg2, 1)
        idx_len = cfg2{k, 1};
        m_sinr  = squeeze(mean(tr_sinr(:, idx_len, 1:5), 1));
        plot(ax2a, x_stg, m_sinr, 'LineStyle', cfg2{k, 4}, 'Color', cfg2{k, 3}, ...
            'Marker', cfg2{k, 5}, 'MarkerSize', 4.5, 'MarkerFaceColor', 'w', ...
            'LineWidth', cfg2{k, 6}, 'DisplayName', cn_en(cfg2{k, 2}));
    end
    xlim(ax2a, [0.65, 5.35]); ylim(ax2a, [-13.5, 13.5]);
    xticks(ax2a, 1:5);
    xticklabels(ax2a, {cn_en('1 级'), cn_en('2 级'), cn_en('3 级'), cn_en('4 级'), cn_en('全秩')});
    yticks(ax2a, [-12, -6, 0, 6, 12]);
    xlabel(ax2a, cn_en('MWF 分解级数与全秩对照'), 'Interpreter', 'tex');
    ylabel(ax2a, cn_en('平均输出 SINR (dB)'), 'Interpreter', 'tex');
    title(ax2a, cn_en('(a) 训练长度与分解级数影响'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax2a, C, 'both');
    style_clean_legend(ax2a, 'southeast', 2);

    ax2b = nexttile(tl2);
    hold(ax2b, 'on');
    f_uav = [40, 180, 191, -100];
    t128  = (0:N128-1).' / fs;
    E128  = exp(1j * 2 * pi * t128 * f_uav);
    C_aft = (E128 \ squeeze(sig15(:, 2, :)).').';
    C_cln = (E128 \ squeeze(sig15(:, 3, :)).').';
    G_all = C_aft ./ C_cln;
    ord_f = [4, 1, 2, 3]; % -100, 40, 180, 191 Hz
    coh_m = abs(mean(G_all(:, ord_f), 1));

    yline(ax2b, 1.0, '--', 'Color', C.slate, 'Alpha', 0.85, 'LineWidth', 1.0, ...
        'DisplayName', cn_en('理想单位增益'));
    st2 = stem(ax2b, 1:4, coh_m, 'LineStyle', '-', 'Color', C.blue, 'LineWidth', 1.35, ...
        'Marker', 'o', 'MarkerSize', 5.2, 'MarkerFaceColor', C.blue, ...
        'DisplayName', cn_en('相干幅度增益'));
    st2.BaseLine.Visible = 'off';
    xlim(ax2b, [0.4, 4.6]); ylim(ax2b, [0.985, 1.008]);
    xticks(ax2b, 1:4); xticklabels(ax2b, {'-100', '40', '180', '191'});
    yticks(ax2b, [0.985, 0.990, 0.995, 1.000, 1.005]);
    ytickformat(ax2b, '%.3f');
    xlabel(ax2b, cn_en('目标谱线频率 (Hz)'), 'Interpreter', 'tex');
    ylabel(ax2b, cn_en('相干幅度增益'), 'Interpreter', 'tex');
    title(ax2b, cn_en('(b) 四条目标谱线保幅特性'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax2b, C, 'both');
    style_clean_legend(ax2b, 'north', 2);

    export_pair(f2, out_fig_dir, 'Fig2');

    % =========================================================================
    % Fig3: 第 4 章课程滤波方法学习曲线与 500 帧独立测试对比 (4.2 节)
    % =========================================================================
    f3  = new_fig(15.5, 6.4);
    tl3 = tiledlayout(f3, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    ax3a = nexttile(tl3);
    hold(ax3a, 'on');
    n_it   = 1:numel(d4.mse_lms);
    sm_db  = @(v) 10*log10(max(smooth_curve(v(:).', 11) / d4.P_s_theory, 1e-12));
    mk_idx = 160:240:960;
    plot(ax3a, n_it, sm_db(d4.mse_lms),  ':',  'Color', C.slate, 'LineWidth', 1.25, ...
        'Marker', 's', 'MarkerIndices', mk_idx, 'MarkerSize', 4.2, 'MarkerFaceColor', 'w', ...
        'DisplayName', cn_en('定步长 LMS'));
    plot(ax3a, n_it, sm_db(d4.mse_vss),  '--', 'Color', C.red,   'LineWidth', 1.25, ...
        'Marker', '^', 'MarkerIndices', mk_idx, 'MarkerSize', 4.2, 'MarkerFaceColor', 'w', ...
        'DisplayName', cn_en('变步长 VSS-LMS'));
    plot(ax3a, n_it, sm_db(d4.mse_nlms), '-.', 'Color', C.teal,  'LineWidth', 1.30, ...
        'Marker', 'd', 'MarkerIndices', mk_idx, 'MarkerSize', 4.2, 'MarkerFaceColor', 'w', ...
        'DisplayName', cn_en('归一化 NLMS'));
    yline(ax3a, 10*log10(d4.jmin_ref / d4.P_s_theory), '-', 'Color', C.blue, ...
        'Alpha', 1.0, 'LineWidth', 1.45, 'DisplayName', cn_en('四级 MWF 稳态'));
    xlim(ax3a, [1, 1024]); ylim(ax3a, [-2, 27]);
    xticks(ax3a, [1, 256, 512, 768, 1024]); yticks(ax3a, [0, 6, 12, 18, 24]);
    xlabel(ax3a, cn_en('训练迭代步数 (点)'), 'Interpreter', 'tex');
    ylabel(ax3a, cn_en('归一化残差功率 (dB)'), 'Interpreter', 'tex');
    title(ax3a, cn_en('(a) 自适应滤波学习曲线'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax3a, C, 'both');
    style_clean_legend(ax3a, 'northeast', 1);

    ax3b = nexttile(tl3);
    hold(ax3b, 'on');
    sel4  = [5, 1, 3, 2, 7, 8];
    lbl4  = {cn_en('单通道 LP 白化'), cn_en('定步长 LMS'), cn_en('变步长 VSS-LMS'), ...
             cn_en('归一化 NLMS'), cn_en('对角加载维纳'), cn_en('四级 MWF')};
    vals4 = d4.sinr_mean(sel4);
    cols4 = [C.amber; C.silver; C.silver; C.lblue; C.lblue; C.blue];

    b3 = barh(ax3b, 1:numel(sel4), vals4, 0.56, 'FaceColor', 'flat', 'EdgeColor', 'none');
    b3.CData = cols4;
    xline(ax3b, 0, '-', 'Color', C.axis, 'Alpha', 0.65, 'LineWidth', 0.7, 'HandleVisibility', 'off');
    yticks(ax3b, 1:numel(sel4)); yticklabels(ax3b, lbl4);
    xlim(ax3b, [-4.5, 13.0]); ylim(ax3b, [0.35, 6.65]);
    xticks(ax3b, [-4, 0, 4, 8, 12]);
    xlabel(ax3b, cn_en('平均输出 SINR (dB)'), 'Interpreter', 'tex');
    title(ax3b, cn_en('(b) 500 帧独立测试输出 SINR'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax3b, C, 'x');

    export_pair(f3, out_fig_dir, 'Fig3');

    % =========================================================================
    % Fig4: 同一 64 点短窗内的谱峰混叠与超分辨恢复对比 (4.3 节)
    % =========================================================================
    f4  = new_fig(15.5, 6.4);
    tl4 = tiledlayout(f4, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    x64      = reshape(sig15(1, 2, 1:64), 1, 64);
    P64_rect = abs(fftshift(fft(x64, nfft))).^2;
    w64_hamm = hamming_manual(64);
    P64_hamm = abs(fftshift(fft(x64 .* w64_hamm, nfft))).^2;

    ax4a = nexttile(tl4);
    hold(ax4a, 'on');
    plot(ax4a, f_ax, 10*log10(P64_rect / max(P64_rect)), '--', 'Color', C.slate, 'LineWidth', 1.20, ...
        'DisplayName', cn_en('矩形窗'));
    plot(ax4a, f_ax, 10*log10(P64_hamm / max(P64_hamm)), '-',  'Color', C.blue,  'LineWidth', 1.45, ...
        'DisplayName', cn_en('海明窗'));
    plot(ax4a, [180, 180], [-32, 1.0], ':', 'Color', C.red, 'LineWidth', 1.05, ...
        'DisplayName', cn_en('真值频率'));
    plot(ax4a, [191, 191], [-32, 1.0], ':', 'Color', C.red, 'LineWidth', 1.05, ...
        'HandleVisibility', 'off');
    xlim(ax4a, [158, 212]); ylim(ax4a, [-32, 9.5]);
    xticks(ax4a, [160, 170, 180, 191, 200, 210]); yticks(ax4a, [-30, -20, -10, 0]);
    xlabel(ax4a, cn_en('频率 (Hz)'), 'Interpreter', 'tex');
    ylabel(ax4a, cn_en('归一化功率谱 (dB)'), 'Interpreter', 'tex');
    title(ax4a, cn_en('(a) 64 点短窗周期图'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax4a, C, 'both');
    lg4a = style_clean_legend(ax4a, 'north', 3);
    lg4a.FontSize = 8.0;
    lg4a.ItemTokenSize = [12, 7];

    ax4b = nexttile(tl4);
    hold(ax4b, 'on');
    f_true_2   = [180, 191];
    f_init_all = omp_initial_4(x64, 4, fs);
    f_init_2   = match_two_freqs(f_init_all, f_true_2);
    f_fit_2    = match_two_freqs(double(B.res_freq_15dB_frame1), f_true_2);

    xline(ax4b, 180, ':', 'Color', C.red, 'Alpha', 0.70, 'LineWidth', 0.95, 'HandleVisibility', 'off');
    xline(ax4b, 191, ':', 'Color', C.red, 'Alpha', 0.70, 'LineWidth', 0.95, 'HandleVisibility', 'off');
    plot(ax4b, f_true_2, [1, 1], 'd', 'MarkerSize', 5.5, 'MarkerFaceColor', C.slate, 'MarkerEdgeColor', C.slate);
    plot(ax4b, f_fit_2,  [2, 2], 'o', 'MarkerSize', 5.5, 'MarkerFaceColor', C.blue,  'MarkerEdgeColor', C.blue);
    plot(ax4b, f_init_2, [3, 3], 's', 'MarkerSize', 5.5, 'MarkerFaceColor', C.red,   'MarkerEdgeColor', C.red);
    xlim(ax4b, [174, 202]); ylim(ax4b, [0.4, 3.6]);
    xticks(ax4b, [175, 180, 185, 191, 195, 200]);
    yticks(ax4b, [1, 2, 3]);
    yticklabels(ax4b, {cn_en('真值'), cn_en('联合拟合'), cn_en('OMP 初值')});
    xlabel(ax4b, cn_en('频率 (Hz)'), 'Interpreter', 'tex');
    title(ax4b, cn_en('(b) 单帧双频估计收敛对比'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax4b, C, 'both');

    export_pair(f4, out_fig_dir, 'Fig4');

    % =========================================================================
    % Fig5: 短窗 64 点双频估计统计性能对比 (4.4 节)
    % =========================================================================
    f5  = new_fig(15.5, 6.4);
    tl5 = tiledlayout(f5, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    snr_vec = double(B.res_snr(:));
    e_rect  = squeeze(max(B.ctrl_errors(:, :, 1, 1, 2:3), [], 5));
    e_tls   = squeeze(max(B.res_errors(:, :, 1, 3, 2:3),  [], 5));
    e_omp   = squeeze(max(B.res_errors(:, :, 1, 6, 2:3),  [], 5));

    ax5a = nexttile(tl5);
    hold(ax5a, 'on');
    plot(ax5a, snr_vec, 100 * mean(e_rect < 5.5, 2), ':',  'Color', C.slate, 'Marker', 's', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.20, 'DisplayName', cn_en('矩形窗周期图'));
    plot(ax5a, snr_vec, 100 * mean(e_tls  < 5.5, 2), '--', 'Color', C.red,   'Marker', '^', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.30, 'DisplayName', cn_en('TLS-ESPRIT'));
    plot(ax5a, snr_vec, 100 * mean(e_omp  < 5.5, 2), '-',  'Color', C.blue,  'Marker', 'o', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.45, 'DisplayName', cn_en('OMP + 联合拟合'));
    xlim(ax5a, [-0.8, 18.8]); ylim(ax5a, [0, 128]);
    xticks(ax5a, 0:3:18); yticks(ax5a, 0:25:100);
    xlabel(ax5a, cn_en('输入信噪比 (dB)'), 'Interpreter', 'tex');
    ylabel(ax5a, cn_en('双频分辨成功率 (%)'), 'Interpreter', 'tex');
    title(ax5a, cn_en('(a) 64 点双频分辨成功率'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax5a, C, 'both');
    lg5a = style_clean_legend(ax5a, 'north', 2);
    lg5a.FontSize = 8.0;

    ax5b = nexttile(tl5);
    hold(ax5b, 'on');
    plot_ecdf_log(ax5b, e_rect(6, :), C.slate, ':',  1.25, cn_en('矩形窗周期图'));
    plot_ecdf_log(ax5b, e_tls(6, :),  C.red,   '--', 1.30, cn_en('TLS-ESPRIT'));
    plot_ecdf_log(ax5b, e_omp(6, :),  C.blue,  '-',  1.45, cn_en('OMP + 联合拟合'));
    plot(ax5b, [5.5, 5.5], [0, 100], '-.', 'Color', C.slate, 'LineWidth', 0.95, ...
        'DisplayName', cn_en('5.5 Hz 门限'));
    set(ax5b, 'XScale', 'log');
    xlim(ax5b, [0.06, 400]); ylim(ax5b, [0, 128]);
    xticks(ax5b, [0.1, 1, 5.5, 30, 200]); xticklabels(ax5b, {'0.1', '1', '5.5', '30', '200'});
    yticks(ax5b, 0:25:100);
    xlabel(ax5b, cn_en('双频最大绝对误差 (Hz)'), 'Interpreter', 'tex');
    ylabel(ax5b, cn_en('累积比例 (%)'), 'Interpreter', 'tex');
    title(ax5b, cn_en('(b) 15 dB 误差累积分布'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax5b, C, 'both');
    ax5b.XMinorTick = 'off';
    ax5b.XMinorGrid = 'off';
    lg5b = style_clean_legend(ax5b, 'north', 2);
    lg5b.FontSize = 8.0;

    export_pair(f5, out_fig_dir, 'Fig5');

    % =========================================================================
    % Fig6: 第 3 章全谱系方法对比 (a) 与 128 点下 MDL 双孔径对比 M=16 vs M=32 (b)
    % =========================================================================
    f6  = new_fig(15.5, 7.4);
    tl6 = tiledlayout(f6, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    % (a) 扁平无框分组水平柱状图 (按 15 dB 升序，仅 XGrid，零百分比数字)
    ax6a = nexttile(tl6);
    hold(ax6a, 'on');
    sel3 = [10, 4, 5, 7, 1, 6, 8, 12, 9, 13];
    lbl3 = { ...
        cn_en('ESPRIT (算法3.11)'), ...
        cn_en('AR(16)'), ...
        cn_en('MVDR (功率谱)'), ...
        cn_en('APES (前向)'), ...
        cn_en('矩形窗周期图'), ...
        cn_en('MVDR (幅度谱)'), ...
        cn_en('APES (秩-2 FB)'), ...
        cn_en('TLS-ESPRIT'), ...
        cn_en('Root-MUSIC'), ...
        cn_en('OMP + 联合拟合')};
    r15  = d3.ok_rate_pct(2, sel3);
    r6   = d3.ok_rate_pct(1, sel3);
    y3   = 1:numel(sel3);

    h15 = barh(ax6a, y3 + 0.18, r15, 0.34, 'FaceColor', C.blue,  'EdgeColor', 'none');
    h6  = barh(ax6a, y3 - 0.18, r6,  0.34, 'FaceColor', C.lblue, 'EdgeColor', 'none');
    yticks(ax6a, y3); yticklabels(ax6a, lbl3);
    xlim(ax6a, [0, 108]); ylim(ax6a, [0.35, 10.65]); xticks(ax6a, 0:25:100);
    xlabel(ax6a, cn_en('64 点双频分辨成功率 (%)'), 'Interpreter', 'tex');
    title(ax6a, cn_en('(a) 第 3 章不同测频方法 500 帧对比'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax6a, C, 'x');
    ax6a.YAxis.FontSize = 8.0;
    lg6a = legend(ax6a, [h15, h6], {cn_en('SNR = 15 dB'), cn_en('SNR = 6 dB')}, ...
        'Location', 'southeast', 'Box', 'off', 'FontSize', 8.2, 'Interpreter', 'tex');
    lg6a.ItemTokenSize = [14, 8];

    % (b) v3 升级：128 点下 MDL 双孔径对比 (M = 16 砖红 vs M = 32 深海蓝)
    ax6b = nexttile(tl6);
    hold(ax6b, 'on');
    st = dord.stats_all;
    mdl_m16 = [st.M16_snr6_N128_k2.mdl_exact, st.M16_snr15_N128_k2.mdl_exact, ...
               st.M16_snr6_N128_k1.mdl_exact, st.M16_snr15_N128_k1.mdl_exact];
    mdl_m32 = [st.M32_snr6_N128_k2.mdl_exact, st.M32_snr15_N128_k2.mdl_exact, ...
               st.M32_snr6_N128_k1.mdl_exact, st.M32_snr15_N128_k1.mdl_exact];

    b6 = bar(ax6b, 1:4, [mdl_m16(:), mdl_m32(:)], 'grouped', 'BarWidth', 0.62);
    b6(1).FaceColor = C.red;  b6(1).EdgeColor = 'none'; b6(1).DisplayName = cn_en('M = 16');
    b6(2).FaceColor = C.blue; b6(2).EdgeColor = 'none'; b6(2).DisplayName = cn_en('M = 32');
    xline(ax6b, 2.5, '--', 'Color', [0.70, 0.70, 0.70], 'Alpha', 0.85, 'LineWidth', 0.75, ...
        'HandleVisibility', 'off');
    xticks(ax6b, 1:4);
    xticklabels(ax6b, {cn_en('白噪声\newline 6 dB'), cn_en('白噪声\newline 15 dB'), ...
                       cn_en('MWF\newline 6 dB'),    cn_en('MWF\newline 15 dB')});
    xtickangle(ax6b, 0);
    xlim(ax6b, [0.45, 4.55]); ylim(ax6b, [0, 114]); yticks(ax6b, 0:25:100);
    ylabel(ax6b, cn_en('MDL 正确定阶 K = 4 比例 (%)'), 'Interpreter', 'tex');
    title(ax6b, cn_en('(b) 128 点下 MDL 孔径对比'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax6b, C, 'y');
    style_clean_legend(ax6b, 'northeast', 1);

    export_pair(f6, out_fig_dir, 'Fig6');

    % =========================================================================
    % Fig7: 观测窗长与随机边带间隔对短窗测频的影响 (4.5 节)
    % =========================================================================
    f7  = new_fig(15.5, 6.4);
    tl7 = tiledlayout(f7, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    ax7a = nexttile(tl7);
    hold(ax7a, 'on');
    e_all_omp = squeeze(max(B.res_errors(:, :, :, 6, 2:3), [], 5)); % 7 x 500 x 3
    pct_mat   = squeeze(100 * mean(e_all_omp < 2.0, 2)).';          % 3 x 7 (64, 96, 128)
    plot(ax7a, snr_vec, pct_mat(1, :), '--', 'Color', C.red,  'Marker', '^', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.25, 'DisplayName', cn_en('64 点'));
    plot(ax7a, snr_vec, pct_mat(2, :), '-.', 'Color', C.teal, 'Marker', 'd', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.30, 'DisplayName', cn_en('96 点'));
    plot(ax7a, snr_vec, pct_mat(3, :), '-',  'Color', C.blue, 'Marker', 'o', ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'LineWidth', 1.45, 'DisplayName', cn_en('128 点'));
    xlim(ax7a, [-0.8, 18.8]); ylim(ax7a, [0, 108]);
    xticks(ax7a, 0:3:18); yticks(ax7a, 0:25:100);
    xlabel(ax7a, cn_en('输入信噪比 (dB)'), 'Interpreter', 'tex');
    ylabel(ax7a, cn_en('误差 < 2 Hz 达标率 (%)'), 'Interpreter', 'tex');
    title(ax7a, cn_en('(a) 不同观测长度达标率'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax7a, C, 'both');
    style_clean_legend(ax7a, 'southeast', 1);

    ax7b = nexttile(tl7);
    hold(ax7b, 'on');
    gap  = double(B.varied_params(:, 3));
    bins = 8:2:16;
    n_b  = numel(bins);
    rate_tls_g = zeros(1, n_b);
    rate_omp_g = zeros(1, n_b);
    e_var_tls  = max(B.varied_errors(:, 2, 2:3), [], 3);
    e_var_omp  = max(B.varied_errors(:, 5, 2:3), [], 3);
    for bi = 1:n_b
        mask = (gap >= bins(bi)) & (gap < bins(bi) + 2);
        rate_tls_g(bi) = 100 * mean(e_var_tls(mask) < gap(mask) / 2);
        rate_omp_g(bi) = 100 * mean(e_var_omp(mask) < gap(mask) / 2);
    end
    xb = 1:n_b;
    plot(ax7b, xb, rate_tls_g, '--', 'Color', C.red,  'Marker', '^', ...
        'MarkerSize', 4.8, 'MarkerFaceColor', 'w', 'LineWidth', 1.30, 'DisplayName', cn_en('TLS-ESPRIT'));
    plot(ax7b, xb, rate_omp_g, '-',  'Color', C.blue, 'Marker', 'o', ...
        'MarkerSize', 4.8, 'MarkerFaceColor', 'w', 'LineWidth', 1.45, 'DisplayName', cn_en('OMP + 联合拟合'));
    xlim(ax7b, [0.65, 5.35]); ylim(ax7b, [35, 108]);
    xticks(ax7b, xb); xticklabels(ax7b, {'8-10', '10-12', '12-14', '14-16', '16-18'});
    yticks(ax7b, [40, 60, 80, 100]);
    xlabel(ax7b, cn_en('真实边带间隔 (Hz)'), 'Interpreter', 'tex');
    ylabel(ax7b, cn_en('双频分辨成功率 (%)'), 'Interpreter', 'tex');
    title(ax7b, cn_en('(b) 随机参数下分辨成功率'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax7b, C, 'both');
    style_clean_legend(ax7b, 'southeast', 1);

    export_pair(f7, out_fig_dir, 'Fig7');

    % =========================================================================
    % Fig8: 远端频带能量比分布与无人机/飞鸟分类性能 (4.6 节)
    % =========================================================================
    f8  = new_fig(15.5, 6.4);
    tl8 = tiledlayout(f8, 1, 2, 'Padding', 'compact', 'TileSpacing', 'loose');

    z_cls = B.cls_scores; % 3 x 2 x 500 x 2 x 4
    cut   = B.cls_cut;    % 2 x 4

    ax8a = nexttile(tl8);
    hold(ax8a, 'on');
    bird15 = sort(squeeze(z_cls(3, 1, :, 2, 4)));
    uav15  = sort(squeeze(z_cls(3, 2, :, 2, 4)));
    y_cdf  = (1:numel(bird15)).' / numel(bird15) * 100;
    th     = cut(2, 4);

    stairs(ax8a, [-0.04; bird15; 1.72], [0; y_cdf; 100], '--', 'Color', C.teal, ...
        'LineWidth', 1.35, 'DisplayName', cn_en('飞鸟'));
    stairs(ax8a, [-0.04; uav15;  1.72], [0; y_cdf; 100], '-',  'Color', C.blue, ...
        'LineWidth', 1.45, 'DisplayName', cn_en('无人机'));
    plot(ax8a, [th, th], [0, 100], ':', 'Color', C.red, 'LineWidth', 1.10, ...
        'DisplayName', cn_en(sprintf('判决阈值 (%.4f)', th)));
    xlim(ax8a, [-0.04, 1.72]); ylim(ax8a, [0, 108]);
    xticks(ax8a, [0, 0.4, 0.8, 1.2, 1.6]); yticks(ax8a, 0:25:100);
    xlabel(ax8a, cn_en('远端频带能量比 R_e'), 'Interpreter', 'tex');
    ylabel(ax8a, cn_en('累积比例 (%)'), 'Interpreter', 'tex');
    title(ax8a, cn_en('(a) 15 dB 能量比累积分布'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax8a, C, 'both');
    style_clean_legend(ax8a, 'southeast', 1);

    ax8b = nexttile(tl8);
    hold(ax8b, 'on');
    acc_mat  = zeros(3, 3);
    idx_feat = [2, 3, 4];
    for si = 1:3
        for ci = 1:3
            kf = idx_feat(ci);
            pred0 = squeeze(z_cls(si, 1, :, 2, kf)) > cut(2, kf);
            pred1 = squeeze(z_cls(si, 2, :, 2, kf)) > cut(2, kf);
            acc_mat(si, ci) = 100 * (mean(~pred0) + mean(pred1)) / 2;
        end
    end
    b8 = bar(ax8b, 1:3, acc_mat, 'grouped', 'BarWidth', 0.68);
    b8(1).FaceColor = C.silver; b8(1).EdgeColor = 'none'; b8(1).DisplayName = cn_en('对消前');
    b8(2).FaceColor = C.red;    b8(2).EdgeColor = 'none'; b8(2).DisplayName = cn_en('对消后-单峰');
    b8(3).FaceColor = C.blue;   b8(3).EdgeColor = 'none'; b8(3).DisplayName = cn_en('对消后-频带');
    xticks(ax8b, 1:3); xticklabels(ax8b, {'0', '6', '15'});
    xlim(ax8b, [0.45, 3.55]); ylim(ax8b, [0, 122]); yticks(ax8b, 0:25:100);
    xlabel(ax8b, cn_en('输入信噪比 (dB)'), 'Interpreter', 'tex');
    ylabel(ax8b, cn_en('分类正确率 (%)'), 'Interpreter', 'tex');
    title(ax8b, cn_en('(b) 128 点分类正确率对比'), 'Interpreter', 'tex', 'FontWeight', 'normal');
    style_clean_axes(ax8b, C, 'y');
    lg8b = style_clean_legend(ax8b, 'north', 3);
    lg8b.FontSize = 7.6;
    lg8b.ItemTokenSize = [10, 6];

    export_pair(f8, out_fig_dir, 'Fig8');

    fprintf('全部 8 幅极简顶刊原生 MATLAB 仿真图 (v3) 已导出至:\n  %s\n', out_fig_dir);
end

% =============================================================================
% 极简顶刊样式与双语字体辅助函数
% =============================================================================
function fig = new_fig(w_cm, h_cm)
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'centimeters', ...
        'Position', [2, 2, w_cm, h_cm]);
end

function style_clean_axes(ax, C, grid_mode)
    set(ax, ...
        'Color', 'w', ...
        'Box', 'on', ...
        'TickDir', 'in', ...
        'TickLength', [0.011, 0.011], ...
        'LineWidth', 0.65, ...
        'FontName', 'Times New Roman', ...
        'FontSize', 8.5, ...
        'TickLabelInterpreter', 'tex', ...
        'XColor', C.axis, ...
        'YColor', C.axis, ...
        'XMinorTick', 'off', ...
        'YMinorTick', 'off', ...
        'GridLineStyle', '-', ...
        'GridColor', C.grid, ...
        'GridAlpha', 0.60, ...
        'Layer', 'bottom');
    ax.XLabel.FontSize = 9.5; ax.XLabel.Color = C.axis; ax.XLabel.FontWeight = 'normal';
    ax.YLabel.FontSize = 9.5; ax.YLabel.Color = C.axis; ax.YLabel.FontWeight = 'normal';
    ax.Title.FontSize  = 9.5; ax.Title.Color  = C.axis; ax.Title.FontWeight = 'normal';
    if strcmp(grid_mode, 'both')
        ax.XGrid = 'on';  ax.YGrid = 'on';
    elseif strcmp(grid_mode, 'x')
        ax.XGrid = 'on';  ax.YGrid = 'off';
    elseif strcmp(grid_mode, 'y')
        ax.XGrid = 'off'; ax.YGrid = 'on';
    else
        ax.XGrid = 'off'; ax.YGrid = 'off';
    end
end

function lg = style_clean_legend(ax, loc, ncols)
    lg = legend(ax, 'Location', loc, 'NumColumns', ncols, ...
        'Box', 'off', 'Color', 'none', 'FontSize', 8.3, ...
        'TextColor', [0.18, 0.18, 0.18], 'Interpreter', 'tex');
    lg.ItemTokenSize = [15, 8];
end

function out = cn_en(str)
% CN_EN  将字符串中的中文切为宋体 SimSun，英文/数字/符号切为 Times New Roman
    s = char(str);
    n = length(s);
    out = '';
    cur_mode = '';
    i = 1;
    while i <= n
        if s(i) == '\'
            j = i + 1;
            while j <= n && isletter(s(j)) && double(s(j)) < 128
                j = j + 1;
            end
            out = [out, s(i:j-1)]; %#ok<AGROW>
            i = j;
            continue;
        end
        code = double(s(i));
        is_cjk = (code >= 11904);
        if is_cjk
            if ~strcmp(cur_mode, 'cn')
                out = [out, '\fontname{SimSun}']; %#ok<AGROW>
                cur_mode = 'cn';
            end
        else
            if ~strcmp(cur_mode, 'en')
                out = [out, '\fontname{Times New Roman}']; %#ok<AGROW>
                cur_mode = 'en';
            end
        end
        out = [out, s(i)]; %#ok<AGROW>
        i = i + 1;
    end
end

function y = smooth_curve(v, win)
    y = movmean(v, win);
    k = min(12, numel(v));
    y(1:k) = movmean(v(1:k), 3);
    y(1)   = v(1);
end

function export_pair(fig, out_dir, stem)
    png_path = fullfile(out_dir, [stem, '.png']);
    pdf_path = fullfile(out_dir, [stem, '.pdf']);
    exportgraphics(fig, png_path, 'Resolution', 600, 'BackgroundColor', 'white');
    exportgraphics(fig, pdf_path, 'ContentType', 'vector', 'BackgroundColor', 'white');
    close(fig);
    fprintf('  [OK] 导出极简顶刊 %s.png (600 DPI RGB) & %s.pdf\n', stem, stem);
end

function w = hamming_manual(N)
    n = 0:(N - 1);
    w = 0.54 - 0.46 * cos(2 * pi * n / (N - 1));
end

function f = omp_initial_4(z, K, fs)
    z = z(:);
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
end

function f_pair = match_two_freqs(f_cand, f_target)
    f_cand = double(f_cand(:).');
    n = numel(f_cand);
    best_cost = inf;
    best_pair = [NaN, NaN];
    for i = 1:n
        for j = 1:n
            if i == j, continue; end
            cost = abs(f_cand(i) - f_target(1)) + abs(f_cand(j) - f_target(2));
            if cost < best_cost
                best_cost = cost;
                best_pair = [f_cand(i), f_cand(j)];
            end
        end
    end
    f_pair = sort(best_pair);
end

function plot_ecdf_log(ax, v, col, ls, lw, name)
    v = sort(double(v(:)));
    y = (1:numel(v)).' / numel(v) * 100;
    x_s = [min(0.05, v(1)); v; 500];
    y_s = [0; y; 100];
    stairs(ax, x_s, y_s, 'LineStyle', ls, 'Color', col, 'LineWidth', lw, 'DisplayName', name);
end
