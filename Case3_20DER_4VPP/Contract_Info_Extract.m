function [Parameter, audit, outputFile] = Contract_Info_Extract( ...
        workbookPath, cfgPath)
%CONTRACT_INFO_EXTRACT Convert paired electricity-market exports to MAT input.
%
%   [Parameter, audit, outputFile] = Contract_Info_Extract() selects the
%   newest runTag-matched XLSX/MAT pair in Electricity_Market_Output.
%
%   Contract_Info_Extract(workbookPath) uses the workbook's runTag to locate
%   cfg_<runTag>.mat beside it. Contract_Info_Extract(workbookPath, cfgPath)
%   accepts an explicit pair and rejects mismatched runTags.
%
%   Parameter.FV        - D-by-V allocated coalition-profit increments.
%   Parameter.CV        - D-by-V per-period switching-cost deductions.
%   Parameter.IV        - 1-by-V current coalition-profit increments.
%   Parameter.Sc        - V-by-D signed contribution coefficients.
%   Parameter.Switching - V-by-D incumbent exit-compensation factors.
%
%   The result is saved without overwriting as
%   Contract_Market_Input/Contract_Info_<runTag>.mat. The MAT file contains
%   Parameter, audit, cfg, cfgSeed, runTag, sourceWorkbook, sourceCfgFile.

%% ---- Define inputs ---------------------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if nargin < 1
    workbookPath = [];
end
if nargin < 2
    cfgPath = [];
end
source = resolveElectricityMarketInputs(projectRoot, workbookPath, cfgPath);
[cfg, cfgSeed] = loadConfigurationSnapshot(source.cfgPath);
outputDirectory = fullfile(projectRoot, 'Contract_Market_Input');
outputFile = fullfile(outputDirectory, ...
    sprintf('Contract_Info_%s.mat', source.runTag));

%% ---- Validate --------------------------------------------------------------
schema = validateConfiguration(cfg);
validateSourceMetadata(source, schema);
game = readCoalitionGame(source.workbookPath, schema.derNames);
if isfile(outputFile)
    error('Contract_Info_Extract:OutputCollision', ...
        'Refusing to overwrite the existing contract input "%s".', outputFile);
end

allocationDirectory = fullfile(projectRoot, 'Electricity_Market_Function', ...
    'Allocation_Function');
requiredAllocationFunctions = {'compute_dp.m', 'New_Shapley.m', ...
    'compute_nucleolus.m'};
for functionIndex = 1:numel(requiredAllocationFunctions)
    functionPath = fullfile(allocationDirectory, ...
        requiredAllocationFunctions{functionIndex});
    if ~isfile(functionPath)
        error('Contract_Info_Extract:MissingAllocationFunction', ...
            'Required allocation implementation was not found: %s', ...
            functionPath);
    end
end
originalPath = path;
pathCleanup = onCleanup(@() path(originalPath));
addpath(allocationDirectory, '-begin');

%% ---- Derive / compute ------------------------------------------------------
D = schema.derCount;
V = schema.vppCount;

standaloneProfit = zeros(D, 1);
for d = 1:D
    standaloneProfit(d) = lookupProfit(game, d, schema.derNames, ...
        sprintf('singleton profit for DER %s', schema.derNames{d}));
end

[historicalVpp, remainingPeriods, incumbentVpp] = ...
    deriveMembershipState(schema);
switchingCost = zeros(D, 1);
for d = 1:D
    owner = historicalVpp(d);
    switchingCost(d) = schema.vpp(owner).switchingFactor * ...
        remainingPeriods(d);
end

individualIncrement = zeros(D, V);
coalitionIncrement = zeros(1, V);
contribution = zeros(V, D);
signedContribution = zeros(V, D);
switchingCompensation = zeros(V, D);
switchingDeduction = zeros(D, V);
efficiencyResidual = zeros(D, V);
allocationDetails = cell(D, V);

