clearvars
% 锚定脚本位置：函数在 Electricity_Market_Function 下，VPP_Info 与脚本同级
scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);
addpath(fullfile(scriptDir, 'Electricity_Market_Function', 'Uncertain_Scenario'));
addpath(fullfile(scriptDir, 'Electricity_Market_Function', 'Large_Case_Optimization_Function'));
addpath(fullfile(scriptDir, 'Electricity_Market_Function', 'Optimization_Function'));
addpath(fullfile(scriptDir, 'Electricity_Market_Function', 'Allocation_Function'));
addpath(fullfile(scriptDir, 'Electricity_Market_Function', 'MLMF_Function'));
%%
cfgSeed = 42; % VPP_Info 随机种子（默认 42，换样本改这里）
cfg = VPP_Info(cfgSeed);
Parameter = data_definition_large(0, cfg.VPP_List);
fg=Member_Set_Generation(sum(cfg.VPP_List), cfg.coalition.Count, cfg.coalition);
% 先开并行池
if isempty(gcp('nocreate'))
    localCluster = parcluster('local');
    workerCount = min(16, localCluster.NumWorkers);
    parpool(localCluster, workerCount);
end

nI = size(fg,1);
Possible_Coalition = [double(fg), zeros(nI,1)];
parfor i = 1:nI
    fn = fg(i,:);
    fn=fn';
    try
        da = Large_Da_Considered_Demand(fn, Parameter);
    catch solveError
        error('Electricity_Market:CoalitionSolveFailed', ...
            'Coalition row %d (members %s) failed: %s', ...
            i, mat2str(find(fn).'), solveError.message);
    end
    if ~(isstruct(da) && isfield(da, 'f') && isnumeric(da.f) && ...
            isscalar(da.f) && isreal(da.f) && isfinite(da.f))
        error('Electricity_Market:InvalidCoalitionProfit', ...
            ['Coalition row %d (members %s) returned an invalid ', ...
             'objective value.'], i, mat2str(find(fn).'));
    end
    Possible_Coalition(i,end) = double(da.f);
end

outputDirectory = fullfile(scriptDir, 'Electricity_Market_Output');
[Possible_Coalition_File, runTag] = Export_Possible_Coalition( ...
    Possible_Coalition, cfg.VPP_List, cfg.coalition.Count, "Possible_Coalition", ...
    outputDirectory);
cfgFile = fullfile(outputDirectory, sprintf('cfg_%s.mat', runTag));
if isfile(cfgFile)
    error('Electricity_Market:OutputCollision', ...
        'Refusing to overwrite the existing configuration file "%s".', cfgFile);
end
save(cfgFile, 'cfg', 'cfgSeed');
fprintf('Possible_Coalition -> %s\n', Possible_Coalition_File);
fprintf('VPP config snapshot -> %s\n', cfgFile);
