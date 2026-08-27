%GAUSS_MAIN Run ordered VPP best responses with conditional tie-breaking.
clc;

%% ---- Load case data --------------------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if isempty(projectRoot)
    projectRoot = pwd;
end
addpath(fullfile(projectRoot, 'Iteration_Function'));

cfg = VPP_Info();
[Parameter, ContractAudit] = Contract_Info_Extract(cfg, fullfile( ...
    projectRoot, 'Input_Electricity', ...
    'Operation_Expected_Profit_Per_Period.xlsx'));

%% ---- Configure iteration ---------------------------------------------------
x_1 = 0.5;
x_2 = 0.5;
epis = 0.1;
conver = 1e-4;
iterationRange = 1:5000;
historySize = 10000;
derCount = size(Parameter.FV, 1);

%% ---- Allocate histories ---------------------------------------------------
storage = zeros(historySize, 2);
storage_y_1 = zeros(historySize, derCount);
storage_y_2 = zeros(historySize, derCount);
storage_obj_1 = zeros(historySize, 1);
storage_obj_2 = zeros(historySize, 1);
difference = zeros(historySize, derCount);

storage_tie_check = false(historySize, 2);
storage_multiple_optima = false(historySize, 2);
storage_optimal_x_min = NaN(historySize, 2);
storage_optimal_x_max = NaN(historySize, 2);
storage_marginal = NaN(historySize, 2);
storage_extra_solves = zeros(historySize, 2);
storage_step_change = NaN(historySize, 1);
storage_converged = false(historySize, 1);

storage(1, :) = [x_1, x_2];

%% ---- Run ordered Gauss-Seidel responses -----------------------------------
for iteration = iterationRange
    xPrevious = [x_1, x_2];

    % VPP 1 responds to the current VPP 2 decision.
    solution_1 = Sub_Agent( ...
        1, x_2, xPrevious(1), epis, Parameter);
    x_1 = solution_1.x_1;

    % VPP 2 responds to the newly updated VPP 1 decision while comparing
    % adjustment against its own decision at the start of this iteration.
    solution_2 = Sub_Agent( ...
        2, x_1, xPrevious(2), epis, Parameter);
    x_2 = solution_2.x_2;

    storage(iteration, :) = [x_1, x_2];
    storage_y_1(iteration, :) = solution_1.y_leave;
    storage_y_2(iteration, :) = solution_2.y_leave;
    storage_obj_1(iteration) = solution_1.obj;
    storage_obj_2(iteration) = solution_2.obj;
    difference(iteration, :) = ...
        solution_2.y_leave - solution_1.y_leave;

    iterationSolutions = {solution_1, solution_2};
    for agentIndex = 1:2
        agentSolution = iterationSolutions{agentIndex};
        storage_tie_check(iteration, agentIndex) = ...
            agentSolution.tie_check_performed;
        storage_multiple_optima(iteration, agentIndex) = ...
            agentSolution.has_multiple_optimal_x;
        storage_optimal_x_min(iteration, agentIndex) = ...
            agentSolution.optimal_x_min;
        storage_optimal_x_max(iteration, agentIndex) = ...
            agentSolution.optimal_x_max;
        storage_marginal(iteration, agentIndex) = ...
            agentSolution.marginal_coefficient;
        storage_extra_solves(iteration, agentIndex) = ...
            agentSolution.extra_solve_count;

        if agentSolution.has_multiple_optimal_x
            fprintf([ ...
                'Iteration %d, VPP %d: multiple optimal x in ', ...
                '[%.12g, %.12g]; selected %.12g by minimum adjustment.\n'], ...
                iteration, agentIndex, ...
                agentSolution.optimal_x_min, ...
                agentSolution.optimal_x_max, ...
                agentSolution.x);
        end
    end

    storage_step_change(iteration) = ...
        max(abs([x_1, x_2] - xPrevious));
    storage_converged(iteration) = ...
        storage_step_change(iteration) <= conver;
end
