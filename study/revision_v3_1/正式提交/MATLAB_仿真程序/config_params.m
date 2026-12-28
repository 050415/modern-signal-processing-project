function cfg = config_params(profile)
% CONFIG_PARAMS 统一配置《现代信号处理》课程仿真全部参数（v3 独立可移植版）
% 用法:
%   cfg = config_params()                % 默认 'formal_suite'（500帧正式实验口径）
%   cfg = config_params('formal_suite')  % 500帧正式课程融合与诊断实验参数
%   cfg = config_params('textbook_demo') % 第1-4章单章教学演示参数
% 注：纯参数构造，全部路径均由 mfilename('fullpath') 动态推导，不执行 mkdir 等文件系统副作用。

    if nargin < 1 || isempty(profile)
        profile = 'formal_suite';
    end
    profile = lower(char(profile));
    cfg.profile = profile;

    % -------------------- 1. 采样与正交解调参数（第1章） --------------------
    cfg.fs = 1000;                  % 基带观测采样率 (Hz)
    cfg.decim = 4;                  % 数字正交解调抽取倍数
    cfg.fs_if = cfg.fs * cfg.decim; % 高频模拟采样率 = 4000 Hz
    cfg.fc = 1000;                  % 信号载波频率 (Hz)，对应数字角频率 pi/2
    cfg.ddc_fir_order = 64;         % 数字正交解调低通FIR滤波器阶数（偶数，线性相位）
    cfg.ddc_cutoff = 0.20;          % 低通归一化截止频率 (400 / 2000, 相对于 fs_if/2)
    cfg.interp_cutoff = 0.22;       % 插值抗镜像低通归一化截止频率 (440 / 2000)
    cfg.cfo_demo_hz = 12;           % 载波频偏演示值 (Hz)
    cfg.cpo_demo_rad = 0.6;         % 载波初始相偏演示值 (rad)

    % -------------------- 2. 低空目标多频特征参数 --------------------
    % 旋翼无人机目标：4条谱线，近邻双频 180 Hz 与 191 Hz（间距 11 Hz < 15.625 Hz）
    cfg.uav.freqs_hz = [40, 180, 191, -100];      % 4个特征频率 (Hz)
    cfg.uav.amps     = [1.00, 0.75, 0.65, 0.55];  % 4个分量的真实幅度
    cfg.uav.K        = numel(cfg.uav.freqs_hz);

    % 飞鸟对照目标
    cfg.bird.freqs_hz = [35, 46, 24];             % 3个特征频率 (Hz)
    cfg.bird.amps     = [0.90, 0.28, 0.25];       % 真实幅度
    cfg.bird.K        = numel(cfg.bird.freqs_hz);

    % -------------------- 3. 强相关地物背景干扰参数（第2章 AR 模型） --------------------
    p1 = 0.94;
    p2 = 0.92 * exp(1j * 2 * pi * (12 / cfg.fs));
    p3 = conj(p2);
    cfg.clutter.ar_a = real(poly([p1, p2, p3]));  % [1, a1, a2, a3]
    cfg.clutter.csr_db = 25;                      % 背景干扰与有用信号功率比 (dB)
    cfg.clutter.snr_db_default = 15;              % 有用信号与白噪声功率比 (dB)
    cfg.clutter.channel_h = [1.0, 0.65*exp(1j*0.4), -0.35*exp(-1j*0.7), 0.20*exp(1j*1.1)].';
    cfg.clutter.ref_snr_db = 35;                  % 参考通道自身观测热噪声信噪比 (dB)

    % -------------------- 4-6. 随 profile 切换的仿真配置 --------------------
    switch profile
        case 'formal_suite'
            cfg.seed = 20261224;

            % 第4章正式 500 帧独立训练/测试参数
            cfg.filt.N_train = 1024;
            cfg.filt.N_test = 128;
            cfg.filt.N_long = 1024;
            cfg.filt.M = 8;
            cfg.filt.M_adapt = 8;
            cfg.filt.M_high = 16;
            cfg.filt.D_mwf = 4;
            cfg.filt.N_small_list = [20, 28, 40, 64, 128];
            cfg.filt.lms_mu_scale = 0.08;         % mu_lms = lms_mu_scale / tr(R)
            cfg.filt.nlms_mu = 0.12;              % 归一化 NLMS 步长
            cfg.filt.nlms_eps = 1e-6;             % 归一化 NLMS 稳定项
            cfg.filt.vss_alpha = 0.97;            % 变步长 VSS-LMS 遗忘因子
            cfg.filt.vss_gamma_scale = 3e-7;      % gamma = vss_gamma_scale / (P_u / 100)
            cfg.filt.vss_mu_max_scale = 0.25;     % mu_max = vss_mu_max_scale / tr(R)
            cfg.filt.vss_mu_min_scale = 0.02;     % mu_min = vss_mu_min_scale / tr(R)
            cfg.filt.leaky_alpha = 0.02;          % 泄漏 LMS 泄漏因子
            cfg.filt.dl_reg_scale = 1e-3;         % 对角加载系数 1e-3 * tr(R)/M
            cfg.filt.lp_order = 6;                % 单通道线性预测白化阶数
            cfg.filt.N_mc_learn = 100;            % 学习曲线集总平均帧数

            % 第3章正式 500 帧高分辨谱估计与 v3 诊断参数
            cfg.spec.N_short = 64;
            cfg.spec.N_long = 128;
            cfg.spec.nfft = 4096;
            cfg.spec.welch_win = 32;
            cfg.spec.welch_overlap = 16;
            cfg.spec.ar_order = 16;
            cfg.spec.ar_order_128 = 24;
            cfg.spec.M_mvdr_64 = 24;
            cfg.spec.M_mvdr_128 = 32;
            cfg.spec.M_sub = 32;
            cfg.spec.M_sub_music = 32;
            cfg.spec.M_sub_esprit311 = 16;
            cfg.spec.M_esprit_diag = [16, 32];    % v3 控制变量因子实验孔径
            cfg.spec.M_aic_mdl = 16;
            cfg.spec.M_aic_mdl_diag = 32;

            % 蒙特卡洛与评价门限参数
            cfg.mc.N_trials = 500;
            cfg.mc.snr_db_list = [6, 15];
            cfg.mc.N_list = [64, 128];
            cfg.mc.snr_fixed_db = 15;
            cfg.mc.target_pair_hz = [180, 191];
            cfg.mc.resolve_tol_hz = 5.5;
            cfg.mc.tight_tol_hz = 2.0;

        case 'textbook_demo'
            cfg.seed = 20261223;

            % 第1-4章教学演示参数
            cfg.filt.N_train = 1024;
            cfg.filt.N_test = 128;
            cfg.filt.N_long = 1024;
            cfg.filt.M = 8;
            cfg.filt.M_adapt = 8;
            cfg.filt.M_high = 16;
            cfg.filt.D_mwf = 4;
            cfg.filt.N_small_list = [20, 28, 40, 64, 128];
            cfg.filt.lms_mu = 0.0012;
            cfg.filt.lms_mu_scale = 0.08;
            cfg.filt.nlms_mu = 0.25;
            cfg.filt.nlms_eps = 1e-6;
            cfg.filt.vss_alpha = 0.97;
            cfg.filt.vss_gamma = 2.5e-5;
            cfg.filt.vss_mu_max = 0.0045;
            cfg.filt.vss_mu_min = 0.0002;
            cfg.filt.leaky_alpha = 0.02;
            cfg.filt.dl_reg_scale = 1e-3;
            cfg.filt.lp_order = 6;
            cfg.filt.N_mc_learn = 100;

            cfg.spec.N_short = 64;
            cfg.spec.N_long = 128;
            cfg.spec.nfft = 4096;
            cfg.spec.welch_win = 32;
            cfg.spec.welch_overlap = 16;
            cfg.spec.ar_order = 16;
            cfg.spec.ar_order_128 = 24;
            cfg.spec.M_mvdr_64 = 16;
            cfg.spec.M_mvdr_128 = 32;
            cfg.spec.M_sub = 16;
            cfg.spec.M_sub_music = 16;
            cfg.spec.M_sub_esprit311 = 16;
            cfg.spec.M_esprit_diag = [16, 32];
            cfg.spec.M_aic_mdl = 16;
            cfg.spec.M_aic_mdl_diag = 32;

            cfg.mc.N_trials = 300;
            cfg.mc.snr_db_list = -5:3:25;
            cfg.mc.N_list = [32, 48, 64, 96, 128];
            cfg.mc.snr_fixed_db = 12;
            cfg.mc.target_pair_hz = [180, 191];
            cfg.mc.resolve_tol_hz = 5.5;
            cfg.mc.tight_tol_hz = 2.0;

        otherwise
            error('未知配置档位: %s，请使用 ''formal_suite'' 或 ''textbook_demo''。', profile);
    end

    % -------------------- 7. 相对路径信息（纯字符串，无 mkdir 副作用） --------------------
    pkg_root = fileparts(mfilename('fullpath'));
    cfg.paths.root        = pkg_root;
    cfg.paths.src         = fullfile(pkg_root, 'src');
    cfg.paths.verify      = fullfile(pkg_root, 'verify');
    cfg.paths.experiments = fullfile(pkg_root, 'experiments');
    cfg.paths.input_data  = fullfile(pkg_root, 'input_data');
    cfg.paths.results     = fullfile(pkg_root, 'results');
    cfg.paths.figures     = fullfile(pkg_root, 'figures');
end
