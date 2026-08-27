function [outputFile, runTag] = Export_Possible_Coalition(Possible_Coalition, VPP_List, coalitionCount, label, outputDirectory)
%EXPORT_POSSIBLE_COALITION Export coalition membership and expected profit.
%
%   [OUTPUT_FILE, RUN_TAG] = EXPORT_POSSIBLE_COALITION(..., OUTPUT_DIRECTORY)
%   writes the workbook into OUTPUT_DIRECTORY (created when missing) instead
%   of the default <Electricity_Market_Function>/Possible_Storage. RUN_TAG is
%   a unique timestamp-based identifier shared with companion output files.

validateattributes(Possible_Coalition, {'numeric'}, ...
    {'2d', 'real', 'finite'}, mfilename, 'Possible_Coalition', 1);
validateattributes(VPP_List, {'numeric'}, ...
    {'vector', 'numel', 5, 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'VPP_List', 2);
validateattributes(coalitionCount, {'numeric'}, ...
    {'scalar', 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'coalitionCount', 3);

if isstring(label) && isscalar(label)
    label = char(label);
elseif ~(ischar(label) && isrow(label))
    error('Export_Possible_Coalition:InvalidLabel', ...
        'label must be a nonempty character vector or string scalar.');
end

label = strtrim(label);
if isempty(label)
    error('Export_Possible_Coalition:InvalidLabel', ...
        'label must not be empty.');
end
if ~isempty(regexp(label, '[<>:"/\\|?*]', 'once'))
    error('Export_Possible_Coalition:InvalidLabel', ...
        'label contains a character that is not valid in a file name.');
end

if nargin < 5 || isempty(outputDirectory)
    projectRoot = fileparts(fileparts(mfilename('fullpath')));
    outputDirectory = fullfile(projectRoot, 'Possible_Storage');
elseif isstring(outputDirectory) && isscalar(outputDirectory)
    outputDirectory = char(outputDirectory);
end
if ~(ischar(outputDirectory) && isrow(outputDirectory)) || ...
        isempty(strtrim(outputDirectory))
    error('Export_Possible_Coalition:InvalidOutputDirectory', ...
        ['outputDirectory must be a nonempty character vector or ', ...
         'string scalar.']);
end
outputDirectory = strtrim(outputDirectory);

VPP_List = double(VPP_List(:).');
memberCount = sum(VPP_List);
expectedColumnCount = memberCount + 1;
if size(Possible_Coalition, 2) ~= expectedColumnCount
    error('Export_Possible_Coalition:ColumnCountMismatch', ...
        ['Possible_Coalition must have sum(VPP_List) member columns ', ...
         'plus one Expected_Profit column. Expected %d columns, got %d.'], ...
        expectedColumnCount, size(Possible_Coalition, 2));
end

typePrefixes = {'WT', 'PV', 'TG', 'ESS', 'DR'};
variableNames = cell(1, expectedColumnCount);
columnIndex = 1;
for typeIndex = 1:numel(typePrefixes)
    for memberIndex = 1:VPP_List(typeIndex)
        variableNames{columnIndex} = sprintf('%s%d', ...
            typePrefixes{typeIndex}, memberIndex);
        columnIndex = columnIndex + 1;
    end
end
variableNames{end} = 'Expected_Profit';

outputTable = array2table(double(Possible_Coalition), ...
    'VariableNames', variableNames);

if ~isfolder(outputDirectory)
    [created, message] = mkdir(outputDirectory);
    if ~created
        error('Export_Possible_Coalition:CreateDirectoryFailed', ...
            'Could not create output directory "%s": %s', ...
            outputDirectory, message);
    end
end

baseRunTag = char(datetime('now', 'Format', 'yyyy_MM_dd_HH_mm_ss_SSS'));
runTag = baseRunTag;
collisionIndex = 0;
while true
    fileName = sprintf('%s_DER%d_VPP%d_%s.xlsx', ...
        label, memberCount, coalitionCount, runTag);
    outputFile = fullfile(outputDirectory, fileName);
    cfgFile = fullfile(outputDirectory, sprintf('cfg_%s.mat', runTag));
    if ~isfile(outputFile) && ~isfile(cfgFile)
        break
    end
    collisionIndex = collisionIndex + 1;
    runTag = sprintf('%s_%02d', baseRunTag, collisionIndex);
end

writetable(outputTable, outputFile, 'WriteMode', 'replacefile');
end
