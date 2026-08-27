%GAUSS_MAIN 有序 VPP 最优响应迭代 (条件 tie-breaking 兼容)
%           Ordered VPP best responses with conditional tie-breaking.
%
%   基于 Gauss_Main_Ref.m 完善: 将 2-VPP 特例泛化为对本案例全部 VPP
%   的顺序 Gauss-Seidel 最优响应, 并补上收敛摘要与结果落盘。
%   Completed from Gauss_Main_Ref.m: generalized from the 2-VPP special
%   case to sequential Gauss-Seidel best responses over all VPPs of this
%   case, plus a convergence summary and result export.
%
%   数据源 / Data source : Contract_Market_Input\ 下最新的 Contract_Info_*.mat
%   结果输出 / Output    : Contract_Market_Output\Gauss_Main_<runTag>.mat
%   依赖 / Depends on    : Contract_Market_Function\Sub_Agent.m (YALMIP + Gurobi)
clc;

%% ---- 路径与数据 / Paths and data ---------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if isempty(projectRoot)
    projectRoot = pwd;
end
addpath(fullfile(projectRoot, 'Contract_Market_Function'));  % Sub_Agent.m

% 装载最新一份契约数据 (Parameter/audit/cfg/runTag)。
% Load the newest contract-data bundle (Parameter/audit/cfg/runTag).
inputDir = fullfile(projectRoot, 'Contract_Market_Input');
listing = dir(fullfile(inputDir, 'Contract_Info_*.mat'));
if isempty(listing)
    error('Gauss_Main:NoContractInfo', ...
        ['未找到 Contract_Info_*.mat (目录 %s)。 ', ...
         'No Contract_Info_*.mat found in %s.'], inputDir, inputDir);
end
[~, newestIndex] = max([listing.datenum]);
sourceFile = fullfile(listing(newestIndex).folder, listing(newestIndex).name);
loadedData = load(sourceFile, 'Parameter', 'audit', 'cfg', 'runTag');
Parameter = loadedData.Parameter;
audit = loadedData.audit;
cfg = loadedData.cfg;      
runTag = loadedData.runTag;

%% ---- 迭代配置 / Iteration configuration --------------------------------------
iterationCount = 10;                   % 本轮仅绘制前 10 轮热图 / short run for heatmap data
iterationRange = 1:iterationCount;
historySize = iterationCount;

derCount = size(Parameter.FV, 1);    % DER 数量 / number of DERs
vppCount = size(Parameter.FV, 2);    % VPP 数量 / number of VPPs

x0 = 0.5 * ones(1, vppCount);        % 初始决策向量 / initial decision vector
x = x0;                              % 当前决策向量 / current decision vector
epis = 0.1;                          % 正则化系数 / regularization coefficient
conver = 1e-5;                       % 收敛阈值 / convergence threshold

%% ---- 历史存储 / History storage ----------------------------------------------
storage = zeros(historySize, vppCount);
storage_y = cell(1, vppCount);       % storage_y{i}: VPP i 各轮的 y_leave 行向量
storage_y_full = cell(1, vppCount);  % storage_y_full{i}: VPP i 各轮的完整 y_affiliation (derCount x vppCount)
storage_obj = cell(1, vppCount);     % storage_obj{i}: VPP i 各轮的目标值
for agentIndex = 1:vppCount
    storage_y{agentIndex} = zeros(historySize, derCount);
    storage_y_full{agentIndex} = zeros(historySize, derCount, vppCount);
    storage_obj{agentIndex} = zeros(historySize, 1);
end

% Tie-break 记录 (Ref 布局, 字段缺失时回退, 见 readField)。
% Tie-breaking records (Ref layout; fields fall back via readField when
% the active Sub_Agent does not provide them yet).
storage_tie_check = false(historySize, vppCount);
storage_multiple_optima = false(historySize, vppCount);
storage_optimal_x_min = NaN(historySize, vppCount);
storage_optimal_x_max = NaN(historySize, vppCount);
storage_marginal = NaN(historySize, vppCount);
storage_extra_solves = zeros(historySize, vppCount);
storage_step_change = NaN(historySize, 1);
storage_converged = false(historySize, 1);

