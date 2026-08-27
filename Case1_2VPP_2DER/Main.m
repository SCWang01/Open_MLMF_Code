function result = Main()
%MAIN Run the complete two-VPP alternating-optimization workflow.
%
%   result.params          - Canonical model and solver configuration.
%   result.iteration       - Final solution and complete iteration history.
%   result.objective_scan  - Optimized VPP 1 objective-slice table.
%   result.output_dir      - Absolute output directory.
%   result.files           - Absolute paths of all exported files.
%   result.elapsed_seconds - Total workflow runtime in seconds.
%
%   Main runs optimization, data generation, and plotting, then prints a
%   concise summary. Solver failures are reported by the solver modules.

%% ---- Compute complete workflow --------------------------------------------
start_time = tic;
result = plot_nonconcave_contract_case();
result.elapsed_seconds = toc(start_time);

%% ---- Report ---------------------------------------------------------------
iteration = result.iteration;
final_sweep = iteration.history.iteration(end);
fprintf('\nTwo-VPP workflow completed successfully.\n');
fprintf('  Final state: x1 = %.3f, x2 = %.3f\n', ...
    iteration.x1, iteration.x2);
fprintf('  Payoffs:     R1 = %.1f, R2 = %.1f\n', ...
    iteration.R1, iteration.R2);
fprintf('  Sweeps:      %d\n', final_sweep);
fprintf('  Converged:   %s\n', string(iteration.converged));
fprintf('  Output:      %s\n', result.output_dir);
fprintf('  Runtime:     %.2f s\n\n', result.elapsed_seconds);
end
