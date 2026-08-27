function response = solve_der_responses(x1, x2, params)
%SOLVE_DER_RESPONSES Solve regularized DER response problems in one QP.
%
%   x1 and x2 may be equal-sized arrays or scalars. A scalar input is
%   expanded to match the other input. response.y12 and response.y21 are
%   column vectors evaluated by YALMIP/Gurobi, not analytical clipping.

%% ---- Validate --------------------------------------------------------------
validateattributes(x1, {'numeric'}, ...
    {'real', 'nonempty', 'finite', '>=', 0, '<=', 1}, mfilename, 'x1');
validateattributes(x2, {'numeric'}, ...
    {'real', 'nonempty', 'finite', '>=', 0, '<=', 1}, mfilename, 'x2');
x1 = double(x1(:));
x2 = double(x2(:));
if isscalar(x1)
    x1 = repmat(x1, size(x2));
elseif isscalar(x2)
    x2 = repmat(x2, size(x1));
elseif numel(x1) ~= numel(x2)
    error('solve_der_responses:IncompatibleStrategySizes', ...
        'x1 has %d elements while x2 has %d elements.', numel(x1), numel(x2));
end

%% ---- Define model ----------------------------------------------------------
number_of_states = numel(x1);
y12 = sdpvar(number_of_states, 1);
y21 = sdpvar(number_of_states, 1);
delta12 = params.individual_increment(1) .* (1 - x2) - ...
    params.switching_cost(1) / params.contract_length(2);
delta21 = params.individual_increment(2) .* (1 - x1) - ...
    params.switching_cost(2) / params.contract_length(1);

constraints = [y12 >= 0, y12 <= 1, y21 >= 0, y21 <= 1];
regularization12 = params.epsilon / 2 .* ...
    (y12 .^ 2 + (1 - y12) .^ 2);
regularization21 = params.epsilon / 2 .* ...
    (y21 .^ 2 + (1 - y21) .^ 2);
objective = sum(regularization12 - delta12 .* y12) + ...
    sum(regularization21 - delta21 .* y21);

%% ---- Solve -----------------------------------------------------------------
diagnostics = optimize(constraints, objective, vpp_solver_options(params));
if diagnostics.problem ~= 0
    error('solve_der_responses:SolverFailure', ...
        'DER response solve failed (%d): %s', ...
        diagnostics.problem, diagnostics.info);
end

%% ---- Assemble output -------------------------------------------------------
response.y12 = snap_probability_boundaries(double(value(y12)));
response.y21 = snap_probability_boundaries(double(value(y21)));
response.solver_problem = double(diagnostics.problem);
response.solver_status = diagnostics.info;
end

function probability = snap_probability_boundaries(probability)
%SNAP_PROBABILITY_BOUNDARIES Remove roundoff at exact probability bounds.
tolerance = 1e-8;
probability(abs(probability) < tolerance) = 0;
probability(abs(probability - 1) < tolerance) = 1;
end
