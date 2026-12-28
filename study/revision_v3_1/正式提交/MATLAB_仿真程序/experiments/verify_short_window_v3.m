function out = verify_short_window_v3(sw_mat_path, out_dir)
% VERIFY_SHORT_WINDOW_V3 独立跨语言短窗 500 帧逐帧复核（v3 独立可移植版）
% 读取 input_data/short_window.mat，验证精确 385/500、157/500、481/500、360/500，
% 并以科学计数法完整报告最大/均值/中位浮点频差（不四舍五入为 0 Hz）。

    exp_dir  = fileparts(mfilename('fullpath'));
    pkg_root = fileparts(exp_dir);

    if nargin < 1 || isempty(sw_mat_path)
        sw_mat_path = fullfile(pkg_root, 'input_data', 'short_window.mat');
    end
    if nargin < 2 || isempty(out_dir)
        out_dir = fullfile(pkg_root, 'results');
    end
    if ~exist(out_dir, 'dir'), mkdir(out_dir); end

    d = load(sw_mat_path);
    T = size(d.samples, 2);
    n = size(d.samples, 3);
    assert(n == 64);

    K = 4; fs = 1000;
    P = perms(1:K);
    truth = [40, 180, 191, -100];

    summary = zeros(2, 6); % [snr, ok, tight, max_dev, mean_dev, median_dev]
    all_deviations = zeros(2, T, K);

    for s = 1:2
        freq = zeros(T, K);
        for t = 1:T
            z = reshape(d.samples(s, t, :), [], 1);
            freq(t, :) = fit_lines(z, K, fs);
        end
        err = zeros(T, K);
        deviations = zeros(T, K);
        for t = 1:T
            f = freq(t, :);
            delta = abs(mod(bsxfun(@minus, f(P), truth) + fs/2, fs) - fs/2);
            [~, j] = min(sum(delta.^2, 2));
            err(t, :) = delta(j, :);
            q = reshape(d.py_freq(s, t, 1:K), 1, []);
            deviations(t, :) = abs(mod(sort(q) - sort(f) + fs/2, fs) - fs/2);
        end
        all_deviations(s, :, :) = deviations;
        ok    = all(err(:, 2:3) < 5.5, 2);
        tight = all(err(:, 2:3) < 2.0, 2);

        max_dev  = max(deviations(:));
        mean_dev = mean(deviations(:));
        med_dev  = median(deviations(:));
        assert(max_dev < 1e-5, sprintf('跨语言最大频差 %.6e Hz 超出 1e-5 Hz 阈值', max_dev));

        summary(s, :) = [double(d.snr(s)), sum(ok), sum(tight), max_dev, mean_dev, med_dev];
        fprintf('SNR %2d dB | resolved %d/%d | within 2 Hz %d/%d | max_diff = %.6e Hz | mean_diff = %.6e Hz | med_diff = %.6e Hz\n', ...
            d.snr(s), sum(ok), T, sum(tight), T, max_dev, mean_dev, med_dev);
    end

    if T == 500
        assert(isequal(summary(:, 2:3), [385, 157; 481, 360]), ...
            '短窗计数未匹配预期 [385, 157; 481, 360]');
    end

    out.summary             = summary;
    out.all_deviations      = all_deviations;
    out.max_diff_overall_hz = max(summary(:, 4));
    save(fullfile(out_dir, 'verify_short_window_v3.mat'), '-struct', 'out');
end

function f = fit_lines(z, K, fs)
    n = length(z); m = 4096;
    axisf = [0:m/2-1, -m/2:-1].' * (fs / m);
    t = ((0:n-1).' - (n - 1) / 2) / fs;
    f = zeros(1, 0); r = z;
    for k = 1:K
        q = abs(fft(r, m));
        for j = 1:k-1
            q(abs(mod(axisf - f(j) + fs/2, fs) - fs/2) < 0.2 * fs / n) = 0;
        end
        [~, i] = max(q);
        f = [f, axisf(i)]; %#ok<AGROW>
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
end
