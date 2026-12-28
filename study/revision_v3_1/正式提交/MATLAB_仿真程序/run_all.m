function results = run_all(out_results_dir, out_figures_dir)
% RUN_ALL 《现代信号处理》课程设计 — 独立可移植一键复现主入口 (MATLAB R2024b)
%
% 用法:
%   results = run_all()
%       默认自动创建独立运行目录 rerun/<时间戳编号>/{results, figures}，
%       绝不覆盖正式参考存档目录 results/、figures/ 与 input_data/，也不覆盖历史复验记录。
%
%   results = run_all(out_results_dir, out_figures_dir)
%       将本次仿真结果与成图输出至用户指定的自定义独立目录（支持含中文与空格的相对/绝对路径）。
%       为保护正式存档基线，若指定路径与 input_data/、results/ 或 figures/ 冲突，函数将明确报错退出。
%
% 说明:
%   - 全部路径均由 mfilename('fullpath') 相对当前程序包目录动态推导，零本机绝对路径依赖；
%   - 自动将当前包的根目录、src/、experiments/、verify/ 置于搜索路径最前端 ('-begin')，
%     防止被外部工作空间同名函数遮蔽；
%   - 全部核心手写算法与实验脚本零外部工具箱依赖；单元测试中 levinson() 互验在未安装
%     Signal Processing Toolbox 时自动保留独立 Toeplitz Yule-Walker 互验并给出显式提示。

    pkg_root    = fileparts(mfilename('fullpath'));
    in_data_dir = fullfile(pkg_root, 'input_data');
    ref_res_dir = fullfile(pkg_root, 'results');
    ref_fig_dir = fullfile(pkg_root, 'figures');
    src_dir     = fullfile(pkg_root, 'src');
    exp_dir     = fullfile(pkg_root, 'experiments');
    ver_dir     = fullfile(pkg_root, 'verify');

    % 1. 构造默认隔离输出目录 rerun/<run_id>/{results, figures} 或校验自定义目录
    run_id = '';
    run_root = '';
    if nargin < 1 || isempty(out_results_dir)
        [run_id, run_root] = make_unique_rerun_dir(fullfile(pkg_root, 'rerun'));
        out_results_dir = fullfile(run_root, 'results');
        if nargin < 2 || isempty(out_figures_dir)
            out_figures_dir = fullfile(run_root, 'figures');
        else
            out_figures_dir = resolve_target_path(out_figures_dir);
        end
    else
        out_results_dir = resolve_target_path(out_results_dir);
        if nargin < 2 || isempty(out_figures_dir)
            out_figures_dir = fullfile(fileparts(out_results_dir), 'figures');
            if paths_overlap(out_figures_dir, out_results_dir)
                out_figures_dir = [out_results_dir, '_figures'];
            end
        else
            out_figures_dir = resolve_target_path(out_figures_dir);
        end
        run_id = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'));
        run_root = fileparts(out_results_dir);
    end

    % 2. 保护只读正式存档目录：严禁任何默认或自定义输出写入 input_data / results / figures
    protected_dirs = {in_data_dir, ref_res_dir, ref_fig_dir};
    protected_labels = {'input_data (只读输入基准)', 'results (只读正式参考结果)', 'figures (只读正式参考图表)'};
    for p_idx = 1:numel(protected_dirs)
        if paths_overlap(out_results_dir, protected_dirs{p_idx})
            error('MSP:ProtectedOutputDir', ...
                '拒绝写入受保护目录 %s！请指定独立输出目录（请求 out_results_dir = %s）。', ...
                protected_labels{p_idx}, out_results_dir);
        end
        if paths_overlap(out_figures_dir, protected_dirs{p_idx})
            error('MSP:ProtectedOutputDir', ...
                '拒绝写入受保护目录 %s！请指定独立输出目录（请求 out_figures_dir = %s）。', ...
                protected_labels{p_idx}, out_figures_dir);
        end
    end

    if ~exist(out_results_dir, 'dir'), mkdir(out_results_dir); end
    if ~exist(out_figures_dir, 'dir'), mkdir(out_figures_dir); end

    addpath(pkg_root, '-begin');
    addpath(src_dir,  '-begin');
    addpath(exp_dir,  '-begin');
    addpath(ver_dir,  '-begin');

    fprintf('=========================================================================\n');
    fprintf('  《现代信号处理》课程设计 — MATLAB R2024b 独立可移植一键复现程序包\n');
    fprintf('  本次运行标识: %s\n', run_id);
    fprintf('  程序包根目录: %s\n', pkg_root);
    fprintf('  只读输入基准: %s\n', in_data_dir);
    fprintf('  本次结果目录: %s\n', out_results_dir);
    fprintf('  本次成图目录: %s\n', out_figures_dir);
    fprintf('  存档保护状态: results/ 与 figures/ 与 input_data/ 全程只读不受改动\n');
    fprintf('=========================================================================\n\n');

    t0 = tic;

    fprintf('>>> [1/7] 单元测试与课本例题/数值边界核验 (TestCourseAlgorithms, 9项)...\n');
    t_step = tic;
    test_res = runtests(fullfile(ver_dir, 'TestCourseAlgorithms.m'));
    disp(table(test_res));
    n_pass = sum([test_res.Passed]);
    n_tot  = numel(test_res);
    assert(n_pass == n_tot && n_tot == 9, ...
        sprintf('单元测试未全部通过: %d/%d', n_pass, n_tot));
    results.run_id          = run_id;
    results.out_results_dir = out_results_dir;
    results.out_figures_dir = out_figures_dir;
    results.tests           = test_res;
    results.t_tests_sec     = toc(t_step);
    fprintf('[OK] 单元测试 %d/%d 全部通过 (%.2f s)\n\n', n_pass, n_tot, results.t_tests_sec);

    fprintf('>>> [2/7] 跨语言短窗 500 帧逐帧复核 (verify_short_window_v3)...\n');
    t_step = tic;
    results.verify = verify_short_window_v3(fullfile(in_data_dir, 'short_window.mat'), out_results_dir);
    results.t_verify_sec = toc(t_step);
    fprintf('[OK] 短窗逐帧复核完成 (%.2f s)\n\n', results.t_verify_sec);

    fprintf('>>> [3/7] 第4章自适应滤波与阻塞矩阵 MWF(算法4.3) 500帧独立测试 (exp_ch4)...\n');
    t_step = tic;
    results.ch4 = exp_ch4_adaptive_mwf_compare_v3(out_results_dir);
    results.t_ch4_sec = toc(t_step);
    fprintf('[OK] 第4章滤波对照完成 (%.2f s)\n\n', results.t_ch4_sec);

    fprintf('>>> [4/7] 第3章多算法 (N=64 13配置 + N=128 8配置) 500帧同帧对照 (exp_ch3)...\n');
    t_step = tic;
    results.ch3 = exp_ch3_full_spectrum_compare_v3(in_data_dir, out_results_dir);
    results.t_ch3_sec = toc(t_step);
    fprintf('[OK] 第3章频谱与测频对照完成 (%.2f s)\n\n', results.t_ch3_sec);

    fprintf('>>> [5/7] 第3章 AIC / MDL 信源数自动定阶与双孔径诊断 (M=16 & M=32)...\n');
    t_step = tic;
    results.aic_mdl = exp_ch3_aic_mdl_order_v3(in_data_dir, out_results_dir);
    results.t_aic_mdl_sec = toc(t_step);
    fprintf('[OK] AIC/MDL 定阶实验完成 (%.2f s)\n\n', results.t_aic_mdl_sec);

    fprintf('>>> [6/7] ESPRIT 控制变量对照与色噪声/AR(3)特征谱诊断 (exp_esprit)...\n');
    t_step = tic;
    results.esprit_diag = exp_esprit_diagnostics_v3(in_data_dir, out_results_dir);
    results.t_esprit_sec = toc(t_step);
    fprintf('[OK] ESPRIT 控制变量诊断完成 (%.2f s)\n\n', results.t_esprit_sec);

    fprintf('>>> [7/7] 基于本次新算结果导出全部 8 幅原生 MATLAB 仿真图 (Fig1~Fig8)...\n');
    t_step = tic;
    plot_all_matlab_figs_v3(in_data_dir, out_results_dir, out_figures_dir);
    results.t_plot_sec = toc(t_step);
    fprintf('[OK] 全部 8 幅图表导出完成 (%.2f s)\n\n', results.t_plot_sec);

    results.elapsed_sec = toc(t0);

    % 写出 UTF-8 运行摘要日志到本次独立目录（便于任何编辑器直接无乱码阅读）
    summary_log_path = fullfile(run_root, sprintf('run_summary_%s.log', run_id));
    if ~exist(run_root, 'dir'), mkdir(run_root); end
    write_utf8_summary(summary_log_path, pkg_root, in_data_dir, out_results_dir, out_figures_dir, ...
        n_pass, n_tot, results);
    results.summary_log_path = summary_log_path;

    fprintf('=========================================================================\n');
    fprintf('  全部 MATLAB 测试、仿真实验与 8 幅成图已完成！总耗时 %.2f 秒。\n', results.elapsed_sec);
    fprintf('  - 单元测试  : %d/%d 通过 (%.2f s)\n', n_pass, n_tot, results.t_tests_sec);
    fprintf('  - 短窗复核  : 最大跨语言频差 %.6e Hz (%.2f s)\n', results.verify.max_diff_overall_hz, results.t_verify_sec);
    fprintf('  - 第4章对照 : 四级 MWF 输出 SINR = %.2f dB, 增益 %.2f dB (%.2f s)\n', ...
        results.ch4.sinr_mean(8), results.ch4.gain_mean(8), results.t_ch4_sec);
    fprintf('  - 第3章对照 : N=64 (13配置) & N=128 (8配置) 完成 (%.2f s)\n', results.t_ch3_sec);
    fprintf('  - AIC/MDL   : M=16 & M=32 定阶统计完成 (%.2f s)\n', results.t_aic_mdl_sec);
    fprintf('  - ESPRIT诊断: 24组 N=64 配置 + N=128 + WGN + 特征谱完成 (%.2f s)\n', results.t_esprit_sec);
    fprintf('  - 仿真成图  : Fig1~Fig8 (.png + .pdf) 已由本次新算结果导出 (%.2f s)\n', results.t_plot_sec);
    fprintf('  本次结果目录: %s\n', out_results_dir);
    fprintf('  本次成图目录: %s\n', out_figures_dir);
    fprintf('  UTF-8 摘要  : %s\n', summary_log_path);
    fprintf('=========================================================================\n');
