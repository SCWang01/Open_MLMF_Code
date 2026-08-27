%HEAT_ITERATION  Plot DER affiliation probabilities over VPP update steps.
%
%   Each x-column represents one VPP update: odd columns are VPP 1 updates,
%   even columns are VPP 2 updates. The colour encodes P(affiliate VPP 2),
%   computed from the [x_1, x_2] state after each half-step using the same
%   closed-form formula as Heat_DERs_NonConcave. DER labels sit on the left
%   y-axis; the colour bar on the right. No profit overlay.
%
%   Data source : Solution_Record/Solution_For_Paper_MLMF_2VPP.mat
%   Expected variables: storage [iter×2], storage_y_1, storage_y_2 [iter×5]
%   as written by Gauss_Main.
clc;

%% ---- Define analysis -------------------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if isempty(projectRoot)
    projectRoot = pwd;
end
addpath(fullfile(projectRoot, 'Iteration_Function'));

cfg = VPP_Info();
[Parameter, ~] = Contract_Info_Extract(cfg, fullfile( ...
    projectRoot, 'Input_Electricity', ...
    'Operation_Expected_Profit_Per_Period.xlsx'));

% Number of Gauss-Seidel rounds to display.
% Each round contributes two columns: one VPP 1 update, one VPP 2 update.
% Edit numDisplayRounds to change the width of the figure.
numDisplayRounds = 10;

% These must match the values used in Gauss_Main.
epis      = 0.1;
x_initial = [0.5, 0.5];   % starting [x_1, x_2] before the first round

matPath = fullfile(projectRoot, 'Solution_Record', ...
    'Solution_For_Paper_MLMF_2VPP.mat');

figsDirectory = fullfile(projectRoot, 'Figs');
if ~isfolder(figsDirectory)
    mkdir(figsDirectory);
end

%% ---- Load and trim iteration data ------------------------------------------
if ~isfile(matPath)
    error('Heat_Iteration:MissingData', ...
        'Iteration result not found:\n  %s', matPath);
end

loaded = load(matPath, 'storage');

if ~isfield(loaded, 'storage')
    error('Heat_Iteration:MissingVariable', ...
        '"storage" not found in %s.\nRe-run Gauss_Main and save the workspace.', ...
        matPath);
end

storageX = loaded.storage;   % (historySize × 2)  [x_1, x_2] after each round

% Gauss_Main pre-allocates historySize = 13 000 rows; trim the zero-padded
% tail. Rows beyond the actual iteration count remain exactly [0, 0].
% x_1 = 0 is a valid solution, so check both columns jointly.
lastActive = find(any(storageX ~= 0, 2), 1, 'last');
if isempty(lastActive)
    error('Heat_Iteration:EmptyStorage', '"storage" contains no non-zero rows.');
end
storageX = storageX(1:lastActive, :);

numRounds        = size(storageX, 1);
numDisplayRounds = min(numDisplayRounds, numRounds);
numHalfSteps     = 2 * numDisplayRounds;

%% ---- Validate inputs -------------------------------------------------------
derCount = numel(cfg.der_names);
if derCount ~= 5
    error('Heat_Iteration:UnexpectedDerCount', ...
        'Five DERs required; found %d.', derCount);
end
if numel(cfg.vpp) ~= 2
    error('Heat_Iteration:UnexpectedVppCount', ...
        'Two VPPs required; found %d.', numel(cfg.vpp));
end
validateattributes(epis, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, 'epis');
validateattributes(Parameter.FV, {'numeric'}, ...
    {'size', [derCount, 2], 'real', 'finite'}, mfilename, 'Parameter.FV');
validateattributes(Parameter.CV, {'numeric'}, ...
    {'size', [derCount, 2], 'real', 'finite'}, mfilename, 'Parameter.CV');

%% ---- Derive affiliation probabilities per half-step ------------------------
% Incumbency and sign arrays, identical to Heat_DERs_NonConcave.
incumbentVpp   = zeros(derCount, 1);
membershipSign = -ones(derCount, 2);
for vppIndex = 1:2
    memberIndices = cfg.vpp(vppIndex).members;
    incumbentVpp(memberIndices) = vppIndex;
    membershipSign(memberIndices, vppIndex) = 1;
end

if any(incumbentVpp == 0)
    error('Heat_Iteration:MissingIncumbentVpp', ...
        'DER %d has no incumbent VPP.', find(incumbentVpp == 0, 1));
end
vpp2Incumbents = cfg.vpp(2).members;

