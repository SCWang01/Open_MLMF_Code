function Member_Set = Member_Set_Generation(DER_Size, VPP_Size, Dict)
%MEMBER_SET_GENERATION Generate admissible DER membership combinations.
%   MEMBER_SET = MEMBER_SET_GENERATION(DER_SIZE, VPP_SIZE, DICT) returns an
%   DOUBLE matrix with DER_SIZE columns. DICT is a containers.Map whose keys
%   are the VPP indices 1:VPP_SIZE and whose values are vectors containing
%   the DER indices assigned to each VPP.
%
%   For every VPP, the function generates all nonempty subsets of its own
%   members. It then augments each such subset with one DER at a time from
%   outside that VPP. Duplicate rows are removed while preserving the
%   generation order.

    narginchk(3, 3);

    validateattributes(DER_Size, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
        mfilename, 'DER_Size', 1);
    validateattributes(VPP_Size, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
        mfilename, 'VPP_Size', 2);

    DER_Size = double(DER_Size);
    VPP_Size = double(VPP_Size);

    if DER_Size > 30
        error('Member_Set_Generation:DERSizeTooLarge', ...
            'DER_Size must not exceed 30.');
    end

    if ~isa(Dict, 'containers.Map')
        error('Member_Set_Generation:InvalidDictType', ...
            'Dict must be a containers.Map.');
    end

    if ~strcmp(Dict.KeyType, 'double')
        error('Member_Set_Generation:InvalidKeyType', ...
            'Dict keys must have type double.');
    end

    if Dict.Count ~= VPP_Size
        error('Member_Set_Generation:InvalidKeyCount', ...
            'Dict must contain exactly the keys 1:VPP_Size.');
    end

    memberLists = cell(1, VPP_Size);
    owner = zeros(1, DER_Size);

    for vppIndex = 1:VPP_Size
        if ~isKey(Dict, vppIndex)
            error('Member_Set_Generation:MissingVPPKey', ...
                'Dict is missing the key for VPP %d.', vppIndex);
        end

        members = Dict(vppIndex);
        if ~isnumeric(members) || isempty(members) || ~isvector(members) || ...
                ~isreal(members) || any(~isfinite(members(:))) || ...
                any(members(:) ~= fix(members(:)))
            error('Member_Set_Generation:InvalidMemberVector', ...
                ['The value for VPP %d must be a nonempty numeric vector ' ...
                 'of finite integer DER indices.'], vppIndex);
        end

        members = sort(double(members(:).'));
        if numel(members) > 10
            error('Member_Set_Generation:VPPSizeTooLarge', ...
                'VPP %d contains more than 10 DER members.', vppIndex);
        end
        if any(members < 1 | members > DER_Size)
            error('Member_Set_Generation:MemberOutOfRange', ...
                'VPP %d contains a DER index outside 1:DER_Size.', vppIndex);
        end
        if numel(unique(members)) ~= numel(members)
            error('Member_Set_Generation:DuplicateWithinVPP', ...
                'VPP %d contains a repeated DER index.', vppIndex);
        end
        if any(owner(members) ~= 0)
            repeatedDER = members(find(owner(members) ~= 0, 1));
            error('Member_Set_Generation:DERInMultipleVPPs', ...
                'DER %d is assigned to more than one VPP.', repeatedDER);
        end

        owner(members) = vppIndex;
        memberLists{vppIndex} = members;
    end

    if any(owner == 0)
        missingDERs = find(owner == 0);
        error('Member_Set_Generation:UnassignedDER', ...
            'Every DER must belong to exactly one VPP. Unassigned DER(s): %s.', ...
            mat2str(missingDERs));
    end

    rawRowCount = 0;
    for vppIndex = 1:VPP_Size
        memberCount = numel(memberLists{vppIndex});
        subsetCount = 2^memberCount - 1;
        rawRowCount = rawRowCount + ...
            (DER_Size - memberCount + 1) * subsetCount;
    end

    rawRows = zeros(rawRowCount, DER_Size, 'int8');
    nextRow = 1;

    for vppIndex = 1:VPP_Size
        members = memberLists{vppIndex};
        memberCount = numel(members);
        subsetCount = 2^memberCount - 1;

        subsetPatterns = zeros(subsetCount, memberCount, 'int8');
        subsetNumbers = (1:subsetCount).';
        for bitIndex = 1:memberCount
            subsetPatterns(:, bitIndex) = ...
                int8(bitget(subsetNumbers, bitIndex));
        end

        ownRows = zeros(subsetCount, DER_Size, 'int8');
        ownRows(:, members) = subsetPatterns;

        rowRange = nextRow:(nextRow + subsetCount - 1);
        rawRows(rowRange, :) = ownRows;
        nextRow = nextRow + subsetCount;

        outsideMembers = setdiff(1:DER_Size, members, 'stable');
        for outsideDER = outsideMembers
            rowRange = nextRow:(nextRow + subsetCount - 1);
            rawRows(rowRange, :) = ownRows;
            rawRows(rowRange, outsideDER) = 1;
            nextRow = nextRow + subsetCount;
        end
    end

    % YALMIP converts numeric factors to sparse matrices during sdpvar
    % multiplication. MATLAB sparse matrices do not accept integer input,
    % so expose the generated membership matrix as double.
    Member_Set = double(unique(rawRows, 'rows', 'stable'));
end