for v = 1:V
    activeMembers = schema.vpp(v).members( ...
        schema.vpp(v).memberRemain > 0);
    coalitionIncrement(v) = computeCoalitionIncrement( ...
        game, activeMembers, standaloneProfit, schema.derNames, ...
        sprintf('current coalition of VPP %d', v));

    allocationCache = containers.Map('KeyType', 'char', ...
        'ValueType', 'any');
    for d = 1:D
        if incumbentVpp(d) == v
            prospectiveMembers = activeMembers;
            contribution(v, d) = lookupProfit(game, activeMembers, ...
                schema.derNames, sprintf('current coalition of VPP %d', v)) ...
                - lookupProfit(game, setdiff(activeMembers, d, 'stable'), ...
                schema.derNames, sprintf('VPP %d without DER %s', ...
                v, schema.derNames{d})) - standaloneProfit(d);
            signMultiplier = -1;
            switchingCompensation(v, d) = ...
                schema.vpp(v).switchingFactor;
        else
            prospectiveMembers = [activeMembers, d];
            prospectiveMembers = unique(prospectiveMembers, 'stable');
            contribution(v, d) = lookupProfit(game, prospectiveMembers, ...
                schema.derNames, sprintf('VPP %d with candidate DER %s', ...
                v, schema.derNames{d})) - lookupProfit(game, activeMembers, ...
                schema.derNames, sprintf('current coalition of VPP %d', v)) ...
                - standaloneProfit(d);
            signMultiplier = 1;
        end
        signedContribution(v, d) = signMultiplier * contribution(v, d);

        cacheKey = coalitionKey(prospectiveMembers, D);
        if isKey(allocationCache, cacheKey)
            allocationResult = allocationCache(cacheKey);
        else
            allocationResult = allocateIncrement(game, prospectiveMembers, ...
                standaloneProfit, schema.vpp(v).allocationMethod, ...
                schema.derNames, v);
            allocationCache(cacheKey) = allocationResult;
        end
        localIndex = find(allocationResult.members == d, 1);
        individualIncrement(d, v) = allocationResult.values(localIndex);
        efficiencyResidual(d, v) = allocationResult.efficiencyResidual;
        allocationDetails{d, v} = allocationResult.methodAudit;

        if incumbentVpp(d) == v
            switchingDeduction(d, v) = 0;
        else
            switchingDeduction(d, v) = switchingCost(d) / ...
                schema.vpp(v).contractLength;
        end
    end
end

%% ---- Assemble output -------------------------------------------------------
Parameter.FV = individualIncrement;
Parameter.CV = switchingDeduction;
Parameter.IV = coalitionIncrement;
Parameter.Sc = signedContribution;
Parameter.Switching = switchingCompensation;

audit.der_names = schema.derNames;
audit.workbook_path = game.workbookPath;
audit.cfg_path = source.cfgPath;
audit.run_tag = source.runTag;
audit.profit_scale = 'electricity_market_objective_as_exported';
audit.standalone_profit = standaloneProfit;
audit.coalition_increment = coalitionIncrement;
audit.contribution = contribution;
audit.individual_increment = individualIncrement;
audit.remaining_periods = remainingPeriods;
audit.switching_cost = switchingCost;
audit.incumbent_vpp = incumbentVpp;
audit.historical_vpp = historicalVpp;
audit.contract_length = [schema.vpp.contractLength];
audit.allocation_efficiency_residual = efficiencyResidual;
audit.allocation_details = allocationDetails;
audit.offer_definition = ...
    'q(d,v,x_v) = standalone_profit(d) + (1 - x_v) * FV(d,v)';
audit.has_negative_coalition_increment = any(coalitionIncrement < 0);
audit.has_negative_contribution = any(contribution(:) < 0);
audit.has_negative_individual_increment = any(individualIncrement(:) < 0);
audit.available_coalition_count = game.rowCount;

if ~isfolder(outputDirectory)
    [created, message] = mkdir(outputDirectory);
    if ~created
        error('Contract_Info_Extract:CreateOutputDirectoryFailed', ...
            'Could not create output directory "%s": %s', ...
            outputDirectory, message);
    end