end

function [run_id, run_root] = make_unique_rerun_dir(rerun_base)
    if ~exist(rerun_base, 'dir'), mkdir(rerun_base); end
    base_id = ['run_', char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'))];
    run_id = base_id;
    run_root = fullfile(rerun_base, run_id);
    suffix = 1;
    while exist(run_root, 'dir')
        run_id = sprintf('%s_%02d', base_id, suffix);
        run_root = fullfile(rerun_base, run_id);
        suffix = suffix + 1;
    end
    mkdir(run_root);
end

function abs_p = resolve_target_path(p)
    p = char(p);
    if is_absolute_path(p)
        raw_p = p;
    else
        raw_p = fullfile(pwd, p);
    end
    abs_p = char(java.io.File(raw_p).getCanonicalPath());
end

function tf = is_absolute_path(p)
    tf = (~isempty(p) && (p(1) == '/' || p(1) == '\')) || ...
         (numel(p) >= 2 && p(2) == ':');
end

function tf = paths_overlap(p1, p2)
    a = normalize_cmp_path(resolve_target_path(p1));
    b = normalize_cmp_path(resolve_target_path(p2));
    tf = strcmp(a, b) || startsWith(a, [b, filesep]) || startsWith(b, [a, filesep]);
end

function s = normalize_cmp_path(p)
    s = char(p);
    while numel(s) > 1 && (s(end) == '/' || s(end) == '\')
        if ispc && numel(s) == 3 && s(2) == ':'
            break;
        end
        s(end) = [];
    end
    if ispc
        s = lower(strrep(s, '/', '\'));
    end
end

function write_utf8_summary(log_path, pkg_root, in_data_dir, out_res_dir, out_fig_dir, n_pass, n_tot, results)
    fid = fopen(log_path, 'w', 'n', 'UTF-8');
    if fid < 0
        warning('MSP:LogOpenFailed', '无法创建 UTF-8 运行摘要日志: %s', log_path);
        return;
    end
    cleaner = onCleanup(@() fclose(fid)); %#ok<NASGU>
    fprintf(fid, '=========================================================================\n');
    fprintf(fid, '《现代信号处理》课程设计 — MATLAB 独立运行摘要 (UTF-8)\n');
    fprintf(fid, '运行时间    : %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
    fprintf(fid, 'MATLAB 版本 : %s\n', version);
    fprintf(fid, '运行标识    : %s\n', results.run_id);
    fprintf(fid, '程序包目录  : %s\n', pkg_root);
    fprintf(fid, '只读输入库  : %s\n', in_data_dir);
    fprintf(fid, '本次结果目录: %s\n', out_res_dir);
    fprintf(fid, '本次成图目录: %s\n', out_fig_dir);
    fprintf(fid, '=========================================================================\n');
    fprintf(fid, '1. 单元测试 (TestCourseAlgorithms) : %d/%d 通过 (%.2f s)\n', n_pass, n_tot, results.t_tests_sec);
    fprintf(fid, '2. 短窗 1000 帧跨语言复核          : max_diff = %.6e Hz (%.2f s)\n', results.verify.max_diff_overall_hz, results.t_verify_sec);
    fprintf(fid, '3. 第 4 章 500 帧独立测试          : 四级 MWF 输出 SINR = %.4f dB, 增益 = %.4f dB (%.2f s)\n', ...
        results.ch4.sinr_mean(8), results.ch4.gain_mean(8), results.t_ch4_sec);
    fprintf(fid, '4. 第 3 章 N=64(13) & N=128(8)     : 完成 (%.2f s)\n', results.t_ch3_sec);
    fprintf(fid, '5. AIC/MDL 双孔径定阶 (M=16 & 32)  : 完成 (%.2f s)\n', results.t_aic_mdl_sec);
    fprintf(fid, '6. ESPRIT 控制变量与色噪声诊断     : 完成 (%.2f s)\n', results.t_esprit_sec);
    fprintf(fid, '7. 8 幅原生 MATLAB 仿真图导出      : 完成 (%.2f s)\n', results.t_plot_sec);
    fprintf(fid, '总耗时                             : %.2f s\n', results.elapsed_sec);
end