function result = run_vpp_iteration(params)
%RUN_VPP_ITERATION Run Gauss-Seidel alternating VPP best responses.
%
%   result.history    - Complete initial-state and sweep history table.
%   result.x1/x2      - Final profit-taking ratios.
%   result.y12/y21    - DER responses at the final strategy.
%   result.R1/R2      - VPP payoffs at the final strategy.
%   result.converged  - True only when the L2 strategy change meets tolerance.

%% ---- Define storage --------------------------------------------------------
row_capacity = params.max_iterations + 1;
iteration = nan(row_capacity, 1);
x1_history = nan(row_capacity, 1);
x2_history = nan(row_capacity, 1);
y12_history = nan(row_capacity, 1);
y21_history = nan(row_capacity, 1);
R1_history = nan(row_capacity, 1);
R2_history = nan(row_capacity, 1);
step_norm = nan(row_capacity, 1);
solver_problem = nan(row_capacity, 1);
solver_status = strings(row_capacity, 1);
converged = false(row_capacity, 1);

%% ---- Evaluate initial state ------------------------------------------------
x1 = params.initial_strategy(1);
x2 = params.initial_strategy(2);
initial_response = solve_der_responses(x1, x2, params);
iteration(1) = 0;
x1_history(1) = x1;
x2_history(1) = x2;
y12_history(1) = initial_response.y12;
y21_history(1) = initial_response.y21;
R1_history(1) = params.joint_increment * x1 * initial_response.y21 + ...
    params.gamma(1) * initial_response.y12;
R2_history(1) = params.joint_increment * x2 * initial_response.y12 + ...
    params.gamma(2) * initial_response.y21;
solver_problem(1) = initial_response.solver_problem;
solver_status(1) = "Initial DER response: " + string(initial_response.solver_status);
last_row = 1;

%% ---- Iterate ---------------------------------------------------------------
for sweep = 1:params.max_iterations
    previous_strategy = [x1, x2];

    solution1 = solve_vpp1_subproblem(x2, params);
    x1 = solution1.x1;
    solution2 = solve_vpp2_subproblem(x1, params);
    x2 = solution2.x2;

    last_row = sweep + 1;
    iteration(last_row) = sweep;
    x1_history(last_row) = x1;
    x2_history(last_row) = x2;
    y12_history(last_row) = solution2.y12;
    y21_history(last_row) = solution2.y21;
    R1_history(last_row) = params.joint_increment * x1 * solution2.y21 + ...
        params.gamma(1) * solution2.y12;
    R2_history(last_row) = solution2.payoff;
    step_norm(last_row) = norm([x1, x2] - previous_strategy, 2);
    solver_problem(last_row) = max( ...
        solution1.solver_problem, solution2.solver_problem);
    solver_status(last_row) = "VPP1: " + string(solution1.solver_status) + ...
        " | VPP2: " + string(solution2.solver_status);
    converged(last_row) = step_norm(last_row) <= params.convergence_tolerance;
    if converged(last_row)
        break;
    end
end

%% ---- Assemble output -------------------------------------------------------
rows = 1:last_row;
history = table( ...
    iteration(rows), ...
    x1_history(rows), ...
    x2_history(rows), ...
    y12_history(rows), ...
    y21_history(rows), ...
    R1_history(rows), ...
    R2_history(rows), ...
    step_norm(rows), ...
    solver_problem(rows), ...
    solver_status(rows), ...
    converged(rows), ...
    'VariableNames', {'iteration', 'x1', 'x2', 'y12', 'y21', 'R1', 'R2', ...
    'step_norm', 'solver_problem', 'solver_status', 'converged'});

result.history = history;
result.x1 = x1_history(last_row);
result.x2 = x2_history(last_row);
result.y12 = y12_history(last_row);
result.y21 = y21_history(last_row);
result.R1 = R1_history(last_row);
result.R2 = R2_history(last_row);
result.converged = converged(last_row);
result.sweeps = iteration(last_row);

if ~result.converged
    warning('run_vpp_iteration:NotConverged', ...
        ['Iteration did not converge within %d sweeps; the final state ', ...
        'will be returned with step norm %.3g.'], ...
        params.max_iterations, step_norm(last_row));
end
end