storage(1, :) = x0;   % 记录初始决策 (与 Ref 一致) / record initial decisions

%% ---- 顺序 Gauss-Seidel 最优响应 / Ordered Gauss-Seidel responses --------------
fprintf('数据源 / Source: %s\n', sourceFile);
fprintf('规模 / Size    : %d DER x %d VPP, 共 %d 轮迭代 / %d iterations\n', ...
    derCount, vppCount, iterationCount, iterationCount);
fprintf('设置 / Settings: x0 = %s, epis = %.3g, conver = %.3g\n', ...
    sprintf('%.12g ', x0), epis, conver);

tic;
%for iteration = iterationRange
for iteration = 1:iterationCount
    xPrevious = x;   % 本轮起点的决策快照 / decision snapshot at iteration start

    for agentIndex = 1:vppCount
        % VPP agentIndex 基于最新对手决策做最优响应 (本 VPP 位置被忽略)。
        % VPP agentIndex responds to the latest rival decisions (its own
        % slot in x is ignored and replaced by the optimization variable).
        solution = Sub_Agent( ...
            agentIndex, x, xPrevious(agentIndex), epis, Parameter);
        x(agentIndex) = solution.x;

        storage_y{agentIndex}(iteration, :) = solution.y_leave(:)';
        storage_y_full{agentIndex}(iteration, :, :) = solution.y_affiliation;
        storage_obj{agentIndex}(iteration) = solution.obj;

        % Tie-break 记录: 优先 Ref 风格字段名, 缺失时回退活跃版字段名,
        % 仍缺失则填默认值 (false/0/NaN)。
        % Tie-break records: Ref-style field names first, then the active
        % Sub_Agent field names, otherwise the documented defaults.
        storage_tie_check(iteration, agentIndex) = readField( ...
            solution, {'tie_check_performed', 'tie_break_performed'}, false);
        storage_multiple_optima(iteration, agentIndex) = readField( ...
            solution, {'has_multiple_optimal_x'}, false);
        storage_optimal_x_min(iteration, agentIndex) = readField( ...
            solution, {'optimal_x_min'}, NaN);
        storage_optimal_x_max(iteration, agentIndex) = readField( ...
            solution, {'optimal_x_max'}, NaN);
        storage_marginal(iteration, agentIndex) = readField( ...
            solution, {'marginal_coefficient'}, NaN);
        storage_extra_solves(iteration, agentIndex) = readField( ...
            solution, {'extra_solve_count'}, 0);

        if storage_multiple_optima(iteration, agentIndex)
            fprintf(['Iteration %d, VPP %d: multiple optimal x in ', ...
                '[%.12g, %.12g]; selected %.12g by minimum adjustment.\n'], ...
                iteration, agentIndex, ...
                storage_optimal_x_min(iteration, agentIndex), ...
                storage_optimal_x_max(iteration, agentIndex), ...
                x(agentIndex));
            fprintf(['迭代 %d, VPP %d: x 在 [%.12g, %.12g] 内存在多个最优解, ', ...
                '按最小调整选取 %.12g。\n'], ...
                iteration, agentIndex, ...
                storage_optimal_x_min(iteration, agentIndex), ...
                storage_optimal_x_max(iteration, agentIndex), ...
                x(agentIndex));
        end
    end

    storage(iteration, :) = x;
    storage_step_change(iteration) = max(abs(x - xPrevious));
    storage_converged(iteration) = storage_step_change(iteration) <= conver;
end
elapsedTime = toc;

%% ---- 收敛摘要 / Convergence summary -------------------------------------------
finalObj = cellfun(@(v) v(end), storage_obj);
if storage_converged(end)
    convergedText = '是 / yes';
