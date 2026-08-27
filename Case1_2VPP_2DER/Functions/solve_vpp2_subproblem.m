function solution = solve_vpp2_subproblem(x1, params)
%SOLVE_VPP2_SUBPROBLEM Solve VPP 2's KKT-reformulated best response.
%
%   x1 is fixed. The returned solution contains x2, both DER responses,
%   VPP 2 payoff, and the YALMIP solver status.

%% ---- Validate --------------------------------------------------------------
validateattributes(x1, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 0, '<=', 1}, mfilename, 'x1');

%% ---- Define model ----------------------------------------------------------
x2 = sdpvar(1, 1);
y12 = sdpvar(1, 1);
y21 = sdpvar(1, 1);
mu_lower = sdpvar(2, 1);
mu_upper = sdpvar(2, 1);
lower_inactive = binvar(2, 1);
upper_inactive = binvar(2, 1);

delta12 = params.individual_increment(1) * (1 - x2) - ...
    params.switching_cost(1) / params.contract_length(2);
delta21 = params.individual_increment(2) * (1 - x1) - ...
    params.switching_cost(2) / params.contract_length(1);

constraints = [x2 >= 0, x2 <= 1];
constraints = [constraints, regularized_response_kkt( ...
    y12, delta12, mu_lower(1), mu_upper(1), ...
    lower_inactive(1), upper_inactive(1), params)];
constraints = [constraints, regularized_response_kkt( ...
    y21, delta21, mu_lower(2), mu_upper(2), ...
    lower_inactive(2), upper_inactive(2), params)];

objective = -params.joint_increment * x2 * y12 - params.gamma(2) * y21;

%% ---- Solve -----------------------------------------------------------------
diagnostics = optimize(constraints, objective, vpp_solver_options(params));
if diagnostics.problem ~= 0
    error('solve_vpp2_subproblem:SolverFailure', ...
        'VPP 2 solve failed (%d): %s', diagnostics.problem, diagnostics.info);
end

%% ---- Assemble output -------------------------------------------------------
solution.x2 = double(value(x2));
solution.y12 = double(value(y12));
solution.y21 = double(value(y21));
solution.payoff = double(-value(objective));
solution.solver_problem = double(diagnostics.problem);
solution.solver_status = diagnostics.info;
end
