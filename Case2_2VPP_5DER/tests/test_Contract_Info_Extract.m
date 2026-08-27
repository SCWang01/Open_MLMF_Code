function tests = test_Contract_Info_Extract
%TEST_CONTRACT_INFO_EXTRACT Verify contract-market parameter extraction.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
projectRoot = fileparts(fileparts(mfilename('fullpath')));
addpath(projectRoot);
testCase.TestData.ProjectRoot = projectRoot;
end

function testCurrentCaseMatchesPublishedParameters(testCase)
cfg = VPP_Info();
workbookPath = fullfile(testCase.TestData.ProjectRoot, 'Input_Electricity', ...
    'Operation_Expected_Profit_Per_Period.xlsx');

[Parameter, audit] = Contract_Info_Extract(cfg, workbookPath);

expectedFV = [
    1757.720202361772, 998.865735056061;
    482.461194607686, 227.398739189141;
    624.592434825332, 214.551483111798;
    1729.711060183899, 1036.561968405663;
    206.775515421325, 227.398739189140];
expectedIV = [4112.023697371005, 454.797478378279];
expectedContribution = [
    2119.726718212900, 574.254807070100, 753.228682422807, ...
    2085.949028823605, 229.991110458276;
    1829.394361913903, 454.797478378279, 284.846829582202, ...
    1790.905903175099, 454.797478378280];
expectedCV = [
    0, 100;
    100, 0;
    0, 200;
    0, 300;
    200, 0];
expectedSwitching = [
    500, 0, 500, 500, 0;
    0, 500, 0, 0, 500];

verifyEqual(testCase, Parameter.FV, expectedFV, 'AbsTol', 1e-8);
verifyEqual(testCase, Parameter.IV, expectedIV, 'AbsTol', 1e-8);
verifyEqual(testCase, audit.contribution, expectedContribution, ...
    'AbsTol', 1e-8);
verifyEqual(testCase, Parameter.CV, expectedCV, 'AbsTol', 1e-10);
verifyEqual(testCase, Parameter.Switching, expectedSwitching, ...
    'AbsTol', 1e-10);
verifyEqual(testCase, Parameter.Sc, expectedContribution .* [
    -1, 1, -1, -1, 1;
    1, -1, 1, 1, -1], 'AbsTol', 1e-8);
end

function testExpiredMemberHasNoIncumbentOrSwitchingCost(testCase)
cfg = currentConfiguration();
cfg.vpp(1).member_remain(1) = 0;
workbookPath = currentWorkbookPath(testCase);

[Parameter, audit] = Contract_Info_Extract(cfg, workbookPath);

verifyEqual(testCase, audit.incumbent_vpp(1), 0);
verifyEqual(testCase, audit.remaining_periods(1), 0);
verifyEqual(testCase, audit.switching_cost(1), 0);
verifyEqual(testCase, Parameter.CV(1, :), [0, 0]);
verifyEqual(testCase, Parameter.Switching(:, 1), [0; 0]);
verifyGreaterThan(testCase, Parameter.Sc(1, 1), 0);
end

function testRejectsUnvalidatedNucleolus(testCase)
cfg = currentConfiguration();
cfg.vpp(1).allocation_method = 3;

verifyError(testCase, ...
    @() Contract_Info_Extract(cfg, currentWorkbookPath(testCase)), ...
    'Contract_Info_Extract:UnsupportedNucleolus');
end

function testRejectsHeaderMismatch(testCase)
cfg = currentConfiguration();
cfg.der_names{1} = 'unexpected-name';

verifyError(testCase, ...
    @() Contract_Info_Extract(cfg, currentWorkbookPath(testCase)), ...
    'Contract_Info_Extract:HeaderMismatch');
end

function testRejectsDegenerateDpAllocation(testCase)
cfg = currentConfiguration();
cfg.vpp(1).members = 1;
cfg.vpp(1).member_remain = 1;
cfg.vpp(2).members = [2, 3, 4, 5];
cfg.vpp(2).member_remain = [1, 2, 3, 2];

verifyError(testCase, ...
    @() Contract_Info_Extract(cfg, currentWorkbookPath(testCase)), ...
    'Contract_Info_Extract:DegenerateDpAllocation');
end

function testDefaultConfigurationUsesCanonicalDerNames(testCase)
[Parameter, audit] = Contract_Info_Extract();

verifyEqual(testCase, audit.der_names, {'WT', 'PV', 'TG', 'ESS', 'DR'});
verifyEqual(testCase, Parameter.IV, ...
    [4112.023697371005, 454.797478378279], 'AbsTol', 1e-8);
end

function cfg = currentConfiguration()
cfg = VPP_Info();
end

function workbookPath = currentWorkbookPath(testCase)
workbookPath = fullfile(testCase.TestData.ProjectRoot, 'Input_Electricity', ...
    'Operation_Expected_Profit_Per_Period.xlsx');
end
