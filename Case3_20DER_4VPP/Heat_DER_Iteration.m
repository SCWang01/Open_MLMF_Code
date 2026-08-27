%HEAT_DER_ITERATION  Affiliation heatmap of the 20-DER / 4-VPP iteration.
%
%   The first x-column is the affiliation before optimisation. Subsequent
%   columns are the complete DER-by-VPP affiliation state immediately after
%   each sequential VPP 1 -> 2 -> 3 -> 4 update. For visualisation only,
%   argmax(y(d, :)) assigns DER d to one VPP and displays that VPP's pure
%   colour. This plotting classification does not alter the optimisation.
%   Unassigned initial states are grey.
%
%   Data source : Contract_Market_Output/Save_DER_Affiliation.mat
%   Expected variables (as written by the iteration saver):
%       storage_y_full  1 x V cell, each (historySize x derCount x V);
%                       per-VPP logs of the full affiliation matrix
%       audit.incumbent_vpp
%                       initial affiliation for this saved run (preferred)
%       Parameter       fallback source of the initial affiliation
%       epis            regularisation coefficient (validated only)
clc;

%% ---- Define analysis -------------------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if isempty(projectRoot)
    projectRoot = pwd;
end

% Number of Gauss-Seidel rounds to display. Each round contributes four
% half-step columns (VPP 1..4 edits). Capped below by the logged history.
numDisplayRounds = 5;

%% ---- Load the saved DER affiliation result ---------------------------------
outputDirectory = fullfile(projectRoot, 'Contract_Market_Output');
figsDirectory = fullfile(projectRoot, 'Figs');
if ~isfolder(figsDirectory)
    mkdir(figsDirectory);
end
matPath = fullfile(outputDirectory, 'Save_DER_Affiliation.mat');
if ~isfile(matPath)
    error('Heat_DER_Iteration:MissingData', ...
        ['Save_DER_Affiliation.mat not found in %s.\nRe-run the ', ...
         'iteration that writes this affiliation snapshot first.'], ...
        outputDirectory);
end

loaded = load(matPath, 'storage_y_full', 'audit', 'Parameter', 'epis');
requiredFields = {'storage_y_full'};
missingFields = requiredFields(~isfield(loaded, requiredFields));
if ~isempty(missingFields)
    error('Heat_DER_Iteration:MissingVariable', ...
        ['"%s" not found in %s.\nThe variable is written by the ', ...
         'iteration that produces Save_DER_Affiliation.mat; re-run it ', ...
         'first.'], ...
        strjoin(missingFields, '", "'), matPath);
end

storageYFull = loaded.storage_y_full;
if ~iscell(storageYFull) || isempty(storageYFull)
    error('Heat_DER_Iteration:BadStorageYFull', ...
        '"storage_y_full" must be a non-empty cell array.');
end
vppCount = numel(storageYFull);

derCount = size(storageYFull{1}, 2);
for v = 1:vppCount
    loggedY = storageYFull{v};
    if ~(isnumeric(loggedY) && all(isfinite(loggedY), 'all') && ...
            size(loggedY, 2) == derCount && size(loggedY, 3) == vppCount)
        error('Heat_DER_Iteration:BadStorageYFullSize', ...
            ['storage_y_full{%d} must be finite with size ', ...
             'historySize x %d x %d; found %s.'], ...
            v, derCount, vppCount, mat2str(size(loggedY)));
    end
end

% Trim the pre-allocated zero-padded tail jointly across all VPP logs.
jointLog = cat(3, storageYFull{:});
lastActive = find(any(jointLog ~= 0, [2, 3]), 1, 'last');
if isempty(lastActive)
    error('Heat_DER_Iteration:EmptyStorageYFull', ...
        '"storage_y_full" contains no non-zero rows.');
end
numLoggedRounds  = lastActive;
numDisplayRounds = min(numDisplayRounds, numLoggedRounds);
numHalfSteps     = numDisplayRounds * vppCount;
numColumns       = 1 + numHalfSteps;

