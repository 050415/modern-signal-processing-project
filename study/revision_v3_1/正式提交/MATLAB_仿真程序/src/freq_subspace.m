function out = freq_subspace(x, M, K, fs, nfft, fb_avg, alg311_fb)
% FREQ_SUBSPACE 第3章 3.6节 MUSIC（算法3.8）、Root-MUSIC（算法3.9）、ESPRIT（算法3.11 + 信号子空间投影铅笔）
% 全部严格按课程PPT公式纯手写实现（v3 完整控制变量诊断版）
% 输入:
%   x         - 观测信号 (1 x N)
%   M         - 相关矩阵维数 (需满足 M > K)
%   K         - 信号源个数（可由 est_source_num 的 AIC/MDL 提供）
%   fs        - 采样率 (Hz)
%   nfft      - MUSIC 伪谱扫描网格点数
%   fb_avg    - 是否对 R_hat / MUSIC / Root-MUSIC / 信号子空间投影 ESPRIT 启用前后向平滑（默认 false）
%   alg311_fb - 可选第7参数：是否对全维算法 3.11 的 (R_xx, R_xy) 同步启用精确前后向平滑（默认 false，
%               保持旧6参调用与讲义算法 3.11 原式严格一致）。
%               后向配对快拍 X_b = J*conj(Y_es), Y_b = J*conj(X_es) 与前向快拍具有相同相位旋转 +omega，
%               因此精确前后向协方差与互协方差为：
%                 R_xx_fb = 0.5 * (R_xx + J * conj(R_yy) * J)
%                 R_xy_fb = 0.5 * (R_xy + J * (R_xy.') * J)
% 输出 out 包含:
%   f_hz             - 频率轴 [-fs/2, fs/2) (Hz)
%   P_music          - MUSIC 伪谱 (1 x nfft)
%   f_music_hz       - MUSIC 谱峰搜索得到的 K 个频率估计 (Hz)
%   f_rootmusic_hz   - Root-MUSIC 多项式求根得到的 K 个频率估计 (Hz)
%   f_esprit_hz      - 全维算法 3.11 广义特征分解频率估计 (Hz)（受 alg311_fb 控制）
%   f_esprit_proj_hz - 信号子空间投影广义铅笔 (Us'*C_xx_p*Us, Us'*C_xy_p*Us) 频率估计 (Hz)（受 fb_avg 控制）
%   fallback_used    - 布尔标志：算法 3.11 是否触发奇异回退
%   geigs_all        - 算法 3.11 全部原始广义特征值
%   roots_all        - Root-MUSIC 全部多项式根
%   R_hat            - 样本相关矩阵 (M x M)
%   eigvals          - 降序排列的特征值 (M x 1)
%   fb_avg           - 记录输入 fb_avg
%   alg311_fb        - 记录输入 alg311_fb

    if nargin < 6 || isempty(fb_avg), fb_avg = false; end
    if nargin < 7 || isempty(alg311_fb), alg311_fb = false; end

    x = x(:).';
    N = numel(x);
    L = N - M + 1;

    % 1. 构造样本相关矩阵 R_hat (M x M)
    X = zeros(M, L);
    for l = 1:L
        n_idx = M + l - 1;
        X(:, l) = x(n_idx : -1 : n_idx - M + 1).';
    end
    R_hat = (X * X') / L;
    J = fliplr(eye(M));
    if fb_avg
        R_hat = 0.5 * (R_hat + J * conj(R_hat) * J);
    end
    R_hat = 0.5 * (R_hat + R_hat'); % 保证精确 Hermite 对称

    % 2. 特征分解，划分信号子空间 Us 与噪声子空间 G (M x (M-K))
    [V, D_mat] = eig(R_hat);
    [eigvals, idx_sort] = sort(real(diag(D_mat)), 'descend');
    V = V(:, idx_sort);
    K_eff = min(max(1, K), M - 1);
    Us = V(:, 1:K_eff);         % 信号子空间特征向量矩阵 (M x K_eff)
    G  = V(:, K_eff + 1 : end); % 噪声子空间特征向量矩阵
    C_noise = G * G';

    % 3. MUSIC 伪谱（算法3.8）
    f_hz = (-nfft/2 : nfft/2 - 1) * (fs / nfft);
    omega = 2 * pi * f_hz / fs;
    m_vec = (0:(M - 1)).';
    A = exp(-1j * (m_vec * omega));
    denom = real(sum(conj(A) .* (C_noise * A), 1));
    P_music = 1 ./ max(denom, 1e-15);

    f_music_hz = extract_top_k_peaks(P_music, f_hz, K_eff);

    % 4. Root-MUSIC（算法3.9，PPT P133-P136）
    poly_coeffs = zeros(1, 2 * M - 1);
    for l = -(M - 1) : (M - 1)
        c_l = sum(diag(C_noise, -l));
        poly_coeffs(M - l) = c_l;
    end
    r_all = roots(poly_coeffs);
    r_in = r_all(abs(r_all) <= 1 + 1e-7);
    if numel(r_in) < K_eff
        r_in = r_all;
    end
    [~, idx_r] = sort(abs(1 - abs(r_in)), 'ascend');
    r_sel = r_in(idx_r(1:K_eff));
    f_rootmusic_hz = sort(angle(r_sel).' * fs / (2 * pi));

    % 5. ESPRIT（算法3.11，PPT P137-P145；可选 alg311_fb 启用精确前后向平滑）
    % x(n) = [x(n),...,x(n-M+1)]^T, y(n) = x(n+1) = [x(n+1),...,x(n-M+2)]^T
    L_es = N - M;
    X_es = X(:, 1:L_es);
    Y_es = X(:, 2:L_es + 1);
    R_xx_fwd = (X_es * X_es') / L_es;
    R_xy_fwd = (X_es * Y_es') / L_es;
    R_xx_fwd = 0.5 * (R_xx_fwd + R_xx_fwd');
    Z_shift  = diag(ones(M - 1, 1), 1);

    % 仅在需要前后向平滑时计算精确 (R_xx_fb, R_xy_fb)
    if alg311_fb || fb_avg
        R_yy_fwd = (Y_es * Y_es') / L_es;
        R_xx_fb  = 0.5 * (R_xx_fwd + J * conj(R_yy_fwd) * J);
        R_xx_fb  = 0.5 * (R_xx_fb + R_xx_fb');
        R_xy_fb  = 0.5 * (R_xy_fwd + J * (R_xy_fwd.') * J);
    end

    if alg311_fb
        R_xx_alg = R_xx_fb;
        R_xy_alg = R_xy_fb;
    else
        R_xx_alg = R_xx_fwd;
        R_xy_alg = R_xy_fwd;
    end

    % 噪声方差估计 lambda_min（PPT 算法3.11 步骤2）
    eig_xx = sort(real(eig(R_xx_alg)), 'ascend');
    lambda_min = max(eig_xx(1), 0);

    % 构造去噪矩阵对 C_xx, C_xy（PPT 算法3.11 步骤3）
    C_xx = R_xx_alg - lambda_min * eye(M);
    C_xy = R_xy_alg - lambda_min * Z_shift;

    % 广义特征分解 C_xx * u = lambda * C_xy * u，最接近单位圆的 K 个特征值相位为频率估计
    geigs = eig(C_xx, C_xy);
    valid_mask = isfinite(geigs) & (abs(geigs) > 0.2) & (abs(geigs) < 5.0);
    geigs_v = geigs(valid_mask);

    if numel(geigs_v) >= K_eff
        [~, idx_g] = sort(abs(abs(geigs_v) - 1), 'ascend');
        lam_sel = geigs_v(idx_g(1:K_eff));
        f_esprit_hz = sort(angle(lam_sel).' * fs / (2 * pi));
        fallback_used = false;
    else
        % 极端低信噪比广义特征分解奇异时，回退至信号子空间旋转不变估计保证不中断
        Us1 = Us(1:M-1, :);
        Us2 = Us(2:M, :);
        Psi = Us1 \ Us2;
        lam_sel = eig(Psi);
        f_esprit_hz = sort(-angle(lam_sel).' * fs / (2 * pi));
        fallback_used = true;
    end

    % 6. 信号子空间投影广义铅笔 (Us'*C_xx_p*Us, Us'*C_xy_p*Us)
    %    当 fb_avg=true 时同步对 R_xx, R_xy 使用精确前后向对称平均（与 Us 同口径）
    if fb_avg
        eig_xx_p  = sort(real(eig(R_xx_fb)), 'ascend');
        lam_min_p = max(eig_xx_p(1), 0);
        C_xx_p = R_xx_fb - lam_min_p * eye(M);
        C_xy_p = R_xy_fb - lam_min_p * Z_shift;
    else
        eig_xx_p  = sort(real(eig(R_xx_fwd)), 'ascend');
        lam_min_p = max(eig_xx_p(1), 0);
        C_xx_p = R_xx_fwd - lam_min_p * eye(M);
        C_xy_p = R_xy_fwd - lam_min_p * Z_shift;
    end

    C_xx_proj = Us' * C_xx_p * Us;
    C_xy_proj = Us' * C_xy_p * Us;
    geigs_proj = eig(C_xx_proj, C_xy_proj);
    f_esprit_proj_hz = sort(angle(geigs_proj).' * fs / (2 * pi));

    out.f_hz = f_hz;
    out.P_music = P_music;
    out.f_music_hz = sort(f_music_hz);
    out.f_rootmusic_hz = f_rootmusic_hz;
    out.f_esprit_hz = f_esprit_hz;
    out.f_esprit_proj_hz = f_esprit_proj_hz;
    out.fallback_used = fallback_used;
    out.geigs_all = geigs;
    out.roots_all = r_all;
    out.R_hat = R_hat;
    out.eigvals = eigvals;
    out.fb_avg = fb_avg;
    out.alg311_fb = alg311_fb;
end

function f_peaks = extract_top_k_peaks(P, f_hz, K)
    P_prev = [P(end), P(1:end-1)];
    P_next = [P(2:end), P(1)];
    is_pk = (P > P_prev) & (P >= P_next);
    pk_idx = find(is_pk);
    if numel(pk_idx) < K
        [~, s_idx] = sort(P, 'descend');
        f_peaks = f_hz(s_idx(1:K));
        return;
    end
    [~, ord] = sort(P(pk_idx), 'descend');
    sel_idx = pk_idx(ord(1:K));
    f_peaks = f_hz(sel_idx);
end
