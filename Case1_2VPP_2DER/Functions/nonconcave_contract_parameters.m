function params = nonconcave_contract_parameters()
%NONCONCAVE_CONTRACT_PARAMETERS Build the canonical two-VPP case parameters.
%
%   params.contract_length      - Contract lengths [L_1, L_2].
%   params.completed_duration   - Completed durations [l_1^t, l_2^t].
%   params.switching_cost       - Switching costs [C_1^t, C_2^t].
%   params.gamma                - Per-period switching-cost factors.
%   params.standalone_profit    - Stand-alone profits [nu(1), nu(2)].
%   params.individual_increment - Allocated increments [I_1, I_2].
%   params.joint_increment      - Joint cooperative profit increment.
%   params.epsilon              - DER response regularization parameter.
%   params.initial_strategy     - Initial [x_1, x_2] for iteration.
%   params.solver               - YALMIP/Gurobi configuration.
%
%   The returned structure is internally consistent. To change the case,
%   edit only the canonical data block below; transition points are derived.

%% ---- Define data -----------------------------------------------------------
contract_length = [2, 2];
completed_duration = [1, 1];
switching_cost = [80, 70];
gamma = [80, 70];
standalone_profit = [30, 20];
individual_increment = [50, 50];
joint_increment = 100;
epsilon = 0.1;
initial_strategy = [0.1, 0.1];
max_iterations = 50;
convergence_tolerance = 1e-8;
big_m_dual = 1e5;
objective_points = 2001;
solver_name = 'gurobi';
solver_verbose = 0;
solver_mip_gap = 1e-9;

%% ---- Validate --------------------------------------------------------------
validateattributes(contract_length, {'numeric'}, ...
    {'row', 'numel', 2, 'integer', 'positive'}, mfilename, 'contract_length');
validateattributes(completed_duration, {'numeric'}, ...
    {'row', 'numel', 2, 'integer', 'nonnegative'}, mfilename, 'completed_duration');
validateattributes(switching_cost, {'numeric'}, ...
    {'row', 'numel', 2, 'nonnegative', 'finite'}, mfilename, 'switching_cost');
validateattributes(gamma, {'numeric'}, ...
    {'row', 'numel', 2, 'nonnegative', 'finite'}, mfilename, 'gamma');
validateattributes(standalone_profit, {'numeric'}, ...
    {'row', 'numel', 2, 'finite'}, mfilename, 'standalone_profit');
validateattributes(individual_increment, {'numeric'}, ...
    {'row', 'numel', 2, 'positive', 'finite'}, mfilename, 'individual_increment');
validateattributes(joint_increment, {'numeric'}, ...
    {'scalar', 'nonnegative', 'finite'}, mfilename, 'joint_increment');
validateattributes(epsilon, {'numeric'}, ...
    {'scalar', 'positive', 'finite'}, mfilename, 'epsilon');
validateattributes(initial_strategy, {'numeric'}, ...
    {'row', 'numel', 2, '>=', 0, '<=', 1, 'finite'}, ...
    mfilename, 'initial_strategy');
validateattributes(max_iterations, {'numeric'}, ...
    {'scalar', 'integer', 'positive', 'finite'}, mfilename, 'max_iterations');
validateattributes(convergence_tolerance, {'numeric'}, ...
    {'scalar', 'positive', 'finite'}, mfilename, 'convergence_tolerance');
validateattributes(big_m_dual, {'numeric'}, ...
    {'scalar', 'positive', 'finite'}, mfilename, 'big_m_dual');
validateattributes(objective_points, {'numeric'}, ...
    {'scalar', 'integer', '>=', 3, 'finite'}, mfilename, 'objective_points');
if ~ischar(solver_name) || isempty(solver_name)
    error('nonconcave_contract_parameters:InvalidSolverName', ...
        'solver_name must be a nonempty character vector.');
end
validateattributes(solver_verbose, {'numeric'}, ...
    {'scalar', 'integer', '>=', 0, 'finite'}, mfilename, 'solver_verbose');
validateattributes(solver_mip_gap, {'numeric'}, ...
    {'scalar', 'positive', '<', 1, 'finite'}, mfilename, 'solver_mip_gap');

if any(completed_duration > contract_length)
    bad_index = find(completed_duration > contract_length, 1);
    error('nonconcave_contract_parameters:InvalidCompletedDuration', ...
        'completed_duration(%d)=%g exceeds contract_length(%d)=%g.', ...
        bad_index, completed_duration(bad_index), bad_index, ...
        contract_length(bad_index));
end

remaining_periods = contract_length - completed_duration;
implied_switching_cost = gamma .* remaining_periods;
if any(abs(switching_cost - implied_switching_cost) > 1e-12)
    bad_index = find(abs(switching_cost - implied_switching_cost) > 1e-12, 1);
    error('nonconcave_contract_parameters:InconsistentSwitchingCost', ...
        ['switching_cost(%d)=%g is inconsistent with gamma(%d)=%g and ' ...
         'remaining_periods(%d)=%g.'], ...
        bad_index, switching_cost(bad_index), bad_index, gamma(bad_index), ...
        bad_index, remaining_periods(bad_index));
end

%% ---- Derive / compute ------------------------------------------------------
% DER 1 switches to VPP 2; DER 2 switches to VPP 1.
der1_cost_per_candidate_period = switching_cost(1) / contract_length(2);
der2_cost_per_candidate_period = switching_cost(2) / contract_length(1);
der1_transition_center = 1 - ...
    der1_cost_per_candidate_period / individual_increment(1);
der2_transition_center = 1 - ...
    der2_cost_per_candidate_period / individual_increment(2);
der1_transition_left = der1_transition_center - ...
    epsilon / individual_increment(1);
der1_transition_right = der1_transition_center + ...
    epsilon / individual_increment(1);
der2_transition_left = der2_transition_center - ...
    epsilon / individual_increment(2);
der2_transition_right = der2_transition_center + ...
    epsilon / individual_increment(2);

%% ---- Assemble output -------------------------------------------------------
params.contract_length = double(contract_length);
params.completed_duration = double(completed_duration);
params.remaining_periods = double(remaining_periods);
params.switching_cost = double(switching_cost);
params.gamma = double(gamma);
params.standalone_profit = double(standalone_profit);
params.individual_increment = double(individual_increment);
params.joint_increment = double(joint_increment);
params.epsilon = double(epsilon);
params.initial_strategy = double(initial_strategy);
params.fixed_x2 = double(initial_strategy(2));
params.max_iterations = double(max_iterations);
params.convergence_tolerance = double(convergence_tolerance);
params.big_m_dual = double(big_m_dual);
params.objective_points = double(objective_points);
params.solver.name = solver_name;
params.solver.verbose = double(solver_verbose);
params.solver.mip_gap = double(solver_mip_gap);
params.der1_transition_center = double(der1_transition_center);
params.der1_transition_left = double(der1_transition_left);
params.der1_transition_right = double(der1_transition_right);
params.der2_transition_center = double(der2_transition_center);
params.der2_transition_left = double(der2_transition_left);
params.der2_transition_right = double(der2_transition_right);
% Backward-compatible names for the DER 2 response plotted against x_1.
params.transition_center = params.der2_transition_center;
params.transition_left = params.der2_transition_left;
params.transition_right = params.der2_transition_right;
end
