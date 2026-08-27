function solution = Sub_Agent(agentIndex, xOther, xPrevious, epis, parameter)
%SUB_AGENT Solve one VPP response with minimum-adjustment tie-breaking.
%
%   solution = Sub_Agent(agentIndex, xOther, xPrevious, epis, parameter)
%   first maximizes the selected VPP's original payoff. It runs the more
%   expensive multiple-response check only when the resulting marginal
%   payoff of x is numerically zero. If multiple optimal x values are then
%   confirmed, it chooses the one closest to xPrevious.
%
%   solution.x                   - Selected decision of the active VPP.
%   solution.obj                 - Original payoff at the selected response.
%   solution.primary_obj         - Payoff obtained in the primary solve.
%   solution.objective_loss      - Primary payoff minus selected payoff.
%   solution.adjustment          - Absolute change from xPrevious.
%   solution.y_leave             - DER leaving decisions.
%   solution.mu_l, solution.mu_h - KKT multipliers.
%   solution.deviation           - DER stationarity contribution.
%   solution.tie_check_performed - Whether the x-range check was triggered.
%   solution.has_multiple_optimal_x - Whether distinct optimal x values
%                                     were confirmed by the range check.
%   solution.optimal_x_min/max   - Confirmed optimal-x bounds, or NaN when
%                                  the range check was not triggered.
%
%   The primary payoff always has priority over minimum adjustment. This
%   function is an alternative implementation for review and does not
%   replace Sub_VPP_1 or Sub_VPP_2.

%% ---- Define constants ------------------------------------------------------
requiredFields = {'FV', 'CV', 'Switching', 'IV', 'Sc'};
membershipSign = [1, -1; -1, 1; 1, -1; 1, -1; -1, 1];
bigM = 1e3;
relativeObjectiveTolerance = 1e-10;
absoluteObjectiveTolerance = 1e-8;
relativeMarginalTolerance = 1e-8;
xRangeTolerance = 1e-7;

%% ---- Validate inputs -------------------------------------------------------
validateattributes(agentIndex, {'numeric'}, ...
    {'scalar', 'integer', '>=', 1, '<=', 2}, mfilename, 'agentIndex');
validateattributes(xOther, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 0, '<=', 1}, mfilename, 'xOther');
validateattributes(xPrevious, {'numeric'}, ...
    {'scalar', 'real', 'finite', '>=', 0, '<=', 1}, mfilename, 'xPrevious');
validateattributes(epis, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, 'epis');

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

FV = parameter.FV;
CV = parameter.CV;
Switching = parameter.Switching;
IV = parameter.IV;
Sc = parameter.Sc;
derCount = size(membershipSign, 1);

validateattributes(FV, {'numeric'}, ...
    {'real', 'finite', 'size', [derCount, 2]}, mfilename, 'parameter.FV');
validateattributes(CV, {'numeric'}, ...
    {'real', 'finite', 'size', [derCount, 2]}, mfilename, 'parameter.CV');
validateattributes(Switching, {'numeric'}, ...
    {'real', 'finite', 'size', [2, derCount]}, ...
    mfilename, 'parameter.Switching');
validateattributes(IV, {'numeric'}, ...
    {'real', 'finite', 'numel', 2}, mfilename, 'parameter.IV');
validateattributes(Sc, {'numeric'}, ...
    {'real', 'finite', 'size', [2, derCount]}, mfilename, 'parameter.Sc');