%% ---- Resolve the pre-optimisation affiliation ------------------------------
initialAffiliation = [];
initialSource = '';
if isfield(loaded, 'audit') && isstruct(loaded.audit) && ...
        isfield(loaded.audit, 'incumbent_vpp') && ...
        ~isempty(loaded.audit.incumbent_vpp)
    initialAffiliation = loaded.audit.incumbent_vpp(:);
    initialSource = 'audit.incumbent_vpp';
elseif isfield(loaded, 'Parameter') && isstruct(loaded.Parameter)
    if isfield(loaded.Parameter, 'Membership') && ...
            ~isempty(loaded.Parameter.Membership)
        initialMembership = loaded.Parameter.Membership;
    elseif isfield(loaded.Parameter, 'Switching') && ...
            ~isempty(loaded.Parameter.Switching)
        initialMembership = double(loaded.Parameter.Switching.' > 0);
    else
        initialMembership = [];
    end

    if ~isempty(initialMembership)
        if ~(isnumeric(initialMembership) && ...
                isequal(size(initialMembership), [derCount, vppCount]) && ...
                all(isfinite(initialMembership), 'all') && ...
                all(ismember(initialMembership(:), [0, 1])))
            error('Heat_DER_Iteration:BadInitialMembership', ...
                ['Parameter.Membership (or the membership inferred from ', ...
                 'Parameter.Switching) must be a finite %d-by-%d one-hot ', ...
                 'matrix.'], derCount, vppCount);
        end
        membershipCount = sum(initialMembership, 2);
        initialAffiliation = zeros(derCount, 1);
        uniquelyAssigned = membershipCount == 1;
        [~, inferredVpp] = max(initialMembership, [], 2);
        initialAffiliation(uniquelyAssigned) = inferredVpp(uniquelyAssigned);
        initialSource = 'Parameter membership fallback';
    end
end

if isempty(initialAffiliation)
    error('Heat_DER_Iteration:MissingInitialAffiliation', ...
        ['Neither audit.incumbent_vpp nor a usable Parameter.Membership/', ...
         'Parameter.Switching was found in %s.'], matPath);
end
if ~(isnumeric(initialAffiliation) && numel(initialAffiliation) == derCount && ...
        all(isfinite(initialAffiliation)) && ...
        all(initialAffiliation == fix(initialAffiliation)) && ...
        all(initialAffiliation >= 0 & initialAffiliation <= vppCount))
    error('Heat_DER_Iteration:BadInitialAffiliation', ...
        ['Initial affiliation must contain one integer in [0, %d] for ', ...
         'each of the %d DERs.'], vppCount, derCount);
end

%% ---- Derive labels ----------------------------------------------------------
derLabels = arrayfun(@(d) num2str(d), (1:derCount).', 'UniformOutput', false);

%% ---- Assemble initial and post-update affiliation states --------------------
% Owner 0 is reserved for an unassigned initial DER.
probabilityTolerance = 1e-9;
affiliationOwners = zeros(derCount, numColumns);
affiliationOwners(:, 1) = initialAffiliation;

for roundIdx = 1:numDisplayRounds
    for updatedVpp = 1:vppCount
        col = 1 + (roundIdx - 1) * vppCount + updatedVpp;
        affiliationY = reshape( ...
            storageYFull{updatedVpp}(roundIdx, :, :), derCount, vppCount);

        if any(affiliationY(:) < -probabilityTolerance | ...
                affiliationY(:) > 1 + probabilityTolerance)
            error('Heat_DER_Iteration:InvalidProbability', ...
                ['Logged affiliation probabilities for iteration %d, ', ...
                 'VPP %d must lie in [0, 1].'], roundIdx, updatedVpp);
        end
        affiliationY = min(max(affiliationY, 0), 1);
        if any(abs(sum(affiliationY, 2) - 1) > 1e-7)
            error('Heat_DER_Iteration:InvalidAffiliationSimplex', ...
                ['Each DER affiliation row must sum to one for iteration ', ...
                 '%d, VPP %d.'], roundIdx, updatedVpp);
        end

        [~, affiliationOwners(:, col)] = max(affiliationY, [], 2);
    end
end

%% ---- Colouring: categorical VPP affiliation --------------------------------
vppColors = [ ...
    255, 255, 255;                  % VPP 1 - white
    137, 169, 199;                  % VPP 2 - muted blue #89A9C7
      0, 177, 106;                  % VPP 3 - green      #00B16A
    245, 183,  66] / 255;           % VPP 4 - warm yellow #F5B742
if vppCount > size(vppColors, 1)
    error('Heat_DER_Iteration:TooManyVpps', ...
        'No reserved colour for VPP %d.', size(vppColors, 1) + 1);
end

unassignedColor = [0.65, 0.65, 0.65];
heatRgb = repmat(reshape(unassignedColor, 1, 1, 3), ...
    derCount, numColumns, 1);
for v = 1:vppCount
    belongsToVpp = affiliationOwners == v;
    for channel = 1:3
        channelColors = heatRgb(:, :, channel);
        channelColors(belongsToVpp) = vppColors(v, channel);
        heatRgb(:, :, channel) = channelColors;
    end
end

% flipud keeps DER 1 as the top row for the image() y-axis convention.
heatRgb = flipud(heatRgb);

%% ---- Plot -------------------------------------------------------------------
heatFigure = figure( ...
    'Color',    'w', ...
    'Visible',  'on', ...
    'Units',    'inches', ...
    'Position', [1, 1, 8.5, 6.5]);
axesHandle = axes(heatFigure);

imageHandle = image(axesHandle, 1:numColumns, 1:derCount, heatRgb);
hold(axesHandle, 'on');

vppTickLabels       = [{'0'}, repmat(arrayfun(@(v) num2str(v), ...
    1:vppCount, 'UniformOutput', false), 1, numDisplayRounds)];
% Align each iteration tick with the right-hand boundary after VPP 4.
% The tick therefore marks completion of one full VPP 1 -> 4 sweep.
iterationTicks      = 1.5 + (1:numDisplayRounds) * vppCount;
iterationTickLabels = compose('%d', 1:numDisplayRounds);

set(axesHandle, ...
    'YDir',       'normal', ...
    'YTick',      1:derCount, ...
    'YTickLabel', flipud(derLabels), ...
    'YColor',     [0, 0, 0], ...
    'XTick',      1:numColumns, ...
    'XTickLabel', vppTickLabels, ...
    'FontName',   'Times New Roman', ...
    'FontSize',   15, ...
    'TickDir',    'in', ...
    'Box',        'on');
axesHandle.XAxis.TickLabelRotation = 0;

xlim(axesHandle, [0.5, numColumns + 0.5]);
ylim(axesHandle, [0.5, derCount + 0.5]);

ylabel(axesHandle, 'DERs', ...
    'FontName',   'Times New Roman', ...
    'FontSize',   15, ...
    'FontWeight', 'bold');

% Separate the initial state from the first strategy update.
xline(axesHandle, 1.5, ...
    'Color',            [0.45, 0.45, 0.45], ...
    'LineWidth',        0.7, ...
    'HandleVisibility', 'off');

% Light separators between consecutive half-steps inside a round.
for k = 1:numDisplayRounds
    for offsetInRound = 1:(vppCount - 1)
        xline(axesHandle, 1 + (k - 1) * vppCount + ...
            offsetInRound + 0.5, ...
            'Color',            [0.85, 0.85, 0.85], ...
            'LineWidth',        0.5, ...
            'HandleVisibility', 'off');
    end
end
% Darker line marks completion of all VPP updates (iteration boundaries).
for k = 1:(numDisplayRounds - 1)
    xline(axesHandle, 1 + k * vppCount + 0.5, ...
        'Color',            [0.45, 0.45, 0.45], ...
        'LineWidth',        0.7, ...
        'HandleVisibility', 'off');
end

legendHandles = gobjects(vppCount, 1);
legendTexts   = cell(vppCount, 1);
for v = 1:vppCount
    markerEdgeColor = 'none';
    if all(vppColors(v, :) > 0.95)
        markerEdgeColor = [0.55, 0.55, 0.55];
    end
    legendHandles(v) = plot(axesHandle, NaN, NaN, 's', ...
        'MarkerFaceColor', vppColors(v, :), ...
        'MarkerEdgeColor', markerEdgeColor, ...
        'MarkerSize',      12, ...
        'HandleVisibility', 'on');
    legendTexts{v}   = sprintf('VPP %d', v);
end
legendHandle = legend(legendHandles, legendTexts, ...
    'Location', 'eastoutside', ...
    'FontName', 'Times New Roman', ...
    'FontSize', 15);
legendHandle.Title.String     = 'VPP affiliation';
legendHandle.Title.FontSize   = 15;
legendHandle.Title.FontWeight = 'bold';
hold(axesHandle, 'off');

%% ---- Second, offset x-axis for the iteration tier ---------------------------
drawnow;
axesHandle.Units   = 'normalized';
legendHandle.Units = 'normalized';

plotPosition = axesHandle.Position;
tierSpacing  = 0.085;
bottomRoom   = 0.105;
plotPosition(2) = plotPosition(2) + bottomRoom;
plotPosition(4) = plotPosition(4) - bottomRoom;
plotPosition(1) = plotPosition(1) + 0.015;
plotPosition(3) = plotPosition(3) - 0.015;
axesHandle.Position = plotPosition;

iterationAxisPosition    = plotPosition;
iterationAxisPosition(2) = plotPosition(2) - tierSpacing;
iterationAxisPosition(4) = plotPosition(4) + tierSpacing;

iterationAxesHandle = axes(heatFigure, ...
    'Position',      iterationAxisPosition, ...
    'Color',         'none', ...
    'XLim',          [0.5, numColumns + 0.5], ...
    'XTick',         iterationTicks, ...
    'XTickLabel',    iterationTickLabels, ...
    'XAxisLocation', 'bottom', ...
    'YColor',        'none', ...
    'YTick',         [], ...
    'FontName',      'Times New Roman', ...
    'FontSize',      15, ...
    'TickDir',       'in', ...
    'Box',           'off');
iterationAxesHandle.XAxis.TickLabelRotation = 0;

text(axesHandle, -0.035, -0.030, 'VPP', ...
    'Units',               'normalized', ...
    'Clipping',            'off', ...
    'HorizontalAlignment', 'right', ...
    'VerticalAlignment',   'middle', ...
    'FontName',            'Times New Roman', ...
    'FontSize',            15, ...
    'FontWeight',          'bold');
text(iterationAxesHandle, -0.018, -0.030, 'Iteration', ...
    'Units',               'normalized', ...
    'Clipping',            'off', ...
    'HorizontalAlignment', 'right', ...
    'VerticalAlignment',   'middle', ...
    'FontName',            'Times New Roman', ...
    'FontSize',            15, ...
    'FontWeight',          'bold');

uistack(axesHandle, 'top');       % keep heat map above the annotation axis

%% ---- Export ------------------------------------------------------------------
svgPath = fullfile(figsDirectory, ...
    'DER_Affiliation_Heatmap_Iteration_20DER.svg');
pngPath = fullfile(figsDirectory, ...
    'DER_Affiliation_Heatmap_Iteration_20DER.png');
exportgraphics(heatFigure, svgPath, 'ContentType', 'vector');
exportgraphics(heatFigure, pngPath, 'Resolution', 600);

fprintf('20-DER affiliation heat map generated successfully.\n');
fprintf('  Rounds displayed : %d  (1 initial + %d update snapshots)\n', ...
    numDisplayRounds, numHalfSteps);
fprintf('  Initial source   : %s\n', initialSource);
fprintf('  Data source      : %s\n', matPath);
fprintf('  Exported to      : %s\n', figsDirectory);