else
    convergedText = '否 / no';
end

fprintf('\n==== Gauss_Main 收敛摘要 / Convergence summary ====\n');
fprintf('最终决策 / Final decisions   : x = %s\n', sprintf('%.12g ', x));
fprintf('最终目标 / Final objectives  : %s\n', sprintf('%.12g ', finalObj));
fprintf('收敛状态 / Converged         : %s (step change = %.3g, conver = %.3g)\n', ...
    convergedText, storage_step_change(end), conver);
fprintf('tie-check 次数 / Tie checks  : %s\n', ...
    sprintf('%d ', sum(storage_tie_check, 1)));
fprintf('多最优次数 / Multiple optima : %s\n', ...
    sprintf('%d ', sum(storage_multiple_optima, 1)));
fprintf('耗时 / Elapsed time          : %.2f s\n', elapsedTime);

%% ---- 结果落盘 / Save results ---------------------------------------------------
outputDir = fullfile(projectRoot, 'Contract_Market_Output');
if ~exist(outputDir, 'dir')
    mkdir(outputDir);
end
outputFile = uniqueOutputFile(outputDir, sprintf('Gauss_Main_%s', runTag));

Gauss_Result = struct();
Gauss_Result.config = struct( ...
    'x0', x0, 'epis', epis, 'conver', conver, ...
    'iterationRange', iterationRange, ...
    'derCount', derCount, 'vppCount', vppCount);
Gauss_Result.runTag = runTag;
Gauss_Result.sourceFile = sourceFile;
Gauss_Result.outputFile = outputFile;
Gauss_Result.final_x = x;
Gauss_Result.final_obj = finalObj;
Gauss_Result.converged = storage_converged(end);
Gauss_Result.final_step_change = storage_step_change(end);
Gauss_Result.elapsed_time = elapsedTime;
Gauss_Result.storage = storage;
Gauss_Result.storage_y = storage_y;
Gauss_Result.storage_y_full = storage_y_full;
Gauss_Result.storage_obj = storage_obj;
Gauss_Result.storage_tie_check = storage_tie_check;
Gauss_Result.storage_multiple_optima = storage_multiple_optima;
Gauss_Result.storage_optimal_x_min = storage_optimal_x_min;
Gauss_Result.storage_optimal_x_max = storage_optimal_x_max;
Gauss_Result.storage_marginal = storage_marginal;
Gauss_Result.storage_extra_solves = storage_extra_solves;
Gauss_Result.storage_step_change = storage_step_change;
Gauss_Result.storage_converged = storage_converged;

save(outputFile, 'Gauss_Result', 'storage', 'storage_y', 'storage_y_full', ...
    'storage_obj', 'epis', 'Parameter', 'audit', 'x0');
fprintf('结果已保存 / Results saved to: %s\n', outputFile);

%% ---- 局部辅助函数 / Local helper functions ---------------------------------------

function value = readField(s, candidateNames, defaultValue)
%READFIELD 读取结构体字段, 支持候选名回退; 全部缺失时返回默认值。
%          Read a struct field with candidate-name fallback; return the
%          default value when none of the candidates exist.
for index = 1:numel(candidateNames)
    if isfield(s, candidateNames{index})
        value = s.(candidateNames{index});
        return;
    end
end
value = defaultValue;
end

function outputFile = uniqueOutputFile(outputDir, baseName)
%UNIQUEOUTPUTFILE 生成不冲突的输出路径 (冲突时追加 _01, _02, ...)。
%                 Unique output path; append _01, _02, ... on collisions.
outputFile = fullfile(outputDir, [baseName, '.mat']);
suffix = 1;
while exist(outputFile, 'file')
    outputFile = fullfile(outputDir, ...
        sprintf('%s_%02d.mat', baseName, suffix));
    suffix = suffix + 1;
end
end