end
sourceWorkbook = source.workbookPath;
sourceCfgFile = source.cfgPath;
runTag = source.runTag;
save(outputFile, 'Parameter', 'audit', 'cfg', 'cfgSeed', 'runTag', ...
    'sourceWorkbook', 'sourceCfgFile');
end

function source = resolveElectricityMarketInputs( ...
        projectRoot, workbookPath, cfgPath)
if isempty(workbookPath)
    if ~isempty(cfgPath)
        error('Contract_Info_Extract:IncompleteInputPair', ...
            'cfgPath cannot be supplied without workbookPath.');
    end
    outputDirectory = fullfile(projectRoot, 'Electricity_Market_Output');
    if ~isfolder(outputDirectory)
        error('Contract_Info_Extract:MissingElectricityMarketOutput', ...
            'Electricity-market output directory was not found: %s', ...
            outputDirectory);
    end

    workbooks = dir(fullfile(outputDirectory, ...
        'Possible_Coalition_DER*_VPP*_*.xlsx'));
    candidates = repmat(struct('workbookPath', '', 'cfgPath', '', ...
        'runTag', '', 'derCount', 0, 'vppCount', 0, 'modified', 0), 0, 1);
    for index = 1:numel(workbooks)
        workbookCandidate = fullfile(workbooks(index).folder, ...
            workbooks(index).name);
        metadata = parseWorkbookMetadata(workbookCandidate);
        cfgCandidate = fullfile(outputDirectory, ...
            sprintf('cfg_%s.mat', metadata.runTag));
        if isfile(cfgCandidate)
            candidate = struct( ...
                'workbookPath', normalizePathInput( ...
                    workbookCandidate, 'workbookPath'), ...
                'cfgPath', normalizePathInput(cfgCandidate, 'cfgPath'), ...
                'runTag', metadata.runTag, ...
                'derCount', metadata.derCount, ...
                'vppCount', metadata.vppCount, ...
                'modified', workbooks(index).datenum);
            candidates(end + 1, 1) = candidate; %#ok<AGROW>
        end
    end
    if isempty(candidates)
        error('Contract_Info_Extract:NoMatchedExportPair', ...
            ['No runTag-matched Possible_Coalition_*.xlsx and ', ...
             'cfg_*.mat pair was found in %s.'], outputDirectory);
    end
    [~, latestIndex] = max([candidates.modified]);
    source = rmfield(candidates(latestIndex), 'modified');
    return
end

workbookPath = normalizePathInput(workbookPath, 'workbookPath');
if ~isfile(workbookPath)
    error('Contract_Info_Extract:WorkbookNotFound', ...
        'Coalition-profit workbook was not found: %s', workbookPath);
end
metadata = parseWorkbookMetadata(workbookPath);
if isempty(cfgPath)
    cfgPath = fullfile(fileparts(workbookPath), ...
        sprintf('cfg_%s.mat', metadata.runTag));
end
cfgPath = normalizePathInput(cfgPath, 'cfgPath');
if ~isfile(cfgPath)
    error('Contract_Info_Extract:ConfigurationSnapshotNotFound', ...
        'Configuration snapshot was not found: %s', cfgPath);
end

cfgRunTag = parseCfgRunTag(cfgPath);
if ~strcmp(metadata.runTag, cfgRunTag)
    error('Contract_Info_Extract:RunTagMismatch', ...
        'Workbook runTag "%s" does not match cfg runTag "%s".', ...
        metadata.runTag, cfgRunTag);
end
source = metadata;
source.workbookPath = workbookPath;
source.cfgPath = cfgPath;
end

function metadata = parseWorkbookMetadata(workbookPath)
[~, name, extension] = fileparts(workbookPath);
tokens = regexp([name, extension], ...
    '^Possible_Coalition_DER([0-9]+)_VPP([0-9]+)_(.+)\.xlsx$', ...
    'tokens', 'once');
if isempty(tokens)
    error('Contract_Info_Extract:InvalidWorkbookName', ...
        ['Workbook name must follow ', ...
         'Possible_Coalition_DER<DER>_VPP<VPP>_<runTag>.xlsx: %s'], ...
        workbookPath);
