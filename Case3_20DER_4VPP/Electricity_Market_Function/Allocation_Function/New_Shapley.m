function phi = New_Shapley(M)
%SHAPLEY_FULL_MATRIX Shapley values from a FULL coalition-value matrix.
%
% M: [2^n x (n+1)]
%   - M(:,1:n) : 0/1 coalition indicator
%   - M(:,n+1) : coalition value v(S)
%
% phi: [n x 1] Shapley values

    [m, p] = size(M);
    n = p - 1;

    if n <= 0
        error('M must have at least 2 columns: n indicator cols + 1 value col.');
    end
    if m ~= 2^n
        error('You said M is complete. Expected %d rows but got %d.', 2^n, m);
    end

    A = M(:, 1:n);
    v = M(:, n+1);

    % Validate 0/1
    if any(A(:) ~= 0 & A(:) ~= 1)
        error('Coalition indicator entries must be 0/1.');
    end

    % ---- Build vVec in canonical coalition-index order (bitmask order) ----
    % idx = 1 + sum_{j=1..n} A(:,j) * 2^(j-1)
    pow2 = 2.^(0:n-1);
    idx = 1 + A * pow2(:);

    N = 2^n;
    vVec = zeros(N, 1);
    vVec(idx) = v;  % since complete, this fills all exactly once

    % ---- Coalition sizes |S| for each bitmask 0..2^n-1 ----
    base = uint64(0:N-1)';     % bitmask list
    sizeVec = zeros(N, 1);     % double
    for j = 1:n
        sizeVec = sizeVec + double(bitget(base, j));  % <- explicit double
    end

    % ---- Shapley weights by coalition size k = 0..n-1 (excluding player i) ----
    % w(k) = k! * (n-k-1)! / n!
    k = (0:n-1)';  % sizes for S not containing i
    logw = gammaln(k+1) + gammaln(n-k) - gammaln(n+1); % gammaln(n-k) = (n-k-1)!
    wByK = exp(logw);  % [n x 1]

    % ---- Compute Shapley values ----
    phi = zeros(n, 1);

    for i = 1:n
        bit = bitshift(uint64(1), i-1);

        maskNoI = bitand(base, bit) == 0;     % S not containing i
        S0 = base(maskNoI);
        S1 = bitor(S0, bit);

        idx0 = double(S0) + 1;
        idx1 = double(S1) + 1;

        kS = sizeVec(idx0);              % |S|
        wS = wByK(kS + 1);               % weight
        dV = vVec(idx1) - vVec(idx0);    % marginal contribution

        phi(i) = sum(wS .* dV);
    end
end
