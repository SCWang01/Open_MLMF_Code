% Plot the first 1000 decision iterations for four VPPs.

% Locate the data file relative to this script.
scriptDir = fileparts(mfilename('fullpath'));
dataFile = fullfile(scriptDir, '..', 'Contract_Market_Output', ...
    'Save_Temp_20DER.mat');
outputFile = fullfile(scriptDir, 'Decision_4VPP.svg');

% Load and validate the decision history.
loadedData = load(dataFile, 'storage');
if ~isfield(loadedData, 'storage')
    error('The data file does not contain the variable "storage".');
end

storage = loadedData.storage;
if size(storage, 2) < 4
    error('The variable "storage" must contain at least four VPP columns.');
end

iterations = min(1000, size(storage, 1));
dataPlot = storage(1:iterations, 1:4);

% Create the figure.
figure('Color', 'w');

% Plot the four VPP decision histories.
plot(1:iterations, dataPlot(:, 1), 'r-', 'LineWidth', 2.0);
hold on;
plot(1:iterations, dataPlot(:, 2), 'b-', 'LineWidth', 2.0);
plot(1:iterations, dataPlot(:, 3), '-', ...
    'Color', [0.4660, 0.6740, 0.1880], 'LineWidth', 2.0);
plot(1:iterations, dataPlot(:, 4), '-', ...
    'Color', [0.4940, 0.1840, 0.5560], 'LineWidth', 2.0);

% Apply the same axis and font style as Decision.m.
set(gca, 'FontName', 'Times New Roman', 'FontSize', 12, ...
    'TickDir', 'out', 'Box', 'off');
xlabel('Iterations', 'FontName', 'Times New Roman', 'FontSize', 12, ...
    'FontWeight', 'bold');
ylabel('Decision Value', 'FontName', 'Times New Roman', 'FontSize', 12, ...
    'FontWeight', 'bold');

lgd = legend('VPP1 Decision', 'VPP2 Decision', 'VPP3 Decision', ...
    'VPP4 Decision', 'Location', 'best');
set(lgd, 'FontName', 'Times New Roman', 'FontSize', 12);

set(gca, 'TickDir', 'in');
grid on;
box on;

% Export as an editable vector graphic.
print(gcf, outputFile, '-dsvg', '-painters');
disp(['Decision plot generated successfully: ', outputFile]);