end
metadata.runTag = tokens{3};
metadata.derCount = str2double(tokens{1});
metadata.vppCount = str2double(tokens{2});
end

function runTag = parseCfgRunTag(cfgPath)
[~, name, extension] = fileparts(cfgPath);
tokens = regexp([name, extension], '^cfg_(.+)\.mat$', 'tokens', 'once');
if isempty(tokens)
    error('Contract_Info_Extract:InvalidConfigurationSnapshotName', ...
        'Configuration filename must follow cfg_<runTag>.mat: %s', cfgPath);
end
runTag = tokens{1};
end

function pathValue = normalizePathInput(value, argumentName)
if isstring(value) && isscalar(value)
    value = char(value);
end
if ~(ischar(value) && isrow(value) && ~isempty(strtrim(value)))
    error('Contract_Info_Extract:InvalidPath', ...
        '%s must be a nonempty character vector or string scalar.', ...
        argumentName);
end
pathValue = char(java.io.File(strtrim(value)).getCanonicalPath());
end

function [cfg, cfgSeed] = loadConfigurationSnapshot(cfgPath)
try
    snapshot = load(cfgPath);
catch exception
    error('Contract_Info_Extract:ConfigurationSnapshotReadFailed', ...
        'Unable to read configuration snapshot %s: %s', ...
        cfgPath, exception.message);
end
if ~isfield(snapshot, 'cfg')
    error('Contract_Info_Extract:MissingConfiguration', ...
        'Configuration snapshot %s does not contain variable cfg.', cfgPath);
end
if ~isfield(snapshot, 'cfgSeed') || ...
        ~(isnumeric(snapshot.cfgSeed) && isscalar(snapshot.cfgSeed) && ...
        isreal(snapshot.cfgSeed) && isfinite(snapshot.cfgSeed))
    error('Contract_Info_Extract:InvalidConfigurationSeed', ...
        'Configuration snapshot %s must contain a finite scalar cfgSeed.', ...
        cfgPath);
end
cfg = snapshot.cfg;
cfgSeed = double(snapshot.cfgSeed);
end

function validateSourceMetadata(source, schema)
if source.derCount ~= schema.derCount
    error('Contract_Info_Extract:DerCountMismatch', ...
        'Workbook name declares %d DERs, but cfg.VPP_List declares %d.', ...
        source.derCount, schema.derCount);
end
if source.vppCount ~= schema.vppCount
    error('Contract_Info_Extract:VppCountMismatch', ...
        'Workbook name declares %d VPPs, but cfg.vpp contains %d.', ...
        source.vppCount, schema.vppCount);
end
end

function derNames = deriveDerNames(vppList)
typePrefixes = {'WT', 'PV', 'TG', 'ESS', 'DR'};
derNames = cell(1, sum(vppList));
column = 1;
for typeIndex = 1:numel(typePrefixes)
    for memberIndex = 1:vppList(typeIndex)
        derNames{column} = sprintf('%s%d', ...
            typePrefixes{typeIndex}, memberIndex);
        column = column + 1;
    end
end
end

function schema = validateConfiguration(cfg)
if ~isstruct(cfg) || ~isscalar(cfg)
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'cfg must be a scalar struct returned by VPP_Info.');
end
requiredFields = {'VPP_List', 'vpp'};
if ~all(isfield(cfg, requiredFields))
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'cfg must contain fields {%s}.', strjoin(requiredFields, ', '));
end

vppList = cfg.VPP_List;
validateattributes(vppList, {'numeric'}, ...
    {'vector', 'numel', 5, 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'cfg.VPP_List');
vppList = double(vppList(:).');
derNames = deriveDerNames(vppList);

vppInput = cfg.vpp;
if ~isstruct(vppInput) || isempty(vppInput)
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'cfg.vpp must be a nonempty struct array.');
end
requiredVppFields = {'members', 'allocation_method', 'contract_length', ...
    'switching_factor', 'member_remain'};
if ~all(isfield(vppInput, requiredVppFields))
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'Each cfg.vpp entry must contain fields {%s}.', ...
        strjoin(requiredVppFields, ', '));
