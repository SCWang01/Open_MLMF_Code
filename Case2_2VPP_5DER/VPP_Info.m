function cfg = VPP_Info()
%VPP_INFO Single source of truth for the 5-DER-case VPP configuration.
%
%   cfg = VPP_Info() returns a fully validated VPP configuration struct:
%
%     cfg.VPP_List  - DER type counts [WT, PV, TG, ESS, DR]. The total
%                     number of DER members is sum(cfg.VPP_List).
%     cfg.der_names - Canonical DER names in global member-index order.
%     cfg.vpp       - 1xN struct array (one entry per VPP), the single
%                     source of truth. Each entry has fields:
%                       members           - DER member indices in this VPP
%                       allocation_method - 1 = DP, 2 = Shapley, 3 = Nucleolus
%                       contract_length   - contract length (periods)
%                       switching_factor  - coalition-switching cost factor
%                       member_remain     - remaining contract periods,
%                                           one per entry of members
%     cfg.coalition - containers.Map('KeyType','double','ValueType','any')
%                     mapping VPP index -> member indices. Derived from
%                     cfg.vpp; kept for Member_Set_Generation, which
%                     requires a Map.
%
%   All consistency checks (well-formedness and partition integrity) are
%   performed here, so a returned cfg is always valid. To change the case,
%   edit only DER_Names, VPP_List, and the vpp(i).* blocks below.

%% ---- DER type counts -------------------------------------------------------
% Edit together with the per-VPP blocks when the case changes.
%           WT, PV,TG,ESS,DR
VPP_List = [1, 1, 1, 1, 1];
DER_Names = {'WT', 'PV', 'TG', 'ESS', 'DR'};

%% ---- Per-VPP definition (single source of truth) ---------------------------
% Add one block per VPP; vpp(i) becomes coalition key i.
vpp = struct( ...
    'members',           {}, ...
    'allocation_method', {}, ...
    'contract_length',   {}, ...
    'switching_factor',  {}, ...
    'member_remain',     {});

% --- VPP 1 ---
vpp(1).members           = [1, 3, 4];
vpp(1).allocation_method = 1;      % DP
vpp(1).contract_length   = 5;
vpp(1).switching_factor  = 200;
vpp(1).member_remain     = [4, 2, 1];

% --- VPP 2 ---
vpp(2).members           = [2, 5];
vpp(2).allocation_method = 2;      % Shapley
vpp(2).contract_length   = 4;
vpp(2).switching_factor  = 250;
vpp(2).member_remain     = [2,1];

%% ---- Validation ------------------------------------------------------------
vppCount = numel(vpp);
if vppCount == 0
    error('VPP_Info:NoVpp', 'At least one VPP must be defined.');
end

% VPP_List: 5 nonnegative integer counts.
validateattributes(VPP_List, {'numeric'}, ...
    {'vector', 'numel', 5, 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'VPP_List');
VPP_List = double(VPP_List(:).');
memberCount = sum(VPP_List);

if ~(iscell(DER_Names) && isvector(DER_Names) && ...
        numel(DER_Names) == memberCount)
    error('VPP_Info:InvalidDerNames', ...
        'DER_Names must contain one name for each of the %d DER members.', ...
        memberCount);
end
DER_Names = cellfun(@(name) strtrim(char(string(name))), ...
    DER_Names(:).', 'UniformOutput', false);
if any(cellfun(@isempty, DER_Names)) || ...
        numel(unique(DER_Names, 'stable')) ~= memberCount
    error('VPP_Info:InvalidDerNames', ...
        'DER_Names must contain unique nonempty text values.');
end
% Per-VPP field checks.
expectedFields = {'members', 'allocation_method', 'contract_length', ...
    'switching_factor', 'member_remain'};
for i = 1:vppCount
    if ~isstruct(vpp(i)) || ~all(isfield(vpp(i), expectedFields))
        error('VPP_Info:InvalidVppEntry', ...
            'vpp(%d) must be a struct with fields {%s}.', ...
            i, strjoin(expectedFields, ', '));
    end

    members = vpp(i).members;
    validateattributes(members, {'numeric'}, ...
        {'vector', 'nonempty', 'integer', 'positive', 'finite'}, ...
        mfilename, sprintf('vpp(%d).members', i));
    if numel(unique(members)) ~= numel(members)
        error('VPP_Info:DuplicateMemberWithinVpp', ...
            'vpp(%d).members contains duplicate DER indices.', i);
    end
    vpp(i).members = double(members(:).');

    method = vpp(i).allocation_method;
    if ~(isnumeric(method) && isscalar(method) && isfinite(method) && ...
            method == fix(method) && ismember(method, 1:3))
        error('VPP_Info:InvalidAllocationMethod', ...
            ['vpp(%d).allocation_method must be 1 (DP), ', ...
             '2 (Shapley), or 3 (Nucleolus).'], i);
    end

    clen = vpp(i).contract_length;
    if ~(isnumeric(clen) && isscalar(clen) && isfinite(clen) && ...
            clen > 0 && clen == fix(clen))
        error('VPP_Info:InvalidContractLength', ...
            'vpp(%d).contract_length must be a positive integer.', i);
    end

    sf = vpp(i).switching_factor;
    if ~(isnumeric(sf) && isscalar(sf) && isfinite(sf) && sf >= 0)
        error('VPP_Info:InvalidSwitchingFactor', ...
            'vpp(%d).switching_factor must be a finite nonnegative scalar.', i);
    end

    mr = vpp(i).member_remain;
    if ~(isnumeric(mr) && isvector(mr))
        error('VPP_Info:InvalidMemberRemain', ...
            'vpp(%d).member_remain must be a numeric vector.', i);
    end
    if numel(mr) ~= numel(vpp(i).members)
        error('VPP_Info:MemberRemainCountMismatch', ...
            ['vpp(%d).member_remain must have one value per member ', ...
             '(expected %d, got %d).'], i, numel(vpp(i).members), numel(mr));
    end
    if any(~isfinite(mr)) || any(mr < 0) || any(mr ~= fix(mr))
        error('VPP_Info:InvalidMemberRemain', ...
            'vpp(%d).member_remain values must be nonnegative finite integers.', i);
    end
    vpp(i).member_remain = double(mr(:).');
end

% Partition integrity: every DER 1:memberCount assigned to exactly one VPP.
allMembers = [vpp.members];
if any(allMembers < 1) || any(allMembers > memberCount)
    error('VPP_Info:MemberIndexOutOfRange', ...
        'Member indices must lie in 1:sum(VPP_List) (1:%d).', memberCount);
end
if numel(unique(allMembers)) ~= numel(allMembers)
    error('VPP_Info:OverlappingVpps', ...
        'One or more DER members appear in more than one VPP.');
end
if ~isequal(sort(allMembers), 1:memberCount)
    error('VPP_Info:MissingCoalitionMembers', ...
        ['Every DER 1:sum(VPP_List) (1:%d) must be assigned to ', ...
         'exactly one VPP.'], memberCount);
end

%% ---- Derive coalition Map for legacy consumers -----------------------------
coalition = containers.Map('KeyType', 'double', 'ValueType', 'any');
for i = 1:vppCount
    coalition(i) = vpp(i).members;
end

%% ---- Assemble output -------------------------------------------------------
cfg.VPP_List  = VPP_List;
cfg.der_names = DER_Names;
cfg.vpp       = vpp;
cfg.coalition = coalition;
end
