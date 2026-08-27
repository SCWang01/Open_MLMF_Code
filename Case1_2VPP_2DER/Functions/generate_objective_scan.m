function objective_scan = generate_objective_scan(params, fixed_x2)
%GENERATE_OBJECTIVE_SCAN Generate the VPP 1 slice with optimized DER responses.
%
%   Every response in the returned table is solved through the same
%   regularized follower problem used by the iterative leader subproblems.

%% ---- Validate --------------------------------------------------------------
validateattributes(fixed_x2, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 0, '<=', 1}, mfilename, 'fixed_x2');

%% ---- Solve -----------------------------------------------------------------
x1 = linspace(0, 1, params.objective_points).';
x2 = repmat(double(fixed_x2), size(x1));
response = solve_der_responses(x1, x2, params);
R1 = params.joint_increment .* x1 .* response.y21 + ...
    params.gamma(1) .* response.y12;

%% ---- Assemble output -------------------------------------------------------
fixed_x2_column = x2;
y12 = response.y12;
y21 = response.y21;
objective_scan = table(x1, fixed_x2_column, y12, y21, R1, ...
    'VariableNames', {'x1', 'fixed_x2', 'y12', 'y21', 'R1'});
end