end

derCount = numel(derNames);
vppCount = numel(vppInput);
vpp = repmat(struct('members', [], 'allocationMethod', [], ...
    'contractLength', [], 'switchingFactor', [], 'memberRemain', []), ...
    1, vppCount);
for v = 1:vppCount
    members = vppInput(v).members;
    validateattributes(members, {'numeric'}, ...
        {'vector', 'nonempty', 'integer', 'positive', 'finite'}, ...
        mfilename, sprintf('cfg.vpp(%d).members', v));
    members = double(members(:).');
    if numel(unique(members)) ~= numel(members) || any(members > derCount)
        error('Contract_Info_Extract:InvalidVppMembers', ...
            'cfg.vpp(%d).members must be unique indices in 1:%d.', ...
            v, derCount);
    end

    allocationMethod = vppInput(v).allocation_method;
    if ~(isnumeric(allocationMethod) && isscalar(allocationMethod) && ...
            isfinite(allocationMethod) && allocationMethod == fix(allocationMethod))
        error('Contract_Info_Extract:InvalidAllocationMethod', ...
            'cfg.vpp(%d).allocation_method must be an integer.', v);
    end
    if ~ismember(allocationMethod, 1:3)
        error('Contract_Info_Extract:InvalidAllocationMethod', ...
            ['cfg.vpp(%d).allocation_method must be 1 (DP), ', ...
             '2 (Shapley), or 3 (Nucleolus).'], v);
    end

    contractLength = vppInput(v).contract_length;
    validateattributes(contractLength, {'numeric'}, ...
        {'scalar', 'integer', '>=', 2, '<=', 6, 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).contract_length', v));
    switchingFactor = vppInput(v).switching_factor;
    validateattributes(switchingFactor, {'numeric'}, ...
        {'scalar', 'nonnegative', 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).switching_factor', v));
    memberRemain = vppInput(v).member_remain;
    validateattributes(memberRemain, {'numeric'}, ...
        {'vector', 'integer', 'positive', 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).member_remain', v));
    memberRemain = double(memberRemain(:).');
    if numel(memberRemain) ~= numel(members)
        error('Contract_Info_Extract:MemberRemainCountMismatch', ...
            ['cfg.vpp(%d).member_remain must contain one value for ', ...
             'each configured member.'], v);
    end
    if any(memberRemain >= contractLength)
        error('Contract_Info_Extract:InvalidMemberRemain', ...
            ['cfg.vpp(%d).member_remain values must be integers in ', ...
             '1:(contract_length - 1) (1:%d).'], ...
            v, contractLength - 1);
    end

    vpp(v).members = members;
    vpp(v).allocationMethod = double(allocationMethod);
    vpp(v).contractLength = double(contractLength);
    vpp(v).switchingFactor = double(switchingFactor);
    vpp(v).memberRemain = memberRemain;
end

allMembers = [vpp.members];
if numel(unique(allMembers)) ~= numel(allMembers) || ...
        ~isequal(sort(allMembers), 1:derCount)
    error('Contract_Info_Extract:InvalidMemberPartition', ...
        'Configured historical memberships must partition DER indices 1:%d.', ...
        derCount);
end

schema.derNames = derNames;
schema.derCount = derCount;
schema.vppCount = vppCount;
schema.vpp = vpp;
schema.vppList = vppList;
end

function game = readCoalitionGame(workbookPath, derNames)
if isstring(workbookPath) && isscalar(workbookPath)
    workbookPath = char(workbookPath);
end
if ~(ischar(workbookPath) && ~isempty(strtrim(workbookPath)))
    error('Contract_Info_Extract:InvalidWorkbookPath', ...
        'workbookPath must be a nonempty character vector or string scalar.');
end
workbookPath = char(java.io.File(workbookPath).getCanonicalPath());
if ~isfile(workbookPath)
    error('Contract_Info_Extract:WorkbookNotFound', ...
        'Coalition-profit workbook was not found: %s', workbookPath);
end

try
    raw = readcell(workbookPath, 'Sheet', 1);
catch exception
    error('Contract_Info_Extract:WorkbookReadFailed', ...
        'Unable to read coalition-profit workbook %s: %s', ...
        workbookPath, exception.message);
end
if isempty(raw)
    error('Contract_Info_Extract:EmptyWorkbook', ...
        'Coalition-profit workbook contains no data: %s', workbookPath);
end

blank = cellfun(@isBlankCell, raw);
raw = raw(~all(blank, 2), :);
blank = cellfun(@isBlankCell, raw);
lastColumn = find(~all(blank, 1), 1, 'last');
raw = raw(:, 1:lastColumn);

expectedColumnCount = numel(derNames) + 1;
if size(raw, 2) ~= expectedColumnCount
    error('Contract_Info_Extract:UnexpectedColumnCount', ...
        'Expected %d populated columns but found %d in %s.', ...
        expectedColumnCount, size(raw, 2), workbookPath);
end
actualHeaders = cellfun(@normalizeTextScalar, raw(1, :), ...
    'UniformOutput', false);
expectedHeaders = [derNames, {'Expected_Profit'}];
if ~isequal(actualHeaders, expectedHeaders)
    error('Contract_Info_Extract:HeaderMismatch', ...
        'Expected headers {%s}; found {%s}.', ...
        strjoin(expectedHeaders, ', '), strjoin(actualHeaders, ', '));
end

profitByCoalition = containers.Map('KeyType', 'char', 'ValueType', 'double');
for row = 2:size(raw, 1)
    indicator = zeros(1, numel(derNames));
    for column = 1:numel(derNames)
        value = raw{row, column};
        if ~(isnumeric(value) && isscalar(value) && isfinite(value) && ...
                ismember(value, [0, 1]))
            error('Contract_Info_Extract:InvalidCoalitionIndicator', ...
                'Row %d, column %s must contain numeric 0 or 1.', ...
                row, derNames{column});
        end
        indicator(column) = double(value);
    end
    profit = raw{row, expectedColumnCount};
    if ~(isnumeric(profit) && isscalar(profit) && isfinite(profit))
        error('Contract_Info_Extract:InvalidProfit', ...
            'Row %d Expected Profit must be a finite numeric scalar.', row);
    end
    key = char(indicator + '0');
    if isKey(profitByCoalition, key)
        error('Contract_Info_Extract:DuplicateCoalition', ...
            'Coalition {%s} appears more than once in the workbook.', ...
            formatCoalition(find(indicator), derNames));
    end
    profitByCoalition(key) = double(profit);
end

game.profitByCoalition = profitByCoalition;
game.derCount = numel(derNames);
game.rowCount = profitByCoalition.Count;
game.workbookPath = workbookPath;
emptyKey = coalitionKey([], game.derCount);
if ~isKey(game.profitByCoalition, emptyKey)
    game.profitByCoalition(emptyKey) = 0;
end
end

function [historicalVpp, remainingPeriods, incumbentVpp] = ...
        deriveMembershipState(schema)
historicalVpp = zeros(schema.derCount, 1);
remainingPeriods = zeros(schema.derCount, 1);
for v = 1:schema.vppCount
    members = schema.vpp(v).members;
    historicalVpp(members) = v;
    remainingPeriods(members) = schema.vpp(v).memberRemain;
end
incumbentVpp = historicalVpp;
incumbentVpp(remainingPeriods == 0) = 0;
end

function result = allocateIncrement(game, members, standaloneProfit, ...
        allocationMethod, derNames, vppIndex)
grandIncrement = computeCoalitionIncrement(game, members, standaloneProfit, ...
    derNames, sprintf('prospective coalition of VPP %d', vppIndex));
localCount = numel(members);
if localCount > 20
    error('Contract_Info_Extract:AllocationCoalitionTooLarge', ...
        ['Exact allocation for VPP %d coalition {%s} requires 2^%d ', ...
         'subsets, which exceeds the supported limit.'], ...
        vppIndex, formatCoalition(members, derNames), localCount);
end
completeGame = buildCompleteIncrementGame(game, members, ...
    standaloneProfit, derNames, vppIndex);

switch allocationMethod
    case 1
        values = compute_dp(completeGame);
        methodAudit.name = 'DP';
    case 2
        values = New_Shapley(completeGame);
        methodAudit.name = 'Shapley';
    case 3
        values = compute_nucleolus(completeGame);
        methodAudit = struct();
        methodAudit.name = 'Nucleolus';
end

values = double(values(:));
if numel(values) ~= localCount || any(~isfinite(values)) || ...
        ~isreal(values)
    error('Contract_Info_Extract:InvalidAllocationResult', ...
        ['Allocation method %d returned an invalid result for VPP %d ', ...
         'coalition {%s}.'], allocationMethod, vppIndex, ...
        formatCoalition(members, derNames));
end
efficiencyResidual = sum(values) - grandIncrement;
if abs(efficiencyResidual) > numericalTolerance([values; grandIncrement])
    error('Contract_Info_Extract:AllocationEfficiencyViolation', ...
        ['Allocation for VPP %d coalition {%s} is inefficient by %.15g ', ...
         'per contract period.'], vppIndex, ...
        formatCoalition(members, derNames), efficiencyResidual);
end

result.members = members;
result.values = values;
result.grandIncrement = grandIncrement;
result.efficiencyResidual = efficiencyResidual;
result.methodAudit = methodAudit;
end

function completeGame = buildCompleteIncrementGame(game, members, ...
        standaloneProfit, derNames, vppIndex)
localCount = numel(members);
subsetCount = 2^localCount;
indicators = zeros(subsetCount, localCount);
masks = uint64((0:subsetCount - 1).');

% compute_dp expects conventional binary order with the final local player
% as the least-significant bit. New_Shapley and compute_nucleolus are
% row-order independent, so one canonical matrix serves all three methods.
for column = 1:localCount
    indicators(:, column) = double(bitget(masks, localCount - column + 1));
end

coalitionValues = zeros(subsetCount, 1);
for row = 2:subsetCount
    subsetMembers = members(logical(indicators(row, :)));
    coalitionValues(row) = computeCoalitionIncrement(game, ...
        subsetMembers, standaloneProfit, derNames, ...
        sprintf('allocation subset for VPP %d', vppIndex));
end
completeGame = [indicators, coalitionValues];
end

function increment = computeCoalitionIncrement(game, members, ...
        standaloneProfit, derNames, context)
if isempty(members)
    increment = 0;
    return
end
increment = lookupProfit(game, members, derNames, context) ...
    - sum(standaloneProfit(members));
end

function value = lookupProfit(game, members, derNames, context)
key = coalitionKey(members, game.derCount);
if ~isKey(game.profitByCoalition, key)
    error('Contract_Info_Extract:MissingCoalition', ...
        'Missing coalition {%s}, required for %s.', ...
        formatCoalition(members, derNames), context);
end
value = game.profitByCoalition(key);
end

function key = coalitionKey(members, derCount)
indicator = false(1, derCount);
indicator(members) = true;
key = char(double(indicator) + '0');
end

function text = formatCoalition(members, derNames)
if isempty(members)
    text = 'empty';
else
    text = strjoin(derNames(members), ', ');
end
end

function tolerance = numericalTolerance(values)
tolerance = 1e-9 * max(1, max(abs(values), [], 'all'));
end

function text = normalizeTextScalar(value)
if ischar(value)
    text = strtrim(value);
elseif isstring(value) && isscalar(value) && ~ismissing(value)
    text = strtrim(char(value));
else
    error('Contract_Info_Extract:InvalidTextValue', ...
        'Expected a nonmissing text scalar but found %s.', class(value));
end
end

function tf = isBlankCell(value)
tf = isempty(value) ...
    || (ischar(value) && isempty(strtrim(value))) ...
    || (isstring(value) && isscalar(value) ...
    && (ismissing(value) || strlength(strtrim(value)) == 0)) ...
    || (isnumeric(value) && isscalar(value) && isnan(value));
end
