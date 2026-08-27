function nucleolus = compute_nucleolus(matrix)
%COMPUTE_NUCLEOLUS Compute the nucleolus of a complete cooperative game.
%
%   nucleolus = compute_nucleolus(matrix) accepts a 2^N-by-(N+1) numeric
%   matrix. The first N columns are unique binary coalition indicators and
%   the final column is the coalition value. Row order is arbitrary.
%
%   The returned N-by-1 vector is efficient and individually rational. The
%   function uses only local helpers and MATLAB Optimization Toolbox linprog.

%% ---- Define numerical policy ----------------------------------------------
solverTolerance = 1e-9;
faceTolerance = 1e-8;
tightTolerance = 1e-7;
rankTolerance = 1e-10;

%% ---- Validate --------------------------------------------------------------
validateattributes(matrix, {'numeric'}, ...
    {'2d', 'real', 'finite', 'nonempty'}, mfilename, 'matrix', 1);
matrix = double(matrix);

[coalitionCount, columnCount] = size(matrix);
playerCount = columnCount - 1;
if playerCount < 1
    error('compute_nucleolus:InvalidColumnCount', ...
        'matrix must contain at least one player column and one value column.');
end
if coalitionCount ~= 2^playerCount
    error('compute_nucleolus:IncompleteGame', ...
        'A %d-player game requires %d rows; matrix contains %d.', ...
        playerCount, 2^playerCount, coalitionCount);
end

coalitions = matrix(:, 1:playerCount);
values = matrix(:, end);
invalidIndicator = coalitions ~= 0 & coalitions ~= 1;
if any(invalidIndicator(:))
    [row, column] = find(invalidIndicator, 1);
    error('compute_nucleolus:InvalidCoalitionIndicator', ...
        'matrix(%d,%d) must be numeric 0 or 1; found %.17g.', ...
        row, column, coalitions(row, column));
end
if size(unique(coalitions, 'rows'), 1) ~= coalitionCount
    error('compute_nucleolus:DuplicateCoalition', ...
        'The coalition indicator rows must be unique and complete.');
end

coalitionSizes = sum(coalitions, 2);
emptyIndex = find(coalitionSizes == 0, 1);
grandIndex = find(coalitionSizes == playerCount, 1);
singletonIndices = zeros(playerCount, 1);
for player = 1:playerCount
    singletonIndices(player) = find( ...
        coalitionSizes == 1 & coalitions(:, player) == 1, 1);
end
if isempty(emptyIndex) || isempty(grandIndex) || any(singletonIndices == 0)
    error('compute_nucleolus:IncompleteGame', ...
        'matrix must contain the empty, grand, and every singleton coalition.');
end

valueScale = max(1, max(abs(values)));
scaledValues = values ./ valueScale;
grandValue = scaledValues(grandIndex);
singletonValues = scaledValues(singletonIndices);
if grandValue < sum(singletonValues) - faceTolerance
    error('compute_nucleolus:EmptyImputationSet', ...
        ['The grand-coalition value %.17g is less than the sum of ', ...
         'singleton values %.17g, so the imputation set is empty.'], ...
        values(grandIndex), sum(values(singletonIndices)));
end
if exist('linprog', 'file') ~= 2
    error('compute_nucleolus:MissingLinprog', ...
        'compute_nucleolus requires linprog from Optimization Toolbox.');
end
options = optimoptions('linprog', 'Display', 'none', ...
    'ConstraintTolerance', solverTolerance, ...
    'OptimalityTolerance', solverTolerance);

%% ---- Derive / compute ------------------------------------------------------
properMask = coalitionSizes > 0 & coalitionSizes < playerCount;
activeIndices = find(properMask);

% Efficiency is retained together with one independent equality from each
% fixed excess layer. Universally tight coalitions leave later objectives.
equalityMatrix = ones(1, playerCount);
equalityValues = grandValue;
scaledNucleolus = [];

if playerCount == 1
    scaledNucleolus = grandValue;
