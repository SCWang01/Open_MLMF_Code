function cfg = VPP_Info(seed)
%VPP_INFO Single source of truth for the 25DER-case VPP configuration.
%
%   cfg = VPP_Info() returns a fully validated VPP configuration struct.
%   The per-VPP configuration (member partition and the four random
%   quantities below) is drawn by Random_Split and validated here.
%   cfg = VPP_Info(seed) uses the given RNG seed; the default is 42.
%
%     cfg.VPP_List  - DER type counts [WT, PV, TG, ESS, DR]. The total
%                     number of DER members is sum(cfg.VPP_List).
%     cfg.vpp       - 1xN struct array (one entry per VPP), the single
%                     source of truth. Each entry has fields:
%                       members           - DER member indices in this VPP
%                                           (random partition, ascending)
%                       allocation_method - 1 = DP, 2 = Shapley, 3 = Nucleolus
%                                           (per-VPP uniform random)
%                       contract_length   - contract length (periods),
%                                           per-VPP uniform random in 1:6
%                       switching_factor  - coalition-switching cost factor,
%                                           50*X with X per-VPP uniform in 5:15
%                       member_remain     - per-member "remain" values,
%                                           one per entry of members, uniform
%                                           in 1:(contract_length - 1)
%     cfg.coalition - containers.Map('KeyType','double','ValueType','any')
%                     mapping VPP index -> member indices. Derived from
%                     cfg.vpp; kept for Member_Set_Generation, which
%                     requires a Map.
%
%   All consistency checks (well-formedness and partition integrity) are
%   performed here, so a returned cfg is always valid. To change the case
%   structure, edit only VPP_List and vppSizes below; the random values
%   themselves are produced by Random_Split.

%% ---- Case structure (single source of truth) --------------------------------
% Edit together when the case changes. vppSizes must sum to sum(VPP_List).
VPP_List = [5,5,1,3,6];    % DER type counts [WT, PV, TG, ESS, DR]
vppSizes = [4,5,5,6];      % member count per VPP (<= 10 per Member_Set_Generation)

%% ---- Seed -------------------------------------------------------------------
if nargin < 1 || isempty(seed)
    seed = 42;
end
validateattributes(seed, {'numeric'}, ...
    {'scalar', 'integer', 'nonnegative', 'finite'}, mfilename, 'seed');
seed = double(seed);

%% ---- Case-structure validation ----------------------------------------------
% VPP_List: 5 nonnegative integer counts.
validateattributes(VPP_List, {'numeric'}, ...
    {'vector', 'numel', 5, 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'VPP_List');
VPP_List = double(VPP_List(:).');
memberCount = sum(VPP_List);

% vppSizes: positive integer group sizes that sum to memberCount and
% respect the 10-members-per-VPP cap of Member_Set_Generation.
validateattributes(vppSizes, {'numeric'}, ...
    {'vector', 'nonempty', 'integer', 'positive', 'finite'}, ...
    mfilename, 'vppSizes');
vppSizes = double(vppSizes(:).');
if sum(vppSizes) ~= memberCount
    error('VPP_Info:VppSizeSumMismatch', ...
        'sum(vppSizes) (%d) must equal sum(VPP_List) (%d).', ...
        sum(vppSizes), memberCount);
end
if any(vppSizes > 10)
    error('VPP_Info:VppTooLarge', ...
        ['Each VPP may contain at most 10 members ', ...
         '(Member_Set_Generation limit).']);
end

%% ---- Per-VPP definition (randomized by Random_Split) ------------------------
% Random_Split draws a random partition of 1:memberCount into groups sized
% vppSizes while ensuring every VPP contains at least two members in total
% from the first two resource types. It also draws allocation_method,
% contract_length, switching_factor, and member_remain. A private RNG stream
% seeded with `seed` keeps the result reproducible and leaves the global rng
% state untouched.
vpp = Random_Split(memberCount, vppSizes, VPP_List, seed);

%% ---- Validation ------------------------------------------------------------
vppCount = numel(vpp);
if vppCount == 0
    error('VPP_Info:NoVpp', 'At least one VPP must be defined.');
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
            clen == fix(clen) && clen >= 2 && clen <= 6)
        error('VPP_Info:InvalidContractLength', ...
            'vpp(%d).contract_length must be an integer in 2:6.', i);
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
    if any(~isfinite(mr)) || any(mr ~= fix(mr)) || ...
            any(mr < 1) || any(mr >= vpp(i).contract_length)
        error('VPP_Info:InvalidMemberRemain', ...
            ['vpp(%d).member_remain values must be integers in ', ...
             '1:(contract_length - 1) (1:%d).'], ...
            i, vpp(i).contract_length - 1);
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

% Resource-composition constraint: every VPP has at least two members in
% total from the first two resource types. These types occupy the first
% sum(VPP_List(1:2)) member indices by the case's member-index convention.
firstTwoCount = sum(VPP_List(1:2));
minimumFirstTwoPerVpp = 2;
for i = 1:vppCount
    countInFirstTwoTypes = sum(vpp(i).members <= firstTwoCount);
    if countInFirstTwoTypes < minimumFirstTwoPerVpp
        error('VPP_Info:InsufficientFirstTwoTypes', ...
            ['vpp(%d) contains %d members in total from the first two ', ...
             'resource types; at least %d are required.'], ...
            i, countInFirstTwoTypes, minimumFirstTwoPerVpp);
    end
end

%% ---- Derive coalition Map for legacy consumers -----------------------------
coalition = containers.Map('KeyType', 'double', 'ValueType', 'any');
for i = 1:vppCount
    coalition(i) = vpp(i).members;
end

%% ---- Assemble output -------------------------------------------------------
cfg.VPP_List  = VPP_List;
cfg.vpp       = vpp;
cfg.coalition = coalition;
end
