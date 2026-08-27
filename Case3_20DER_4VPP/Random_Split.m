function vpp = Random_Split(memberCount, vppSizes, resourceCounts, seed)
%RANDOM_SPLIT Draw the randomized per-VPP configuration consumed by VPP_Info.
%
%   vpp = Random_Split(memberCount, vppSizes, resourceCounts, seed) returns
%   a 1xN struct array (N = numel(vppSizes), one entry per VPP) with fields:
%
%     members           - ascending DER indices. The DER set 1:memberCount
%                         is randomly partitioned into the groups vppSizes.
%                         Every group contains at least two members from the
%                         first two resource types in resourceCounts.
%     allocation_method - per-VPP uniform integer in {1,2,3}
%                         (1 = DP, 2 = Shapley, 3 = Nucleolus).
%     contract_length   - per-VPP uniform integer in 2:6.
%     switching_factor  - 50*X, with X a per-VPP uniform integer in 5:15
%                         (so the result lies in 250:50:750).
%     member_remain     - one uniform integer in 1:(contract_length - 1)
%                         per member of that VPP.
%
%   resourceCounts gives the member counts of the resource types in member
%   index order. Every draw comes from a private RandStream('mt19937ar',
%   'Seed', seed), so the result depends only on seed (default 42) and the
%   global rng state is left untouched. Inputs are validated lightly; the
%   returned struct is validated again by VPP_Info.

%% ---- Defaults ---------------------------------------------------------------
if nargin < 4 || isempty(seed)
    seed = 42;
end

%% ---- Light input validation -------------------------------------------------
validateattributes(memberCount, {'numeric'}, ...
    {'scalar', 'integer', 'positive', 'finite'}, mfilename, 'memberCount');
validateattributes(vppSizes, {'numeric'}, ...
    {'vector', 'nonempty', 'integer', 'positive', 'finite'}, ...
    mfilename, 'vppSizes');
validateattributes(resourceCounts, {'numeric'}, ...
    {'vector', 'nonempty', 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'resourceCounts');
validateattributes(seed, {'numeric'}, ...
    {'scalar', 'integer', 'nonnegative', 'finite'}, mfilename, 'seed');

memberCount = double(memberCount);
vppSizes = double(vppSizes(:).');
resourceCounts = double(resourceCounts(:).');
vppCount = numel(vppSizes);

if sum(vppSizes) ~= memberCount
    error('Random_Split:SizeSumMismatch', ...
        'sum(vppSizes) (%d) must equal memberCount (%d).', ...
        sum(vppSizes), memberCount);
end
if any(vppSizes > 10)
    error('Random_Split:VppTooLarge', ...
        ['Each group in vppSizes may contain at most 10 members ', ...
         '(Member_Set_Generation limit).']);
end
if numel(resourceCounts) < 2
    error('Random_Split:TooFewResourceTypes', ...
        'resourceCounts must define at least two resource types.');
end
if sum(resourceCounts) ~= memberCount
    error('Random_Split:ResourceCountSumMismatch', ...
        'sum(resourceCounts) (%d) must equal memberCount (%d).', ...
        sum(resourceCounts), memberCount);
end

minimumFirstTwoPerVpp = 2;
firstTwoCount = sum(resourceCounts(1:2));
if any(vppSizes < minimumFirstTwoPerVpp)
    error('Random_Split:VppTooSmallForFirstTwoTypes', ...
        ['Each VPP must have at least %d members to contain the required ', ...
         'combined number of members from the first two resource types.'], ...
        minimumFirstTwoPerVpp);
end
if firstTwoCount < minimumFirstTwoPerVpp * vppCount
    error('Random_Split:InsufficientFirstTwoTypes', ...
        ['The first two resource types contain %d members in total, but ', ...
         '%d VPPs require at least %d combined members each (%d total).'], ...
        firstTwoCount, vppCount, minimumFirstTwoPerVpp, ...
        minimumFirstTwoPerVpp * vppCount);
end

%% ---- Private reproducible RNG stream ----------------------------------------
stream = RandStream('mt19937ar', 'Seed', seed);

%% ---- Draw a constrained random member partition -----------------------------
% Reserve two randomly ordered members from the first two resource types for
% every VPP. Shuffle all unreserved members together and use them to fill the
% remaining capacity, so a VPP may receive more than the required minimum.
firstTwoMembers = randperm(stream, firstTwoCount);
reservedCount = minimumFirstTwoPerVpp * vppCount;
reservedMembers = reshape(firstTwoMembers(1:reservedCount), ...
    minimumFirstTwoPerVpp, vppCount).';

unreservedMembers = [firstTwoMembers((reservedCount + 1):end), ...
    (firstTwoCount + 1):memberCount];
if ~isempty(unreservedMembers)
    unreservedMembers = unreservedMembers( ...
        randperm(stream, numel(unreservedMembers)));
end

%% ---- Draw the other random quantities ---------------------------------------
allocationMethod = randi(stream, [1, 3], 1, vppCount);
contractLength  = randi(stream, [2, 6], 1, vppCount);
switchingX      = randi(stream, [5, 15], 1, vppCount);

%% ---- Assemble the per-VPP struct array --------------------------------------
vpp = struct( ...
    'members',           {}, ...
    'allocation_method', {}, ...
    'contract_length',   {}, ...
    'switching_factor',  {}, ...
    'member_remain',     {});

offset = 0;
for v = 1:vppCount
    remainingCapacity = vppSizes(v) - minimumFirstTwoPerVpp;
    group = [reservedMembers(v, :), ...
        unreservedMembers(offset + (1:remainingCapacity))];
    vpp(v).members           = sort(group);
    vpp(v).allocation_method = allocationMethod(v);
    vpp(v).contract_length   = contractLength(v);
    vpp(v).switching_factor  = 50 * switchingX(v);
    vpp(v).member_remain     = randi(stream, ...
        [1, contractLength(v) - 1], 1, vppSizes(v));
    offset = offset + remainingCapacity;
end
end