% Reconstruct [x_1, x_2] at each half-step.
%   Half-step 2k-1  (VPP 1 update in round k):
%       x_1 = storageX(k,1),  x_2 = x_2 just BEFORE round k
%   Half-step 2k    (VPP 2 update in round k):
%       x_1 = storageX(k,1),  x_2 = storageX(k,2)
x2Before = [x_initial(2); storageX(1:numDisplayRounds - 1, 2)];

halfStepX = zeros(numHalfSteps, 2);
for k = 1:numDisplayRounds
    halfStepX(2*k - 1, :) = [storageX(k, 1), x2Before(k)];    % VPP 1
    halfStepX(2*k,     :) = [storageX(k, 1), storageX(k, 2)];  % VPP 2
end

% Compute probabilityVpp2 for every half-step column (derCount × numHalfSteps).
probabilityVpp2 = zeros(derCount, numHalfSteps);
for s = 1:numHalfSteps
    x1s    = halfStepX(s, 1);
    x2s    = halfStepX(s, 2);
    devVpp1 = membershipSign(:, 1) .* ...
        ((1 - x1s) .* Parameter.FV(:, 1) - Parameter.CV(:, 1));
    devVpp2 = membershipSign(:, 2) .* ...
        ((1 - x2s) .* Parameter.FV(:, 2) - Parameter.CV(:, 2));
    sw = min(max((epis - (devVpp1 + devVpp2)) ./ (2 * epis), 0), 1);
    sw(vpp2Incumbents) = 1 - sw(vpp2Incumbents);
    probabilityVpp2(:, s) = sw;
end

if any(~isfinite(probabilityVpp2), 'all') || ...
        any(probabilityVpp2 < 0 | probabilityVpp2 > 1, 'all')
    error('Heat_Iteration:InvalidProbability', ...
        'Derived VPP 2 probabilities must be finite and lie in [0, 1].');
end

%% ---- Assemble x-axis labels ------------------------------------------------
derLabels = cfg.der_names(:);
% The first two resources are different PV types/sizes, not WT versus PV.
derLabels{1} = 'PV1';
derLabels{2} = 'PV2';

% Two aligned x-axis tiers:
%   VPP        1  2  1  2  ...  (one label per half-step)
%   Iteration       1     2 ...  (label at the end of each update pair)
% The compact numeric labels preserve all 10 displayed rounds without the
% repeated "VPP 1" / "VPP 2" strings crowding the axis.
vppTickLabels       = repmat({'1', '2'}, 1, numDisplayRounds);
iterationTicks      = 2.5:2:(numHalfSteps + 0.5);
iterationTickLabels = compose('%d', 1:numDisplayRounds);

%% ---- Plot and export -------------------------------------------------------
% Sequential palette from Heat_DERs_NonConcave (no signal → low → med → high).
palette = [ ...
    250, 250, 250; ...
    180, 210, 230; ...
     80, 150, 200; ...
     20,  80, 140] / 255;
palettePosition     = [0, 1/3, 2/3, 1];
heatmapAlpha        = 0.50;
displayPalette      = heatmapAlpha .* palette ...
    + (1 - heatmapAlpha) .* ones(size(palette));
