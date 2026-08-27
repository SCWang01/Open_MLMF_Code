function solution = Sub_Agent( ...
        agentIndex, xOther, xPrevious, epis, parameter)
%SUB_AGENT Solve one VPP best response for arbitrary DER and VPP counts.
%
%   solution = Sub_Agent(agentIndex, xOther, xPrevious, epis, parameter)
%   solves the active VPP's continuous-affiliation MPEC with YALMIP and
%   Gurobi. The DER and VPP counts are inferred from parameter.FV.
%
%   xOther may contain either all V current decisions or the V-1 rival
%   decisions in VPP-index order. For V=2, the latter is the legacy scalar
%   input. The active entry of a length-V input is ignored and replaced by
%   the optimization variable.
%
%   Required parameter fields and dimensions are:
%     FV, CV       - D-by-V DER offer coefficients and switching deductions.
%     IV           - V-element current-coalition profit vector.
%     Sc, Switching - V-by-D signed contribution and compensation matrices.
%
%   Optional fields are:
%     Membership   - D-by-V one-hot initial-affiliation matrix. If omitted,
%                    it is inferred from Switching.' > 0; ambiguous rows
%                    are rejected.
%     SolverOptions - Scalar struct overriding documented solver defaults;
%                    see validateSolverOptions below for supported fields.
%
%   Principal solution fields are:
%     x, x_all      - Active and complete VPP decision vectors.
%     y             - D-by-V continuous DER affiliation matrix.
%     lambda, mu    - Simplex equality and nonnegativity KKT multipliers.
%     change        - D-by-V changes relative to initial affiliation.
%     obj            - Active VPP payoff.
%     residuals      - Simplex, stationarity, and complementarity checks.
%
%   Each row of solution.y lies on the unit simplex. The function performs
%   one primary solve only; xPrevious is used to report adjustment, not to
%   select among multiple optimal responses.

%% ---- Define defaults -------------------------------------------------------
requiredFields = {'FV', 'CV', 'IV', 'Sc', 'Switching'};
solverDefaults = struct( ...
    'TimeLimit', 600, ...
    'MIPGap', 1e-4, ...
    'MIPGapAbs', 1e-8, ...
    'FeasibilityTol', 1e-7, ...
    'OptimalityTol', 1e-7, ...
    'NumericFocus', 1, ...
    'Verbose', 0, ...
    'Debug', false, ...
    'SaveSolverInput', false, ...
    'SaveSolverOutput', false, ...
    'AcceptFeasible', false, ...
    'FeasibilityCheckTolerance', 1e-5);

%% ---- Validate and normalize inputs ----------------------------------------
if ~(isstruct(parameter) && isscalar(parameter))
    error('Sub_Agent:InvalidParameter', ...
        'parameter must be a scalar struct.');
end
missingFields = requiredFields(~isfield(parameter, requiredFields));
if ~isempty(missingFields)
    error('Sub_Agent:MissingParameterField', ...
        'parameter is missing required field(s): %s.', ...
        strjoin(missingFields, ', '));
end

FV = validateFiniteMatrix(parameter.FV, 'parameter.FV');
[derCount, vppCount] = size(FV);
if derCount < 1 || vppCount < 1
    error('Sub_Agent:EmptyMarket', ...
        'parameter.FV must define at least one DER and one VPP.');
end

CV = validateSizedMatrix(parameter.CV, [derCount, vppCount], ...
    'parameter.CV');
Sc = validateSizedMatrix(parameter.Sc, [vppCount, derCount], ...
    'parameter.Sc');
Switching = validateSizedMatrix(parameter.Switching, ...
    [vppCount, derCount], 'parameter.Switching');
if any(Switching(:) < 0)
    error('Sub_Agent:NegativeSwitchingCompensation', ...
        'parameter.Switching must contain nonnegative values.');
end

IV = parameter.IV;
if ~(isnumeric(IV) && isreal(IV) && isvector(IV) && ...
        numel(IV) == vppCount && all(isfinite(IV)))
    error('Sub_Agent:InvalidParameterSize', ...
        'parameter.IV must be a finite real vector with %d elements.', ...
        vppCount);
end
IV = double(IV(:).');

validateattributes(agentIndex, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', '>=', 1, '<=', vppCount}, ...
    mfilename, 'agentIndex');
validateattributes(xPrevious, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 0, '<=', 1}, ...
    mfilename, 'xPrevious');
validateattributes(epis, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'nonnegative'}, mfilename, 'epis');

agentIndex = double(agentIndex);
xPrevious = double(xPrevious);
epis = double(epis);
xInput = validateDecisionInput(xOther, vppCount);
membership = resolveMembership(parameter, Switching, derCount, vppCount);
solverConfig = validateSolverOptions(parameter, solverDefaults);