agentIndex = double(agentIndex);
xOther = double(xOther);
xPrevious = double(xPrevious);
epis = double(epis);
IV = double(IV(:).');

%% ---- Build the shared best-response model ---------------------------------
xOwn = sdpvar(1, 1);
yLeave = sdpvar(derCount, 1);
muLower = sdpvar(derCount, 1);
muUpper = sdpvar(derCount, 1);
complementaritySelector = binvar(derCount, 2);

if agentIndex == 1
    x1 = xOwn;
    x2 = xOther;
else
    x1 = xOther;
    x2 = xOwn;
end

deviationExpression = ...
    membershipSign(:, 1) .* ((1 - x1) .* FV(:, 1) - CV(:, 1)) + ...
    membershipSign(:, 2) .* ((1 - x2) .* FV(:, 2) - CV(:, 2));

constraints = [ ...
    yLeave >= 0, ...
    yLeave <= 1, ...
    muLower >= 0, ...
    muUpper >= 0, ...
    xOwn >= 0, ...
    xOwn <= 1, ...
    epis .* (2 .* yLeave - 1) - muLower + muUpper + ...
        deviationExpression == 0, ...
    yLeave <= bigM .* complementaritySelector(:, 1), ...
    muLower <= bigM .* (1 - complementaritySelector(:, 1)), ...
    1 - yLeave <= bigM .* complementaritySelector(:, 2), ...
    muUpper <= bigM .* (1 - complementaritySelector(:, 2))];

payoff = xOwn .* (IV(agentIndex) + Sc(agentIndex, :) * yLeave) + ...
    Switching(agentIndex, :) * yLeave;

solverOptions = sdpsettings( ...
    'solver', 'gurobi', ...
    'verbose', 0, ...
    'gurobi.NonConvex', 2, ...
    'gurobi.MIPGap', 1e-9, ...
    'gurobi.MIPGapAbs', 1e-8);

%% ---- Stage 1: maximize the original payoff --------------------------------
primaryDiagnostics = optimize(constraints, -payoff, solverOptions);
assertSolved(primaryDiagnostics, 'Primary');

primaryObjective = value(payoff);
objectiveTolerance = max(absoluteObjectiveTolerance, ...
    relativeObjectiveTolerance * max(1, abs(primaryObjective)));
primaryPoint = capturePoint( ...
    xOwn, payoff, yLeave, muLower, muUpper, deviationExpression);

marginalCoefficient = IV(agentIndex) + ...
    Sc(agentIndex, :) * primaryPoint.y_leave;
marginalScale = max([1, abs(IV(agentIndex)), ...
    sum(abs(Sc(agentIndex, :)))]);
marginalTolerance = relativeMarginalTolerance * marginalScale;
tieCheckPerformed = abs(marginalCoefficient) <= marginalTolerance;

%% ---- Conditionally inspect and order payoff-equivalent responses -----------
selectedPoint = primaryPoint;
hasMultipleOptimalX = false;
optimalXMin = NaN;
optimalXMax = NaN;
optimalXSpan = NaN;
rangeMinProblem = NaN;
rangeMaxProblem = NaN;
secondaryProblem = NaN;
extraSolveCount = 0;
multipleOptimaStatus = 'not_checked_nonzero_marginal';

if tieCheckPerformed
    orderedConstraints = [constraints, ...
        payoff >= primaryObjective - objectiveTolerance];

    rangeMinDiagnostics = optimize(orderedConstraints, xOwn, solverOptions);
    assertSolved(rangeMinDiagnostics, 'OptimalXMin');
    optimalXMin = value(xOwn);

    rangeMaxDiagnostics = optimize(orderedConstraints, -xOwn, solverOptions);
    assertSolved(rangeMaxDiagnostics, 'OptimalXMax');
    optimalXMax = value(xOwn);

    rangeMinProblem = rangeMinDiagnostics.problem;
    rangeMaxProblem = rangeMaxDiagnostics.problem;
    extraSolveCount = 2;

    rawXSpan = optimalXMax - optimalXMin;
    if rawXSpan < -xRangeTolerance
        error('Sub_Agent:InvalidOptimalXRange', ...
            'Computed optimal x range is reversed: [%.12g, %.12g].', ...
            optimalXMin, optimalXMax);
    end
    optimalXSpan = max(0, rawXSpan);
    hasMultipleOptimalX = optimalXSpan > xRangeTolerance;

    if hasMultipleOptimalX
        adjustmentObjective = (xOwn - xPrevious)^2;
        secondaryDiagnostics = optimize( ...
            orderedConstraints, adjustmentObjective, solverOptions);
        assertSolved(secondaryDiagnostics, 'MinimumAdjustment');
        selectedPoint = capturePoint( ...
            xOwn, payoff, yLeave, muLower, muUpper, deviationExpression);
        secondaryProblem = secondaryDiagnostics.problem;
        extraSolveCount = 3;
        multipleOptimaStatus = 'checked_multiple_x';
    else
        multipleOptimaStatus = 'checked_unique_x';
    end
end

selectedObjective = selectedPoint.obj;
objectiveLoss = primaryObjective - selectedObjective;
if objectiveLoss > objectiveTolerance + 1e-7
    error('Sub_Agent:PrimaryObjectiveNotPreserved', ...
        ['Minimum-adjustment solve lost %.12g in primary payoff; ', ...
         'allowed tolerance is %.12g.'], objectiveLoss, objectiveTolerance);
end

%% ---- Assemble output -------------------------------------------------------
solution = struct();
solution.agent_index = agentIndex;
solution.x = selectedPoint.x;
solution.obj = selectedObjective;
solution.primary_obj = primaryObjective;
solution.objective_loss = objectiveLoss;
solution.objective_tolerance = objectiveTolerance;
solution.adjustment = abs(solution.x - xPrevious);
solution.x_previous = xPrevious;
solution.x_other = xOther;
solution.y_leave = selectedPoint.y_leave;
solution.mu_l = selectedPoint.mu_l;
solution.mu_h = selectedPoint.mu_h;
solution.deviation = selectedPoint.deviation;
solution.marginal_coefficient = marginalCoefficient;
solution.marginal_tolerance = marginalTolerance;
solution.tie_check_performed = tieCheckPerformed;
solution.has_multiple_optimal_x = hasMultipleOptimalX;
solution.multiple_optima_status = multipleOptimaStatus;
solution.optimal_x_min = optimalXMin;
solution.optimal_x_max = optimalXMax;
solution.optimal_x_span = optimalXSpan;
solution.x_range_tolerance = xRangeTolerance;
solution.extra_solve_count = extraSolveCount;
solution.primary_problem = primaryDiagnostics.problem;
solution.range_min_problem = rangeMinProblem;
solution.range_max_problem = rangeMaxProblem;
solution.secondary_problem = secondaryProblem;

if agentIndex == 1
    solution.x_1 = solution.x;
else
    solution.x_2 = solution.x;
end
end

function point = capturePoint( ...
        xOwn, payoff, yLeave, muLower, muUpper, deviationExpression)
%CAPTUREPOINT Copy a YALMIP solution before a later solve overwrites it.
point.x = value(xOwn);
point.obj = value(payoff);
point.y_leave = value(yLeave);
point.mu_l = value(muLower);
point.mu_h = value(muUpper);
point.deviation = value(deviationExpression);
end

function assertSolved(diagnostics, stageName)
%ASSERTSOLVED Raise a stable error when a lexicographic stage fails.
if diagnostics.problem ~= 0
    error('Sub_Agent:OptimizationFailed', ...
        '%s optimization failed: %s', stageName, diagnostics.info);
end
end