else
    maximumStageCount = numel(activeIndices);
    for stage = 1:maximumStageCount
        if isempty(activeIndices)
            error('compute_nucleolus:InsufficientFixedCoalitions', ...
                ['All proper coalitions were exhausted before their ', ...
                 'equalities uniquely determined the allocation.']);
        end

        [scaledNucleolus, epsilon] = solveLeastCoreStage( ...
            coalitions, scaledValues, activeIndices, equalityMatrix, ...
            equalityValues, singletonValues, options);
        excess = scaledValues(activeIndices) ...
            - coalitions(activeIndices, :) * scaledNucleolus;
        candidates = activeIndices(abs(excess - epsilon) <= tightTolerance);
        alwaysTight = findAlwaysTightCoalitions( ...
            coalitions, scaledValues, activeIndices, candidates, ...
            equalityMatrix, equalityValues, singletonValues, epsilon, ...
            faceTolerance, tightTolerance, options);
        if isempty(alwaysTight)
            error('compute_nucleolus:NoFixedCoalition', ...
                ['Stage %d found no coalition fixed throughout the ', ...
                 'optimal face. Check solver scaling or tolerances.'], stage);
        end

        currentRank = rank(equalityMatrix, rankTolerance);
        for index = alwaysTight(:).'
            candidateMatrix = [equalityMatrix; coalitions(index, :)];
            candidateRank = rank(candidateMatrix, rankTolerance);
            if candidateRank > currentRank
                equalityMatrix = candidateMatrix;
                equalityValues(end + 1, 1) = ...
                    scaledValues(index) - epsilon; %#ok<AGROW>
                currentRank = candidateRank;
            end
        end
        activeIndices = setdiff(activeIndices, alwaysTight, 'stable');
        if currentRank >= playerCount
            break
        end
    end
end

if rank(equalityMatrix, rankTolerance) < playerCount
    error('compute_nucleolus:AllocationNotUnique', ...
        'The sequential LPs ended without uniquely determining the allocation.');
end

%% ---- Assemble output -------------------------------------------------------
nucleolus = scaledNucleolus .* valueScale;
validationTolerance = tightTolerance * valueScale;
efficiencyResidual = sum(nucleolus) - values(grandIndex);
if abs(efficiencyResidual) > validationTolerance
    error('compute_nucleolus:EfficiencyViolation', ...
        'The allocation efficiency residual %.17g exceeds tolerance %.17g.', ...
        efficiencyResidual, validationTolerance);
end
individualRationalitySlack = nucleolus - values(singletonIndices);
if any(individualRationalitySlack < -validationTolerance)
    player = find(individualRationalitySlack < -validationTolerance, 1);
    error('compute_nucleolus:IndividualRationalityViolation', ...
        ['Player %d allocation %.17g is below its singleton value ', ...
         '%.17g beyond tolerance %.17g.'], player, nucleolus(player), ...
        values(singletonIndices(player)), validationTolerance);
end
end

function [allocation, epsilon] = solveLeastCoreStage( ...
        coalitions, values, activeIndices, equalityMatrix, ...
        equalityValues, singletonValues, options)
playerCount = size(coalitions, 2);
activeCoalitions = coalitions(activeIndices, :);
activeValues = values(activeIndices);

objective = [zeros(playerCount, 1); 1];
inequalityMatrix = [ ...
    -activeCoalitions, -ones(numel(activeIndices), 1); ...
    -eye(playerCount), zeros(playerCount, 1)];
inequalityValues = [-activeValues; -singletonValues];
stageEqualityMatrix = [equalityMatrix, zeros(size(equalityMatrix, 1), 1)];

[solution, ~, exitFlag, output] = linprog(objective, ...
    inequalityMatrix, inequalityValues, stageEqualityMatrix, ...
    equalityValues, [], [], options);
if exitFlag <= 0
    error('compute_nucleolus:StageSolveFailed', ...
        'Least-core LP failed with exit flag %d: %s', ...
        exitFlag, output.message);
end
allocation = solution(1:playerCount);
epsilon = solution(end);
end

function alwaysTight = findAlwaysTightCoalitions( ...
        coalitions, values, activeIndices, candidates, ...
        equalityMatrix, equalityValues, singletonValues, ...
        epsilon, faceTolerance, tightTolerance, options)
playerCount = size(coalitions, 2);
activeCoalitions = coalitions(activeIndices, :);
activeValues = values(activeIndices);
faceInequalityMatrix = [-activeCoalitions; -eye(playerCount)];
faceInequalityValues = [ ...
    (epsilon + faceTolerance) - activeValues; ...
    -singletonValues];

alwaysTight = zeros(0, 1);
for index = candidates(:).'
    objective = -coalitions(index, :).';
    [~, objectiveValue, exitFlag, output] = linprog(objective, ...
        faceInequalityMatrix, faceInequalityValues, equalityMatrix, ...
        equalityValues, [], [], options);
    if exitFlag <= 0
        error('compute_nucleolus:FaceSolveFailed', ...
            ['Optimal-face LP for coalition row %d failed with ', ...
             'exit flag %d: %s'], index, exitFlag, output.message);
    end

    maximumSlack = -objectiveValue + epsilon - values(index);
    if maximumSlack <= tightTolerance
        alwaysTight(end + 1, 1) = index; %#ok<AGROW>
    end
end
end
