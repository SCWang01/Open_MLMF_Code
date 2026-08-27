function [Parameter, audit] = Contract_Info_Extract(cfg, workbookPath)
%CONTRACT_INFO_EXTRACT Build contract-market optimization parameters.
%
%   [Parameter, audit] = Contract_Info_Extract(cfg, workbookPath) reads a
%   per-contract-period coalition-profit table and derives the parameters
%   consumed by the VPP and DER contract-market subproblems.
%
%   Parameter.FV        - D-by-V allocated coalition-profit increments.
%   Parameter.CV        - D-by-V per-period switching-cost deductions.
%   Parameter.IV        - 1-by-V current coalition-profit increments.
%   Parameter.Sc        - V-by-D signed contribution coefficients.
%   Parameter.Switching - V-by-D incumbent exit-compensation factors.
%
%   audit retains the positive domain quantities and intermediate values.
%   Coalition rows may be partial: only rows required by the configured
%   allocation methods must be present. Allocation method 3 (Nucleolus) is
%   intentionally rejected until its solver implementation is validated.

%% ---- Define inputs ---------------------------------------------------------
projectRoot = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(cfg)
    cfg = VPP_Info();
end
if nargin < 2 || isempty(workbookPath)
    workbookPath = fullfile(projectRoot, 'Input_Electricity', ...
        'Operation_Expected_Profit_Per_Period.xlsx');
end

%% ---- Validate --------------------------------------------------------------
schema = validateConfiguration(cfg);
game = readCoalitionGame(workbookPath, schema.derNames);

allocationDirectory = fullfile(projectRoot, 'Allocation_Function');
shapleyFunction = fullfile(allocationDirectory, 'New_Shapley.m');
if ~isfile(shapleyFunction)
    error('Contract_Info_Extract:MissingAllocationFunction', ...
        'Required Shapley implementation was not found: %s', shapleyFunction);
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
audit.profit_scale = 'per_contract_period';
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
audit.offer_definition = ...
    'q(d,v,x_v) = standalone_profit(d) + (1 - x_v) * FV(d,v)';
audit.has_negative_coalition_increment = any(coalitionIncrement < 0);
audit.has_negative_contribution = any(contribution(:) < 0);
audit.has_negative_individual_increment = any(individualIncrement(:) < 0);
audit.available_coalition_count = game.rowCount;
end

function schema = validateConfiguration(cfg)
if ~isstruct(cfg) || ~isscalar(cfg)
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'cfg must be a scalar struct returned by VPP_Info.');
end
requiredFields = {'der_names', 'vpp'};
if ~all(isfield(cfg, requiredFields))
    error('Contract_Info_Extract:InvalidConfiguration', ...
        'cfg must contain fields {%s}.', strjoin(requiredFields, ', '));
end

derNames = cfg.der_names;
if isstring(derNames)
    derNames = cellstr(derNames(:).');
end
if ~(iscell(derNames) && isvector(derNames) && ~isempty(derNames))
    error('Contract_Info_Extract:InvalidDerNames', ...
        'cfg.der_names must be a nonempty cell array or string vector.');
end
derNames = cellfun(@normalizeTextScalar, derNames, ...
    'UniformOutput', false);
if any(cellfun(@isempty, derNames)) || ...
        numel(unique(derNames, 'stable')) ~= numel(derNames)
    error('Contract_Info_Extract:InvalidDerNames', ...
        'cfg.der_names must contain unique nonempty names.');
end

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
    if allocationMethod == 3
        error('Contract_Info_Extract:UnsupportedNucleolus', ...
            ['cfg.vpp(%d) selects Nucleolus, whose current solver ', ...
             'implementation has not been validated.'], v);
    end
    if ~ismember(allocationMethod, [1, 2])
        error('Contract_Info_Extract:InvalidAllocationMethod', ...
            'cfg.vpp(%d).allocation_method must be 1 (DP) or 2 (Shapley).', v);
    end

    contractLength = vppInput(v).contract_length;
    validateattributes(contractLength, {'numeric'}, ...
        {'scalar', 'integer', 'positive', 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).contract_length', v));
    switchingFactor = vppInput(v).switching_factor;
    validateattributes(switchingFactor, {'numeric'}, ...
        {'scalar', 'nonnegative', 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).switching_factor', v));
    memberRemain = vppInput(v).member_remain;
    validateattributes(memberRemain, {'numeric'}, ...
        {'vector', 'integer', 'nonnegative', 'finite'}, mfilename, ...
        sprintf('cfg.vpp(%d).member_remain', v));
    memberRemain = double(memberRemain(:).');
    if numel(memberRemain) ~= numel(members)
        error('Contract_Info_Extract:MemberRemainCountMismatch', ...
            ['cfg.vpp(%d).member_remain must contain one value for ', ...
             'each configured member.'], v);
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
expectedHeaders = [derNames, {'Expected Profit'}];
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

switch allocationMethod
    case 1
        localContribution = zeros(numel(members), 1);
        coalitionProfit = lookupProfit(game, members, derNames, ...
            sprintf('prospective coalition of VPP %d', vppIndex));
        for index = 1:numel(members)
            d = members(index);
            localContribution(index) = coalitionProfit ...
                - lookupProfit(game, setdiff(members, d, 'stable'), ...
                derNames, sprintf('VPP %d prospective coalition without %s', ...
                vppIndex, derNames{d})) - standaloneProfit(d);
        end
        contributionTotal = sum(localContribution);
        tolerance = numericalTolerance([grandIncrement; localContribution]);
        if abs(contributionTotal) <= tolerance
            error('Contract_Info_Extract:DegenerateDpAllocation', ...
                ['DP contribution total is zero or numerically singular for ', ...
                 'VPP %d coalition {%s}.'], vppIndex, ...
                formatCoalition(members, derNames));
        end
        values = grandIncrement .* localContribution ./ contributionTotal;
    case 2
        localCount = numel(members);
        if localCount > 52
            error('Contract_Info_Extract:ShapleyCoalitionTooLarge', ...
                ['Exact Shapley bit masks support at most 52 members; ', ...
                 'VPP %d requires %d.'], vppIndex, localCount);
        end
        subsetCount = 2^localCount;
        if subsetCount > game.rowCount
            error('Contract_Info_Extract:MissingShapleyCoalitions', ...
                ['Exact Shapley allocation for VPP %d coalition {%s} ', ...
                 'requires %d subset rows, but the workbook contains ', ...
                 'only %d coalition rows in total.'], vppIndex, ...
                formatCoalition(members, derNames), subsetCount, ...
                game.rowCount);
        end
        indicators = zeros(subsetCount, localCount);
        coalitionValues = zeros(subsetCount, 1);
        masks = uint64((0:subsetCount - 1).');
        for column = 1:localCount
            indicators(:, column) = double(bitget(masks, column));
        end
        for row = 1:subsetCount
            subsetMembers = members(logical(indicators(row, :)));
            coalitionValues(row) = computeCoalitionIncrement(game, ...
                subsetMembers, standaloneProfit, derNames, ...
                sprintf('Shapley subset for VPP %d', vppIndex));
        end
        values = New_Shapley([indicators, coalitionValues]);
    otherwise
        error('Contract_Info_Extract:InvalidAllocationMethod', ...
            'Unsupported allocation method %g for VPP %d.', ...
            allocationMethod, vppIndex);
end

values = double(values(:));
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
end

function increment = computeCoalitionIncrement(game, members, ...
        standaloneProfit, derNames, context)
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
