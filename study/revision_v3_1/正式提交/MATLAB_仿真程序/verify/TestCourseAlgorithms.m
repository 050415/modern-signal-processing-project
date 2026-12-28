classdef TestCourseAlgorithms < matlab.unittest.TestCase
% TESTCOURSEALGORITHMS 核验全部自编课本算法（v3 独立可移植版）：
%   复现讲义例题、内置/无工具箱独立互验、数值安全回归及 ESPRIT FB 互协方差/色噪声解析诊断

    methods (TestClassSetup)
        function addProjectPaths(testCase)
            root_dir = fileparts(fileparts(mfilename('fullpath')));
            src_dir  = fullfile(root_dir, 'src');
            addpath(root_dir, '-begin');
            addpath(src_dir, '-begin');
            testCase.addTeardown(@() rmpath(src_dir, root_dir));
        end
    end

    methods (Test)
        function testDigitalDDCAccuracyAndCFO(testCase)
            % 核验第1章数字正交解调：无噪单音解调精度与频偏响应
            fs = 1000; decim = 4; fs_if = fs * decim; fc = 1000;
            N_bb = 256; N_if = N_bb * decim;
            n_if = 0:(N_if - 1);
            f0 = 120; A0 = 1.5; phi0 = 0.7;
            s_bb_if = A0 * exp(1j * (2 * pi * (f0 / fs_if) * n_if + phi0));
            x_if = real(s_bb_if .* exp(1j * 2 * pi * (fc / fs_if) * n_if));

            [u_bb, ~, ~, ~] = digital_ddc(x_if, fs_if, fc, decim, 64, 0.22, 0, 0);
            idx = 30:(N_bb - 30);
            s_ref = A0 * exp(1j * (2 * pi * (f0 / fs) * (0:N_bb-1) + phi0));
            rel_err = norm(u_bb(idx) - s_ref(idx)) / norm(s_ref(idx));
            testCase.verifyLessThan(rel_err, 5e-3, '理想数字正交解调复包络相对误差应小于0.5%');

            % 注入载波频偏 +10 Hz，解调后信号频率应偏移 -10 Hz (即 110 Hz)
            cfo = 10;
            [u_cfo, ~, ~, ~] = digital_ddc(x_if, fs_if, fc, decim, 64, 0.22, cfo, 0);
            nfft = 4096;
            f_axis = (-nfft/2 : nfft/2 - 1) * (fs / nfft);
            [~, pk] = max(abs(fftshift(fft(u_cfo(idx), nfft))));
            testCase.verifyEqual(f_axis(pk), f0 - cfo, 'AbsTol', 1.0, '载波频偏引起的基带频移应与第1章公式一致');
        end

        function testMWFMatchesTextbookAndFullWiener(testCase)
            % 1. 严格复现《第4章 1217.pdf》p.27 & p.99-101 原题参数（无循环反推！）
            R0 = [1.0997, 0.4997; 0.4997, 1.0997];
            p0 = [0.5270; -0.4458];
            sigma2_d = 0.9486;

            % 独立核验维纳-霍夫最优解与最小均方误差
            w_opt = R0 \ p0;
            testCase.verifyEqual(w_opt, [0.8361; -0.7853], 'AbsTol', 1e-4, ...
                '维纳最优权向量应独立匹配第4章p.27例题 [0.8361; -0.7853]');
            J_min_wiener = real(sigma2_d - p0' * w_opt);
            testCase.verifyEqual(J_min_wiener, 0.1579, 'AbsTol', 1e-4, ...
                '维纳最小均方误差应独立匹配第4章p.27例题 0.1579');

            % 独立核验算法4.2（MWF stats模式）输出与各级不变量（PPT p.99-101）
            res_stats = filter_mwf('stats', R0, p0, sigma2_d, 2);
            testCase.verifyEqual(res_stats.J_min, J_min_wiener, 'AbsTol', 1e-12, ...
                '算法4.2最小均方误差应与维纳-霍夫解精确一致');
            testCase.verifyEqual(res_stats.w_equiv, w_opt, 'AbsTol', 1e-10, ...
                '满级多级维纳等价权向量应与维纳-霍夫最优解完全一致');
            testCase.verifyEqual(res_stats.delta(1), 0.6903, 'AbsTol', 1e-4, ...
                '算法4.2首级互相关范数 delta(1) 应匹配讲义 p.99 值 0.6903');
            testCase.verifyEqual(res_stats.xi(1), 0.6026, 'AbsTol', 1e-4, ...
                '算法4.2首级残差方差 xi(1) 应匹配讲义 p.100 值 0.6026');
            testCase.verifyEqual(res_stats.w_stage(1), 1.1455, 'AbsTol', 1e-4, ...
                '算法4.2首级标量权值 w_1 应匹配讲义 p.101 值 1.1455');

            % 2. 验证算法4.3（基于观测数据，免求逆）在满级 D=M 时精确等价于样本维纳滤波
            rng(42);
            M = 8; N = 400;
            u = filter(1, [1, -0.7, 0.2], (randn(1, N) + 1j * randn(1, N)) / sqrt(2));
            h_true = [1.0; 0.5*exp(1j*0.3); -0.3; 0.2*exp(-1j*0.5)];
            d = filter(h_true, 1, u) + 0.1 * (randn(1, N) + 1j * randn(1, N));

            res_w = filter_wiener_lms(u, d, M, 'wiener', struct('reg', 0));
            res_mwf = filter_mwf('data', u, d, M, M);

            testCase.verifyFalse(res_w.reg_applied, '良态满样本维纳滤波不应触发额外正则保护');
            testCase.verifyEqual(res_mwf.e0(M:end), res_w.e(M:end), 'AbsTol', 1e-9, ...
                '算法4.3在满级分解 D=M 时输出误差必须精确等于样本维纳滤波');
            testCase.verifyEqual(res_mwf.w_equiv, res_w.w, 'AbsTol', 1e-8, ...
                '算法4.3满级等价权向量应与直接求解维纳-霍夫方程一致');
        end

        function testMWFDegenerateZeroInput(testCase)
            % 核验 filter_mwf 在 delta(1) < 1e-14 退化情形（零输入/完全不相关）下不崩溃
            rng(7);
            M = 8; D = 4; N = 64;
            d_nz = (randn(1, N) + 1j * randn(1, N)) / sqrt(2);
            u_zero = zeros(1, N);

            % 1) data 模式：零参考输入
            r_d1 = filter_mwf('data', u_zero, d_nz, M, D);
            testCase.verifyEqual(r_d1.D_eff, 0);
            testCase.verifyEqual(r_d1.w_equiv, zeros(M, 1));
            testCase.verifyEqual(r_d1.d_hat0, zeros(1, N));
            testCase.verifyEqual(r_d1.e0, d_nz);
            testCase.verifyEqual(r_d1.J_min, mean(abs(d_nz(M:end)).^2), 'AbsTol', 1e-14);

            % 2) data 模式：零期望信号
            u_nz = (randn(1, N) + 1j * randn(1, N)) / sqrt(2);
            r_d2 = filter_mwf('data', u_nz, zeros(1, N), M, D);
            testCase.verifyEqual(r_d2.D_eff, 0);
            testCase.verifyEqual(r_d2.w_equiv, zeros(M, 1));
            testCase.verifyEqual(r_d2.J_min, 0, 'AbsTol', 1e-14);

            % 3) stats 模式：零互相关向量 p0 = 0
            r_s = filter_mwf('stats', eye(M), zeros(M, 1), 1.75, D);
            testCase.verifyEqual(r_s.D_eff, 0);
            testCase.verifyEqual(r_s.w_equiv, zeros(M, 1));
            testCase.verifyEqual(r_s.J_min, 1.75, 'AbsTol', 1e-14);
        end

        function testAdaptiveLMSConvergence(testCase)
            % 验证 LMS / NLMS / 变步长VSS-LMS / 泄漏LMS 收敛性及干扰抑制能力
            cfg = config_params('textbook_demo');
            rng(cfg.seed);
            sig = gen_echo_signal(cfg, 1200, 'uav', 25, 15);
            M = 8;

            res_lms  = filter_wiener_lms(sig.c_ref, sig.d_main, M, 'lms',  struct('mu', 1.2e-4));
            res_nlms = filter_wiener_lms(sig.c_ref, sig.d_main, M, 'nlms', struct('mu', 0.25, 'eps', 1e-6));
            res_vss  = filter_wiener_lms(sig.c_ref, sig.d_main, M, 'vss_lms', ...
                struct('alpha', 0.97, 'gamma', 2e-6, 'mu_max', 4e-4, 'mu_min', 3e-5));

            P_in = mean(abs(sig.d_main).^2);
            testCase.verifyLessThan(10*log10(mean(res_nlms.mse(end-200:end)) / P_in), -15, ...
                'NLMS 稳态输出功率相比强干扰输入应降低至少15 dB');
            testCase.verifyLessThan(10*log10(mean(res_vss.mse(end-200:end)) / P_in), -15, ...
                '变步长 VSS-LMS 稳态输出功率相比强干扰输入应降低至少15 dB');
            testCase.verifyLessThan(10*log10(mean(res_lms.mse(end-200:end)) / P_in), -10, ...
                '定步长 LMS 稳态输出功率相比强干扰输入应降低至少10 dB');
        end

        function testLevinsonDurbinMatchesBuiltIn(testCase)
            % 核对自编 Levinson-Durbin (算法3.2) 与独立 Toeplitz Yule-Walker 直接求解的一致性；
            % 若已安装 Signal Processing Toolbox，同时与内置 levinson() 互验；否则给出显式透明提示。
            rng(123);
            N = 256; p = 10;
            x = filter(1, [1, -1.2, 0.55], (randn(1, N) + 1j * randn(1, N)) / sqrt(2));
            out = spec_classic_ar(x, 1000, 1024, struct('ar_order', p));

            % 1) 始终执行零工具箱依赖的独立 Toeplitz Yule-Walker 直接求解互验
            r = out.r_biased;
            R_toep = toeplitz(r(1:p), conj(r(1:p)));
            a_tail = R_toep \ (-r(2:p+1).');
            a_yw = [1, a_tail.'];
            sigma2_yw = real(r(1) + a_tail.' * conj(r(2:p+1).'));
            testCase.verifyEqual(out.ar_a, a_yw, 'AbsTol', 1e-11, ...
                '自编Levinson-Durbin系数应与独立Toeplitz Yule-Walker直接求解精确一致');
            testCase.verifyEqual(out.ar_sigma2, sigma2_yw, 'AbsTol', 1e-11, ...
                '自编Levinson-Durbin噪声方差应与独立Toeplitz Yule-Walker直接求解精确一致');

            % 2) 条件执行 Signal Processing Toolbox 内置 levinson() 互验
            has_spt = license('test', 'Signal_Toolbox') && ~isempty(which('levinson'));
            if has_spt
                [a_ref, e_ref] = levinson(out.r_biased, p);
                testCase.verifyEqual(out.ar_a, a_ref, 'AbsTol', 1e-11, ...
                    '自编Levinson-Durbin算法系数应与MATLAB内置levinson完全一致');
                testCase.verifyEqual(out.ar_sigma2, real(e_ref), 'AbsTol', 1e-11, ...
                    '自编Levinson-Durbin噪声方差估计应与MATLAB内置一致');
            else
                warning('TestCourseAlgorithms:SignalToolboxUnavailable', ...
                    ['Signal Processing Toolbox (levinson) 未安装或无许可，', ...
                     '本次仅执行了独立 Toeplitz Yule-Walker 直接求解互验（已通过 AbsTol=1e-11）。']);
            end
        end

        function testSubspaceAndAPESTextbookExample(testCase)
            % 复现第3章 例3.4 / 例3.5 / 例3.6 / 例3.7 / 例3.8
            % 精确采用讲义幅度 [1.0, 1.0, 0.5] (SNR = [30, 30, 27] dB, sigma2 = 0.001), N = 64
            rng(2026);
            N = 64; fs = 1.0; n = 0:(N - 1);
            f_true = [0.10, 0.25, 0.27];
            amps = [1.0, 1.0, 0.5];
            phi = 2 * pi * rand(1, 3);
            s = zeros(1, N);
            for k = 1:3
                s = s + amps(k) * exp(1j * (2 * pi * f_true(k) * n + phi(k)));
            end
            sigma2 = 0.001;
            x = s + sqrt(sigma2 / 2) * (randn(1, N) + 1j * randn(1, N));

            % 1. Root-MUSIC & ESPRIT 核对
            sub = freq_subspace(x, 12, 3, fs, 4096, false);
            testCase.verifyEqual(sub.f_rootmusic_hz, f_true, 'AbsTol', 3e-3, ...
                'Root-MUSIC 应准确复现第3章例3.7三频分辨精度');
            testCase.verifyEqual(sub.f_esprit_hz, f_true, 'AbsTol', 3e-3, ...
                'ESPRIT 应准确复现第3章例3.8三频分辨精度');

            % 2. AIC & MDL 信号源个数核对
            sn = est_source_num(sub.R_hat, N - 12 + 1);
            testCase.verifyEqual(sn.K_mdl, 3, '高信噪比下 MDL 应准确估计出3个信号源');
            testCase.verifyEqual(sn.K_aic, 3, '高信噪比下 AIC 应准确估计出3个信号源');

            % 3. APES 幅度无偏性核对（讲义原始前向算法 3.7）
            ma = spec_mvdr_apes(x, 16, fs, 4096, false);
            for k = 1:3
                [~, idx_f] = min(abs(ma.f_hz - f_true(k)));
                amp_err = abs(ma.amp_apes(idx_f) - amps(k)) / amps(k);
                testCase.verifyLessThan(amp_err, 0.08, ...
                    sprintf('APES 对频率 %.2f 的幅度估计相对误差应小于 8%%', f_true(k)));
            end
        end

        function testFBAPESExactRank2AndPSD(testCase)
            % 核验修正后的秩-2 FB-APES（[12] Li & Stoica 1996）：
            %   1) Q_fb = R_fb - 0.5*(g_f*g_f' + g_b*g_b') 严格半正定（无负特征值）
            %   2) n_clamped == 0
            %   3) 2x2 Woodbury 结果与直接求解 Q_fb_reg \ g_f, Q_fb_reg \ a 偏差 < 1e-11
            rng(20261224);
            fs = 1000; N = 64; M = 24; nfft = 4096;
            n = 0:(N - 1);
            f_true = [-100, 40, 180, 191];
            amps = [0.55, 1.00, 0.75, 0.65];
            phi = 2 * pi * rand(1, 4);
            s = zeros(1, N);
            for k = 1:4
                s = s + amps(k) * exp(1j * (2 * pi * (f_true(k) / fs) * n + phi(k)));
            end
            P_s = sum(amps.^2);
            sigma2 = P_s / 10^(15 / 10);
            x = s + sqrt(sigma2 / 2) * (randn(1, N) + 1j * randn(1, N));

            out = spec_mvdr_apes(x, M, fs, nfft, true);
            testCase.verifyEqual(out.n_clamped, 0, '秩-2 FB-APES 的 S2 矩阵应严格正定，n_clamped 必须为 0');

            % 独立构造 X_f, X_b, R_fb, Q_fb 逐频点直接求逆对照
            L = N - M + 1;
            X_f = zeros(M, L);
            for l = 1:L
                n_idx = M + l - 1;
                X_f(:, l) = x(n_idx : -1 : n_idx - M + 1).';
            end
            X_b = conj(flipud(fliplr(X_f)));
            R_f = (X_f * X_f') / L;
            R_b = (X_b * X_b') / L;
            R_fb = 0.5 * (R_f + R_b);
            R_fb = 0.5 * (R_fb + R_fb');
            reg = 1e-10 * real(trace(R_fb)) / M;

            % 抽检 4 个真值频点 + 28 个全谱均匀频点
            probe_idx = round(linspace(1, nfft, 28));
            for k = 1:4
                [~, idx_t] = min(abs(out.f_hz - f_true(k)));
                probe_idx(end + 1) = idx_t; %#ok<AGROW>
            end
            probe_idx = unique(probe_idx);

            m_vec = (0:(M - 1)).';
            l_vec = 0:(L - 1);
            max_diff = 0;
            min_eig_raw = inf;
            min_eig_reg = inf;

            for ii = 1:numel(probe_idx)
                idx = probe_idx(ii);
                w = 2 * pi * out.f_hz(idx) / fs;
                a = exp(-1j * m_vec * w);
                g_f = (X_f * exp(-1j * w * (M - 1 + l_vec)).') / L;
                g_b = (X_b * exp(-1j * w * l_vec).') / L;

                Q_fb = R_fb - 0.5 * (g_f * g_f' + g_b * g_b');
                Q_fb = 0.5 * (Q_fb + Q_fb');
                Q_reg = Q_fb + reg * eye(M);

                min_eig_raw = min(min_eig_raw, min(real(eig(Q_fb))));
                min_eig_reg = min(min_eig_reg, min(real(eig(Q_reg))));

                alpha_direct = (a' * (Q_reg \ g_f)) / (a' * (Q_reg \ a));
                max_diff = max(max_diff, abs(out.alpha_apes(idx) - alpha_direct));
            end

            testCase.verifyGreaterThan(min_eig_raw, -1e-12, 'Q_fb 必须满足半正定性（无负特征值）');
            testCase.verifyGreaterThan(min_eig_reg, 0, '正则化后的 Q_fb + reg*I 必须严格正定');
            testCase.verifyLessThan(max_diff, 1e-11, ...
                '2x2 Woodbury 秩-2 FB-APES 复幅度必须与直接求解 Q_fb \ g_f 一致至 < 1e-11');
        end

        function testESPRITNoiselessAndProjectedSubspace(testCase)
            % 1) 无噪 4 频 [-100, 40, 180, 191] Hz：算法 3.11 应精确还原至 < 1e-6 Hz
            fs = 1000; N = 64; n = 0:(N - 1);
            f_true = [-100, 40, 180, 191];
            amps = [0.55, 1.00, 0.75, 0.65];
            phi = [0.3, 1.2, 2.5, 4.1];
            s = zeros(1, N);
            for k = 1:4
                s = s + amps(k) * exp(1j * (2 * pi * (f_true(k) / fs) * n + phi(k)));
            end

            sub_clean = freq_subspace(s, 16, 4, fs, 4096, false);
            testCase.verifyFalse(sub_clean.fallback_used, '无噪情形下算法3.11不应触发奇异回退');
            testCase.verifyEqual(sub_clean.f_esprit_hz, f_true, 'AbsTol', 1e-6, ...
                '无噪 4 频下讲义算法3.11应精确恢复全部频率至 < 1e-6 Hz');

            % 2) 15 dB 白噪声下（M=32, FB）：信号子空间投影广义铅笔应准确分辨4频（含180/191 Hz）
            rng(20261224);
            P_s = sum(amps.^2);
            sigma2 = P_s / 10^(15 / 10);
            x_noisy = s + sqrt(sigma2 / 2) * (randn(1, N) + 1j * randn(1, N));

            sub_noisy = freq_subspace(x_noisy, 32, 4, fs, 4096, true);
            testCase.verifyEqual(sub_noisy.f_esprit_proj_hz, f_true, 'AbsTol', 3.0, ...
                '15 dB 白噪声下信号子空间投影广义铅笔应准确恢复全部 4 条谱线');
        end

        function testESPRITFBCrossCovAndAPESDiagnostic(testCase)
            % v3 新增第9项单元测试：
            % 1) 核验无噪 4 频 [-100, 40, 180, 191] Hz 下，alg311_fb = false、alg311_fb = true
            %    以及信号子空间投影 ESPRIT (fb_avg = true) 在 M=16 与 M=32 下均精确恢复至 < 1e-6 Hz，
            %    从而严格证实前后向互协方差公式 J * R_xy.' * J 旋转方向无误；
            % 2) 核验理论前级 AR(3) + 35 dB 参考白噪声 M=8 相关矩阵条件数约 2.4818e4；
            % 3) 核验 400 Hz DDC 低通滤波器 4 倍抽取纯白噪声 M=16 Toeplitz 相关矩阵特征值比约 149.13。
            cfg = config_params('formal_suite');
            fs = cfg.fs;
            N = cfg.spec.N_short;
            n = 0:(N - 1);
            f_true = [-100, 40, 180, 191];
            amps   = [0.55, 1.00, 0.75, 0.65];
            phi    = [0.3, 1.2, 2.5, 4.1];
            s = zeros(1, N);
            for k = 1:4
                s = s + amps(k) * exp(1j * (2 * pi * (f_true(k) / fs) * n + phi(k)));
            end

            for M = [16, 32]
                sub_nofb = freq_subspace(s, M, 4, fs, 4096, false, false);
                sub_fb   = freq_subspace(s, M, 4, fs, 4096, true,  true);

                testCase.verifyFalse(sub_nofb.fallback_used, ...
                    sprintf('无噪 M=%d alg311_fb=false 不应触发回退', M));
                testCase.verifyFalse(sub_fb.fallback_used, ...
                    sprintf('无噪 M=%d alg311_fb=true 不应触发回退', M));
                testCase.verifyEqual(sub_nofb.f_esprit_hz, f_true, 'AbsTol', 1e-6, ...
                    sprintf('无噪 M=%d alg311_fb=false 应精确恢复至 < 1e-6 Hz', M));
                testCase.verifyEqual(sub_fb.f_esprit_hz, f_true, 'AbsTol', 1e-6, ...
                    sprintf('无噪 M=%d alg311_fb=true (J*R_xy.''*J) 应精确恢复至 < 1e-6 Hz', M));
                testCase.verifyEqual(sub_fb.f_esprit_proj_hz, f_true, 'AbsTol', 1e-6, ...
                    sprintf('无噪 M=%d 投影 ESPRIT (fb_avg=true) 应精确恢复至 < 1e-6 Hz', M));
            end

            % 理论前级 AR(3) + 35 dB 参考白噪声 M=8 Toeplitz 相关矩阵条件数核验 (~2.4818e4)
            ar_a = cfg.clutter.ar_a;
            p = numel(ar_a) - 1;
            F = [-ar_a(2:end); eye(p - 1), zeros(p - 1, 1)];
            Q = zeros(p); Q(1, 1) = 1;
            P_lyap = reshape((eye(p^2) - kron(F, F)) \ Q(:), p, p);
            r_ar = zeros(cfg.filt.M, 1);
            r_ar(1:p) = P_lyap(1, 1:p).';
            for lag = (p + 1):cfg.filt.M
                r_ar(lag) = -ar_a(2:end) * r_ar(lag - 1 : -1 : lag - p);
            end
            R_u_th = toeplitz(r_ar / r_ar(1)) + 10^(-cfg.clutter.ref_snr_db / 10) * eye(cfg.filt.M);
            ev_u = sort(real(eig(R_u_th)), 'descend');
            kappa_u = ev_u(1) / ev_u(end);
            testCase.verifyEqual(kappa_u, 2.4818e4, 'RelTol', 1e-4, ...
                '理论前级 AR(3)+35dB 参考噪声 M=8 条件数应为 ~2.4818e4');

            % 400 Hz DDC 低通滤波器 4 倍抽取纯白噪声 M=16 Toeplitz 特征值比核验 (~149.13)
            ord = cfg.ddc_fir_order;
            tau = ord / 2; kk = 0:ord; mm = kk - tau;
            wc = pi * cfg.ddc_cutoff;
            h_id = zeros(1, ord + 1);
            h_id(mm == 0) = wc / pi;
            h_id(mm ~= 0) = sin(wc * mm(mm ~= 0)) ./ (pi * mm(mm ~= 0));
            h_lpf = h_id .* (0.54 - 0.46 * cos(2 * pi * kk / ord));
            h_lpf = h_lpf / sum(h_lpf);
            r_full = conv(h_lpf, fliplr(h_lpf));
            center = ord + 1;
            r_dec = zeros(16, 1);
            for lag = 0:15
                idx = center + cfg.decim * lag;
                if idx <= numel(r_full)
                    r_dec(lag + 1) = r_full(idx);
                end
            end
            ev_lpf = sort(real(eig(toeplitz(r_dec))), 'descend');
            ratio_lpf = ev_lpf(1) / ev_lpf(end);
            testCase.verifyEqual(ratio_lpf, 149.13, 'RelTol', 5e-4, ...
                '400 Hz LPF 4倍抽取纯白噪声 M=16 特征值比应为 ~149.13');
        end
    end
end
