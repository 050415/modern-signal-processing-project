function out = spec_mvdr_apes(x, M, fs, nfft, fb_avg)
% SPEC_MVDR_APES 第3章 3.4节 MVDR（算法3.6）与 3.5节 APES（算法3.7）纯手写实现（v3 修正版）
% 严格遵循PPT P98 与 P108-P114 公式，并在 fb_avg=true 时实现精确 [12] Li & Stoica (1996) 秩-2 FB-APES：
%   - fb_avg = false（严格对应讲义算法3.6 / 3.7）:
%       Q_f(w) = R_f - g_f(w) g_f(w)^H >= 0（秩-1 Sherman-Morrison 精确求解）
%   - fb_avg = true（精确 [12] Li & Stoica 1996 秩-2 FB-APES）:
%       X_b(:, l) = J * conj(X_f(:, L - 1 - l))  (即 conj(flipud(fliplr(X_f))))
%       R_fb = 0.5 * (R_f + R_b) = 0.5 * (R_f + J * conj(R_f) * J)
%       Q_fb(w) = R_fb - 0.5 * (g_f(w) g_f(w)^H + g_b(w) g_b(w)^H) >= 0（保证半正定！）
%       采用精确 2x2 Woodbury 恒等式求解 Q_fb(w)^-1，且全程用直接线性求解 `\` 替代 `inv()`。
% 输出 out 包含:
%   f_hz, P_mvdr, alpha_mvdr, amp_mvdr, alpha_apes, amp_apes, R_hat, n_clamped

    if nargin < 5 || isempty(fb_avg), fb_avg = false; end

    x = x(:).';
    N = numel(x);
    L = N - M + 1;
    if L < 2
        error('观测长度 N=%d 太短，不足以构造 M=%d 维样本矩阵。', N, M);
    end

    % 1. 构造前向观测矩阵 X_f (M x L)
    X_f = zeros(M, L);
    for l = 1:L
        n_idx = M + l - 1; % 对应 0-based 的 n = M-1 .. N-1
        X_f(:, l) = x(n_idx : -1 : n_idx - M + 1).';
    end

    R_f = (X_f * X_f') / L;
    R_f = 0.5 * (R_f + R_f');

    if fb_avg
        % 构造后向观测矩阵 X_b (M x L)：翻转行并翻转列后取共轭
        % 满足 R_b = (X_b*X_b')/L = J*conj(R_f)*J，且对纯正弦 a(w0) 与 e^{+jw0*l} 同向对齐
        X_b = conj(flipud(fliplr(X_f)));
        R_b = (X_b * X_b') / L;
        R_hat = 0.5 * (R_f + R_b);
        R_hat = 0.5 * (R_hat + R_hat');
    else
        R_hat = R_f;
    end

    % 微弱对角保护防止数值奇异，使用直接线性求解 `\` 替代显式 inv()
    reg = 1e-10 * real(trace(R_hat)) / M;
    if reg == 0
        reg = 1e-12;
    end
    R_reg = R_hat + reg * eye(M);
    R_reg = 0.5 * (R_reg + R_reg');

    % 2. 构造频率轴与导向向量矩阵
    f_hz = (-nfft/2 : nfft/2 - 1) * (fs / nfft);
    omega = 2 * pi * f_hz / fs; % [-pi, pi)
    m_vec = (0:(M - 1)).';
    A = exp(-1j * (m_vec * omega)); % M x nfft

    % 3. MVDR 功率谱（算法3.6）与 Capon 复幅度估计
    RinvA = R_reg \ A; % M x nfft
    aRinvA = real(sum(conj(A) .* RinvA, 1));
    P_mvdr = 1 ./ max(aRinvA, 1e-15);

    % 4. 用 FFT 高效精确计算前向 g_f(w) = (1/L) * sum_{n=M-1}^{N-1} x_f(n) e^{-jwn}
    Gf_raw = fftshift(fft(X_f, nfft, 2), 2) / L;
    phase_shift = exp(-1j * omega * (M - 1));
    G_f = Gf_raw .* phase_shift; % M x nfft

    RinvGf = R_reg \ G_f;                    % M x nfft
    aRinvGf = sum(conj(A) .* RinvGf, 1);     % 1 x nfft

    % MVDR (Capon) 复幅度估计
    alpha_mvdr = aRinvGf ./ max(aRinvA, 1e-15);
    amp_mvdr = abs(alpha_mvdr);

    % 5. APES 复幅度估计
    if ~fb_avg
        % ---- 严格讲义算法 3.7（前向秩-1 Sherman-Morrison 恒等式） ----
        gfRinvGf = real(sum(conj(G_f) .* RinvGf, 1)); % 1 x nfft
        raw_one_minus = 1 - gfRinvGf;
        n_clamped = sum(raw_one_minus < 1e-12);
        one_minus = max(raw_one_minus, 1e-12);

        num_apes = aRinvGf ./ one_minus;
        den_apes = aRinvA + (abs(aRinvGf).^2) ./ one_minus;
        alpha_apes = num_apes ./ max(den_apes, 1e-15);
    else
        % ---- 精确 Li & Stoica (1996) 秩-2 FB-APES（2x2 Woodbury 恒等式） ----
        % 后向 g_b(w) = (1/L) * sum_{l=0}^{L-1} X_b(:, l) e^{-jwl}
        G_b = fftshift(fft(X_b, nfft, 2), 2) / L; % M x nfft
        RinvGb = R_reg \ G_b;                     % M x nfft

        % 令 G2 = [g_f, g_b] / sqrt(2), U = R_reg \ G2 = [RinvGf, RinvGb] / sqrt(2)
        % S2 = I_2 - G2^H * U 为 2x2 Hermitian 正定矩阵
        gfRinvGf = real(sum(conj(G_f) .* RinvGf, 1)); % 1 x nfft
        gbRinvGb = real(sum(conj(G_b) .* RinvGb, 1)); % 1 x nfft
        gfRinvGb = sum(conj(G_f) .* RinvGb, 1);       % 1 x nfft
        aRinvGb  = sum(conj(A)   .* RinvGb, 1);       % 1 x nfft

        s11 = 1 - 0.5 * gfRinvGf;
        s22 = 1 - 0.5 * gbRinvGb;
        s12 = -0.5 * gfRinvGb;
        % 2x2 Hermitian 矩阵最小特征值解析式
        half_tr   = 0.5 * (s11 + s22);
        half_diff = 0.5 * (s11 - s22);
        rad       = sqrt(half_diff.^2 + abs(s12).^2);
        lam_min   = half_tr - rad;

        clamp_mask = (lam_min < 1e-12);
        n_clamped = sum(clamp_mask);

        % U^H * a = [conj(aRinvGf); conj(aRinvGb)] / sqrt(2)
        % U^H * g_f = [gfRinvGf; conj(gfRinvGb)] / sqrt(2)
        ua1 = conj(aRinvGf) / sqrt(2);
        ua2 = conj(aRinvGb) / sqrt(2);
        ug1 = gfRinvGf / sqrt(2);
        ug2 = conj(gfRinvGb) / sqrt(2);

        % 解析 2x2 逆: S2^-1 = (1/det) * [s22, -s12; -conj(s12), s11]
        detS = s11 .* s22 - abs(s12).^2;
        inv11 =  s22 ./ detS;
        inv22 =  s11 ./ detS;
        inv12 = -s12 ./ detS;
        inv21 = -conj(s12) ./ detS;

        % 对极少数触底点按特征值下限 1e-12 精确修正 S2^-1
        if n_clamped > 0
            bad_idx = find(clamp_mask);
            for ii = 1:numel(bad_idx)
                k = bad_idx(ii);
                S2k = [s11(k), s12(k); conj(s12(k)), s22(k)];
                [Vk, Dk] = eig(0.5 * (S2k + S2k'));
                dk = max(real(diag(Dk)), 1e-12);
                S2inv_k = Vk * diag(1 ./ dk) * Vk';
                inv11(k) = real(S2inv_k(1, 1));
                inv22(k) = real(S2inv_k(2, 2));
                inv12(k) = S2inv_k(1, 2);
                inv21(k) = S2inv_k(2, 1);
            end
        end

        % S2^-1 * (U^H * a) 与 S2^-1 * (U^H * g_f)
        va1 = inv11 .* ua1 + inv12 .* ua2;
        va2 = inv21 .* ua1 + inv22 .* ua2;
        vg1 = inv11 .* ug1 + inv12 .* ug2;
        vg2 = inv21 .* ug1 + inv22 .* ug2;

        % a^H Q_fb^-1 a = a^H R^-1 a + (U^H a)^H S2^-1 (U^H a)
        % a^H Q_fb^-1 g_f = a^H R^-1 g_f + (U^H a)^H S2^-1 (U^H g_f)
        aQinvA  = aRinvA  + real(conj(ua1) .* va1 + conj(ua2) .* va2);
        aQinvGf = aRinvGf + (conj(ua1) .* vg1 + conj(ua2) .* vg2);

        alpha_apes = aQinvGf ./ max(aQinvA, 1e-15);
    end

    amp_apes = abs(alpha_apes);

    out.f_hz = f_hz;
    out.P_mvdr = P_mvdr;
    out.alpha_mvdr = alpha_mvdr;
    out.amp_mvdr = amp_mvdr;
    out.alpha_apes = alpha_apes;
    out.amp_apes = amp_apes;
    out.R_hat = R_hat;
    out.n_clamped = n_clamped;
end