%% ---- Build and solve the best-response model ------------------------------
xOwn = sdpvar(1, 1);
y = sdpvar(derCount, vppCount, 'full');
lambda = sdpvar(derCount, 1);
mu = sdpvar(derCount, vppCount, 'full');

xAll = assembleDecisionVector(xOwn, xInput, agentIndex, vppCount);
xByDer = repmat(xAll.', derCount, 1);
offer = (1 - xByDer) .* FV - CV;

% The regularizer epis/2*||y(d,:)||^2 has gradient epis*y(d,:).
% With two VPPs and y(d,:)=[1-t,t], its reduced derivative is
% epis*(2*t-1), matching the reference model's switching variable.
stationarity = epis .* y - offer + repmat(lambda, 1, vppCount) - mu;
constraints = [ ...
    xOwn >= 0, ...
    xOwn <= 1, ...
    y >= 0, ...
    sum(y, 2) == 1, ...
    mu >= 0, ...
    stationarity == 0, ...
    mu .* y == 0];

change = (1 - membership) .* y + membership .* (1 - y);
activeChange = change(:, agentIndex);
payoff = xOwn .* (IV(agentIndex) + Sc(agentIndex, :) * activeChange) + ...
    Switching(agentIndex, :) * activeChange;

solverOptions = buildYalmipOptions(solverConfig);
solveTimer = tic;
diagnostics = optimize(constraints, -payoff, solverOptions);
solveTime = toc(solveTimer);
assertOptimizationStatus(diagnostics, solverConfig.AcceptFeasible);

%% ---- Validate the returned point ------------------------------------------
xValue = value(xOwn);
xAllValue = value(xAll);
yValue = value(y);
lambdaValue = value(lambda);
muValue = value(mu);
objectiveValue = value(payoff);

returnedValues = [xValue; xAllValue(:); yValue(:); lambdaValue(:); ...
    muValue(:); objectiveValue];
if any(~isfinite(returnedValues)) || ~isreal(returnedValues)
    error('Sub_Agent:NoFeasibleSolution', ...
        ['The solver did not return a finite real primal-dual point ', ...
         '(problem %d: %s).'], diagnostics.problem, diagnostics.info);
end

offerValue = (1 - repmat(xAllValue(:).', derCount, 1)) .* FV - CV;
stationarityValue = epis .* yValue - offerValue + ...
    repmat(lambdaValue, 1, vppCount) - muValue;
changeValue = (1 - membership) .* yValue + membership .* (1 - yValue);
residuals = calculateResiduals( ...
    xValue, yValue, muValue, stationarityValue);

if residuals.max_constraint > solverConfig.FeasibilityCheckTolerance
    error('Sub_Agent:InvalidReturnedSolution', ...
        ['The returned point has maximum KKT residual %.3e, exceeding ', ...
         'FeasibilityCheckTolerance %.3e.'], ...
        residuals.max_constraint, ...
        solverConfig.FeasibilityCheckTolerance);
end

%% ---- Assemble output -------------------------------------------------------
rivalIndices = [1:agentIndex - 1, agentIndex + 1:vppCount];
solution = struct();
solution.agent_index = agentIndex;
solution.x = xValue;
solution.x_all = xAllValue(:);
solution.x_other = xAllValue(rivalIndices);
solution.x_previous = xPrevious;
solution.adjustment = abs(xValue - xPrevious);
solution.obj = objectiveValue;
solution.primary_obj = objectiveValue;
solution.objective_loss = 0;
solution.y = yValue;
solution.y_affiliation = yValue;
solution.y_active = yValue(:, agentIndex);
solution.change = changeValue;
solution.y_leave = changeValue(:, agentIndex);
solution.lambda = lambdaValue;
solution.mu = muValue;
solution.offer = offerValue;
solution.stationarity = stationarityValue;
solution.initial_membership = membership;
solution.residuals = residuals;
solution.primary_problem = diagnostics.problem;
solution.solver_info = diagnostics.info;
solution.solve_time = solveTime;
solution.is_certified_optimal = diagnostics.problem == 0;
solution.accepted_feasible_incumbent = ...
    diagnostics.problem ~= 0 && solverConfig.AcceptFeasible;
solution.tie_break_performed = false;
solution.extra_solve_count = 0;
solution.(sprintf('x_%d', agentIndex)) = xValue;
end

function matrix = validateFiniteMatrix(value, argumentName)
%VALIDATEFINITEMATRIX Validate and normalize a real numeric matrix.
if ~(isnumeric(value) && ismatrix(value) && isreal(value) && ...
        all(isfinite(value), 'all'))
    error('Sub_Agent:InvalidParameterValue', ...
        '%s must be a finite real numeric matrix.', argumentName);
end
matrix = double(value);
end

function matrix = validateSizedMatrix(value, expectedSize, argumentName)
%VALIDATESIZEDMATRIX Validate a matrix against a dimension-derived size.
matrix = validateFiniteMatrix(value, argumentName);
if ~isequal(size(matrix), expectedSize)
    error('Sub_Agent:InvalidParameterSize', ...
        '%s must have size %d-by-%d; found %d-by-%d.', ...
        argumentName, expectedSize(1), expectedSize(2), ...
        size(matrix, 1), size(matrix, 2));
end
end

function xInput = validateDecisionInput(xOther, vppCount)
%VALIDATEDECISIONINPUT Normalize a full or rivals-only decision vector.
isEmptySingleVppInput = vppCount == 1 && isnumeric(xOther) && isempty(xOther);
if ~(isEmptySingleVppInput || ...
        (isnumeric(xOther) && isreal(xOther) && isvector(xOther) && ...
        all(isfinite(xOther))))
    error('Sub_Agent:InvalidDecisionInput', ...
        'xOther must be a finite real numeric vector.');
end
xInput = double(xOther(:));
validCounts = unique([vppCount - 1, vppCount]);
if ~ismember(numel(xInput), validCounts)
    error('Sub_Agent:InvalidDecisionCount', ...
        ['xOther must contain either V-1 (%d) rival decisions or all V ', ...
         '(%d) decisions; found %d.'], ...
        vppCount - 1, vppCount, numel(xInput));
end
if any(xInput < 0 | xInput > 1)
    error('Sub_Agent:DecisionOutOfRange', ...
        'Every xOther decision must lie in [0, 1].');
end
end

function membership = resolveMembership( ...
        parameter, Switching, derCount, vppCount)
%RESOLVEMEMBERSHIP Read an explicit one-hot map or infer it safely.
if isfield(parameter, 'Membership') && ~isempty(parameter.Membership)
    membership = parameter.Membership;
    if islogical(membership)
        membership = double(membership);
    end
    membership = validateSizedMatrix( ...
        membership, [derCount, vppCount], 'parameter.Membership');
    if any(~ismember(membership(:), [0, 1]))
        error('Sub_Agent:InvalidMembership', ...
            'parameter.Membership must contain only numeric 0 or 1.');
    end
else
    membership = double(Switching.' > 0);
end

membershipCount = sum(membership, 2);
invalidRows = find(membershipCount ~= 1);
if ~isempty(invalidRows)
    error('Sub_Agent:AmbiguousMembership', ...
        ['Each DER must have exactly one initial VPP. Supply a one-hot ', ...
         'parameter.Membership; invalid DER row(s): %s.'], ...
        mat2str(invalidRows(:).'));
end
end

function config = validateSolverOptions(parameter, defaults)
%VALIDATESOLVEROPTIONS Merge supported user overrides into safe defaults.
config = defaults;
if ~isfield(parameter, 'SolverOptions') || isempty(parameter.SolverOptions)
    return
end
overrides = parameter.SolverOptions;
if ~(isstruct(overrides) && isscalar(overrides))
    error('Sub_Agent:InvalidSolverOptions', ...
        'parameter.SolverOptions must be a scalar struct.');
end

supportedFields = fieldnames(defaults);
providedFields = fieldnames(overrides);
unsupportedFields = setdiff(providedFields, supportedFields, 'stable');
if ~isempty(unsupportedFields)
    error('Sub_Agent:UnsupportedSolverOption', ...
        'Unsupported SolverOptions field(s): %s.', ...
        strjoin(unsupportedFields, ', '));
end
for index = 1:numel(providedFields)
    fieldName = providedFields{index};
    config.(fieldName) = overrides.(fieldName);
end

validatePositiveScalar(config.TimeLimit, 'SolverOptions.TimeLimit');
validateNonnegativeScalar(config.MIPGap, 'SolverOptions.MIPGap');
validateNonnegativeScalar(config.MIPGapAbs, 'SolverOptions.MIPGapAbs');
validatePositiveScalar(config.FeasibilityTol, ...
    'SolverOptions.FeasibilityTol');
validatePositiveScalar(config.OptimalityTol, ...
    'SolverOptions.OptimalityTol');
validateIntegerInRange(config.NumericFocus, 0, 3, ...
    'SolverOptions.NumericFocus');
validateIntegerInRange(config.Verbose, 0, 2, ...
    'SolverOptions.Verbose');
config.Debug = validateLogicalScalar(config.Debug, 'SolverOptions.Debug');
config.SaveSolverInput = validateLogicalScalar( ...
    config.SaveSolverInput, 'SolverOptions.SaveSolverInput');
config.SaveSolverOutput = validateLogicalScalar( ...
    config.SaveSolverOutput, 'SolverOptions.SaveSolverOutput');
config.AcceptFeasible = validateLogicalScalar( ...
    config.AcceptFeasible, 'SolverOptions.AcceptFeasible');
validatePositiveScalar(config.FeasibilityCheckTolerance, ...
    'SolverOptions.FeasibilityCheckTolerance');
end

function validatePositiveScalar(value, argumentName)
if ~(isnumeric(value) && isscalar(value) && isreal(value) && ...
        isfinite(value) && value > 0)
    error('Sub_Agent:InvalidSolverOptionValue', ...
        '%s must be a finite positive scalar.', argumentName);
end
end

function validateNonnegativeScalar(value, argumentName)
if ~(isnumeric(value) && isscalar(value) && isreal(value) && ...
        isfinite(value) && value >= 0)
    error('Sub_Agent:InvalidSolverOptionValue', ...
        '%s must be a finite nonnegative scalar.', argumentName);
end
end

function validateIntegerInRange(value, lowerBound, upperBound, argumentName)
if ~(isnumeric(value) && isscalar(value) && isreal(value) && ...
        isfinite(value) && value == fix(value) && ...
        value >= lowerBound && value <= upperBound)
    error('Sub_Agent:InvalidSolverOptionValue', ...
        '%s must be an integer in [%d, %d].', ...
        argumentName, lowerBound, upperBound);
end
end

function value = validateLogicalScalar(value, argumentName)
if ~(isscalar(value) && (islogical(value) || ...
        (isnumeric(value) && isreal(value) && isfinite(value) && ...
        ismember(value, [0, 1]))))
    error('Sub_Agent:InvalidSolverOptionValue', ...
        '%s must be a logical scalar.', argumentName);
end
value = logical(value);
end

function xAll = assembleDecisionVector( ...
        xOwn, xInput, agentIndex, vppCount)
%ASSEMBLEDECISIONVECTOR Insert the symbolic active decision without casting.
if numel(xInput) == vppCount
    xAll = [xInput(1:agentIndex - 1); ...
        xOwn; xInput(agentIndex + 1:end)];
else
    xAll = [xInput(1:agentIndex - 1); ...
        xOwn; xInput(agentIndex:end)];
end
end

function options = buildYalmipOptions(config)
%BUILDYALMIPOPTIONS Translate validated settings to YALMIP/Gurobi options.
options = sdpsettings( ...
    'solver', 'gurobi', ...
    'verbose', config.Verbose, ...
    'debug', double(config.Debug), ...
    'savesolverinput', double(config.SaveSolverInput), ...
    'savesolveroutput', double(config.SaveSolverOutput));
options.gurobi.NonConvex = 2;
options.gurobi.TimeLimit = config.TimeLimit;
options.gurobi.MIPGap = config.MIPGap;
options.gurobi.MIPGapAbs = config.MIPGapAbs;
options.gurobi.FeasibilityTol = config.FeasibilityTol;
options.gurobi.OptimalityTol = config.OptimalityTol;
options.gurobi.NumericFocus = config.NumericFocus;
end

function assertOptimizationStatus(diagnostics, acceptFeasible)
%ASSERTOPTIMIZATIONSTATUS Enforce certified-optimum policy by default.
if diagnostics.problem == 0 || acceptFeasible
    return
end
error('Sub_Agent:OptimizationFailed', ...
    'Primary optimization failed (problem %d): %s', ...
    diagnostics.problem, diagnostics.info);
end

function residuals = calculateResiduals( ...
        xValue, yValue, muValue, stationarityValue)
%CALCULATERESIDUALS Summarize primal, dual, and complementarity violations.
residuals.simplex = max(abs(sum(yValue, 2) - 1));
residuals.stationarity = max(abs(stationarityValue), [], 'all');
residuals.complementarity = max(abs(muValue .* yValue), [], 'all');
residuals.y_nonnegative = max([0; -yValue(:)]);
residuals.mu_nonnegative = max([0; -muValue(:)]);
residuals.x_bounds = max([0; -xValue; xValue - 1]);
residuals.max_constraint = max([ ...
    residuals.simplex, ...
    residuals.stationarity, ...
    residuals.complementarity, ...
    residuals.y_nonnegative, ...
    residuals.mu_nonnegative, ...
    residuals.x_bounds]);
end