affiliationColormap = interp1( ...
    palettePosition, displayPalette, linspace(0, 1, 257).', 'linear');

% True-colour RGB image; flipud keeps DER 1 as the top row.
heatRgb = interp1(palettePosition, palette, probabilityVpp2(:), 'linear');
heatRgb = reshape(heatRgb, [derCount, numHalfSteps, 3]);
heatRgb = flipud(heatRgb);

heatFigure = figure( ...
    'Color',    'w', ...
    'Visible',  'on', ...
    'Units',    'inches', ...
    'Position', [1, 1, 8.5, 4.8]);
axesHandle = axes(heatFigure);

imageHandle = image(axesHandle, 1:numHalfSteps, 1:derCount, heatRgb);
set(imageHandle, 'AlphaData', heatmapAlpha);
colormap(heatFigure, affiliationColormap);
clim(axesHandle, [0, 1]);

set(axesHandle, ...
    'YDir',       'normal', ...
    'YTick',      1:derCount, ...
    'YTickLabel', flipud(derLabels), ...
    'YColor',     [0, 0, 0], ...
    'XTick',      1:numHalfSteps, ...
    'XTickLabel', vppTickLabels, ...
    'FontName',   'Times New Roman', ...
    'FontSize',   15, ...
    'TickDir',    'in', ...
    'Box',        'on');

xlim(axesHandle, [0.5, numHalfSteps + 0.5]);
ylim(axesHandle, [0.5, derCount + 0.5]);

ylabel(axesHandle, 'DERs', ...
    'FontName',   'Times New Roman', ...
    'FontSize',   15, ...
    'FontWeight', 'bold');

% Use a slightly smaller font for the dense VPP tier while retaining the
% original DER-label size.
axesHandle.XAxis.FontSize = 15;
axesHandle.XAxis.TickLabelRotation = 0;
axesHandle.YAxis.FontSize = 15;

% Horizontal separators between DER rows.
hold(axesHandle, 'on');
for sep = 1.5:1:(derCount - 0.5)
    yline(axesHandle, sep, ...
        'Color',            [0.75, 0.75, 0.75], ...
        'LineWidth',        0.5, ...
        'HandleVisibility', 'off');
end
% Vertical separators between the two half-steps of each round.
% A light line separates the VPP 1 and VPP 2 updates within each round.
for k = 1:numDisplayRounds
    xline(axesHandle, 2*k - 0.5, ...
        'Color',            [0.70, 0.70, 0.70], ...
        'LineWidth',        0.5, ...
        'HandleVisibility', 'off');
end
% A darker line marks completion of both VPP updates and therefore the end
% of an iteration. The iteration-axis numbers align with these boundaries.
for k = 1:(numDisplayRounds - 1)
    xline(axesHandle, 2*k + 0.5, ...
        'Color',            [0.45, 0.45, 0.45], ...
        'LineWidth',        0.5, ...
        'HandleVisibility', 'off');
end
hold(axesHandle, 'off');

colorbarHandle = colorbar(axesHandle);
colorbarHandle.Ticks             = [0, 1];
colorbarHandle.TickLabels        = {'VPP 1', 'VPP 2'};
colorbarHandle.FontName          = 'Times New Roman';
colorbarHandle.FontSize          = 15;
colorbarHandle.Label.String      = 'DER Affiliation';
colorbarHandle.Label.FontName    = 'Times New Roman';
colorbarHandle.Label.FontSize    = 15;
colorbarHandle.Label.FontWeight  = 'bold';

% Reserve room below the heat map for a second, offset x-axis. The main
% x-axis is the VPP tier; a transparent overlaid axis supplies the complete
% iteration tier at the boundary after each VPP 1/VPP 2 update pair.
drawnow;
axesHandle.Units = 'normalized';
colorbarHandle.Units = 'normalized';

plotPosition = axesHandle.Position;
tierSpacing  = 0.085;
bottomRoom   = 0.105;
plotPosition(2) = plotPosition(2) + bottomRoom;
plotPosition(4) = plotPosition(4) - bottomRoom;
plotPosition(1) = plotPosition(1) + 0.015;
plotPosition(3) = plotPosition(3) - 0.015;
axesHandle.Position = plotPosition;

colorbarPosition    = colorbarHandle.Position;
colorbarPosition(2) = plotPosition(2);
colorbarPosition(4) = plotPosition(4);
colorbarHandle.Position = colorbarPosition;

iterationAxisPosition    = plotPosition;
iterationAxisPosition(2) = plotPosition(2) - tierSpacing;
iterationAxisPosition(4) = plotPosition(4) + tierSpacing;

iterationAxesHandle = axes(heatFigure, ...
    'Position',      iterationAxisPosition, ...
    'Color',         'none', ...
    'XLim',          [0.5, numHalfSteps + 0.5], ...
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

% Row descriptors sit at the left edge instead of repeating inside ticks.
text(axesHandle, -0.018, -0.045, 'VPP', ...
    'Units',               'normalized', ...
    'Clipping',            'off', ...
    'HorizontalAlignment', 'right', ...
    'VerticalAlignment',   'middle', ...
    'FontName',            'Times New Roman', ...
    'FontSize',            15, ...
    'FontWeight',          'bold');
text(iterationAxesHandle, -0.018, -0.045, 'Iteration', ...
    'Units',               'normalized', ...
    'Clipping',            'off', ...
    'HorizontalAlignment', 'right', ...
    'VerticalAlignment',   'middle', ...
    'FontName',            'Times New Roman', ...
    'FontSize',            15, ...
    'FontWeight',          'bold');

% Keep the heat map visually above the transparent annotation axis.
uistack(axesHandle, 'top');

svgPath = fullfile(figsDirectory, 'DER_Affiliation_Heatmap_Iteration.svg');
pngPath = fullfile(figsDirectory, 'DER_Affiliation_Heatmap_Iteration.png');
exportgraphics(heatFigure, svgPath, 'ContentType', 'vector');
exportgraphics(heatFigure, pngPath, 'Resolution', 600);

fprintf('Iteration heat map generated successfully.\n');
fprintf('  Rounds displayed : %d  (%d half-steps)\n', ...
    numDisplayRounds, numHalfSteps);
fprintf('  Data source      : %s\n', matPath);
fprintf('  Exported to      : %s\n', figsDirectory);
