function run = plot_nonconcave_contract_case()
%PLOT_NONCONCAVE_CONTRACT_CASE Solve and plot the two-VPP case.
%
%   run.params         - Canonical model and solver configuration.
%   run.iteration      - Final solution and complete iteration history.
%   run.objective_scan - Optimized VPP 1 objective-slice table.
%   run.output_dir     - Absolute output directory.
%   run.files          - Absolute paths of all exported files.
%
%   The workflow runs alternating YALMIP/Gurobi leader subproblems, writes
%   complete iteration and objective-scan data, and exports two figures to
%   Figs/. The objective scan uses optimized DER responses rather than an
%   analytical clipping formula.

%% ---- Define configuration --------------------------------------------------
project_dir = fileparts(mfilename('fullpath'));
functions_dir = fullfile(project_dir, 'Functions');
addpath(functions_dir, '-begin');
output_dir = fullfile(project_dir, 'Figs');
if ~exist(output_dir, 'dir')
    mkdir(output_dir);
end
export_resolution = 600;
figure_size_inches = [9.15, 5.00];
params = nonconcave_contract_parameters();
files.objective_csv = fullfile(output_dir, 'objective_scan.csv');
files.iteration_csv = fullfile(output_dir, 'iteration_history.csv');
files.objective_pdf = fullfile(output_dir, 'Figure_Nonconcave.pdf');
files.objective_png = fullfile(output_dir, 'Figure_Nonconcave.png');
files.objective_svg = fullfile(output_dir, 'Figure_Nonconcave.svg');
files.convergence_pdf = fullfile( ...
    output_dir, 'Figure_Iteration_Convergence.pdf');
files.convergence_png = fullfile( ...
    output_dir, 'Figure_Iteration_Convergence.png');
files.convergence_svg = fullfile( ...
    output_dir, 'Figure_Iteration_Convergence.svg');

%% ---- Solve -----------------------------------------------------------------
iteration_result = run_vpp_iteration(params);
objective_scan = generate_objective_scan(params, iteration_result.x2);

%% ---- Assemble data outputs -------------------------------------------------
writetable(objective_scan, files.objective_csv);
writetable(iteration_result.history, files.iteration_csv);

%% ---- Assemble figures ------------------------------------------------------
objective_figure = create_objective_figure( ...
    objective_scan, figure_size_inches);
convergence_figure = create_convergence_figure( ...
    iteration_result.history, figure_size_inches);
cleanup = onCleanup(@() close([objective_figure, convergence_figure]));

%% ---- Export ---------------------------------------------------------------
exportgraphics(objective_figure, files.objective_pdf, ...
    'ContentType', 'vector');
exportgraphics(objective_figure, ...
    files.objective_png, ...
    'Resolution', export_resolution);
exportgraphics(objective_figure, files.objective_svg, ...
    'ContentType', 'vector');
exportgraphics(convergence_figure, ...
    files.convergence_pdf, ...
    'ContentType', 'vector');
exportgraphics(convergence_figure, ...
    files.convergence_png, ...
    'Resolution', export_resolution);
exportgraphics(convergence_figure, files.convergence_svg, ...
    'ContentType', 'vector');

%% ---- Assemble workflow result ---------------------------------------------
run.params = params;
run.iteration = iteration_result;
run.objective_scan = objective_scan;
run.output_dir = output_dir;
run.files = files;
end

function fig = create_objective_figure(objective_scan, figure_size)
%CREATE_OBJECTIVE_FIGURE Plot the optimized VPP 1 objective slice.
fig = figure( ...
    'Color', 'w', ...
    'Units', 'inches', ...
    'Position', [1, 1, figure_size], ...
    'Visible', 'off');
ax = axes('Parent', fig);
curve = plot(ax, objective_scan.x1, objective_scan.R1, ...
    'LineWidth', 2, ...
    'DisplayName', 'Objective Function');

xlim(ax, [0, 1]);
ylim(ax, [35, 110]);
xticks(ax, 0:0.1:1);
yticks(ax, 40:10:110);
xlabel(ax, '$x_1$', 'Interpreter', 'latex', 'FontSize', 12);
ylabel(ax, '$R_1(x_1)$', 'Interpreter', 'latex', 'FontSize', 12);
apply_reference_axes_style(ax);

legend_handle = legend(ax, curve, {'Objective Function'});
apply_reference_legend_style(legend_handle);
drawnow;
end

function fig = create_convergence_figure(history, figure_size)
%CREATE_CONVERGENCE_FIGURE Plot the Gauss-Seidel strategy history.
fig = figure( ...
    'Color', 'w', ...
    'Units', 'inches', ...
    'Position', [1, 1, figure_size], ...
    'Visible', 'off');
ax = axes('Parent', fig);
hold(ax, 'on');

vpp1 = plot(ax, history.iteration, history.x1, '-o', ...
    'LineWidth', 2, ...
    'MarkerSize', 6, ...
    'DisplayName', 'VPP 1');
vpp2 = plot(ax, history.iteration, history.x2, '-s', ...
    'LineWidth', 2, ...
    'MarkerSize', 6, ...
    'DisplayName', 'VPP 2');

last_iteration = max(history.iteration);
xlim(ax, [0, max(2, last_iteration)]);
ylim(ax, [0, 0.7]);
xticks(ax, 0:max(2, last_iteration));
yticks(ax, 0:0.1:0.7);
xlabel(ax, 'Iteration', 'FontSize', 12);
ylabel(ax, '$x_v$', 'Interpreter', 'latex', 'FontSize', 12);
apply_reference_axes_style(ax);

legend_handle = legend(ax, [vpp1, vpp2], {'VPP 1', 'VPP 2'});
apply_reference_legend_style(legend_handle);
drawnow;
end

function apply_reference_axes_style(ax)
%APPLY_REFERENCE_AXES_STYLE Match the paper figure style.
set(ax, ...
    'FontName', 'Times New Roman', ...
    'FontSize', 12, ...
    'FontWeight', 'bold', ...
    'LineWidth', 1.0, ...
    'TickDir', 'in', ...
    'Box', 'on', ...
    'Layer', 'top', ...
    'XGrid', 'on', ...
    'YGrid', 'on', ...
    'GridColor', [0.15, 0.15, 0.15], ...
    'GridAlpha', 0.15);
end

function apply_reference_legend_style(legend_handle)
%APPLY_REFERENCE_LEGEND_STYLE Apply the shared figure legend contract.
set(legend_handle, ...
    'FontName', 'Times New Roman', ...
    'FontSize', 12, ...
    'Location', 'northeast', ...
    'Box', 'on');
end
