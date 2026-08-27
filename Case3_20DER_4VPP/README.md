# Case 3 — Large-Scale Case (20 DERs / 4 VPPs)

Three-stage pipeline for the large-scale MLMF contract-market case:
(1) electricity-market coalition-profit evaluation, (2) contract-market
parameter extraction, (3) Gauss–Seidel best-response iteration and figures.

## Requirements

- MATLAB (parallel pool recommended for stage 1)
- YALMIP on the MATLAB path
- Gurobi with a valid MATLAB license (`NonConvex = 2` for the leader MPECs)

## Pipeline

### Stage 1 — Electricity market: coalition profits

`Electricity_Market.m`

```text
VPP_Info.m / Random_Split.m (seed 42)  ──> cfg (random VPP partition, contracts)
data_definition_large.m + Uncertain_Scenario/  ──> Parameter (scenario data)
Member_Set_Generation.m  ──> admissible coalition list
parfor over coalitions: Large_Da_Considered_Demand.m  ──> per-coalition expected profit
Export_Possible_Coalition.m  ──> Electricity_Market_Output/Possible_Coalition_<runTag>.xlsx
                             + Electricity_Market_Output/cfg_<runTag>.mat
```

Stage 1 is computationally heavy (one two-stage stochastic dispatch problem per
coalition). The exported results of the paper run are already included, so
stages 2–3 can be run without repeating stage 1.

### Stage 2 — Contract-market parameters

`Contract_Info_Extract.m` (top-level function)

Reads the newest runTag-matched XLSX/MAT pair in `Electricity_Market_Output/`
(or accepts an explicit pair), computes the allocation-based increments
(DP / Shapley / Nucleolus via `Electricity_Market_Function/Allocation_Function/`),
and saves `Contract_Market_Input/Contract_Info_<runTag>.mat` containing
`Parameter` (`FV`, `CV`, `IV`, `Sc`, `Switching`), `audit`, `cfg`, `runTag`.

### Stage 3 — Iteration and figures

```text
Gauss_Main.m                     ordered Gauss–Seidel best responses over all 4 VPPs
  └─ Contract_Market_Function/Sub_Agent.m   per-VPP MPEC (YALMIP + Gurobi)
Heat_DER_Iteration.m             DER-affiliation heat map from Save_DER_Affiliation.mat
Figure_Plot/Decision_4VPP.m      decision trajectories from Save_Temp_20DER.mat
```

## Files

| Path | Purpose |
|---|---|
| `Electricity_Market.m` | Stage-1 entry point. |
| `VPP_Info.m`, `Random_Split.m` | Reproducible random VPP configuration (seed 42): partition, allocation methods, contract lengths, switching factors, remaining periods. |
| `Electricity_Market_Function/Optimization_Function/data_definition_large.m` | Physical/economic data of the 20-DER system; loads the scenario data via `Uncertain_Scenario/Creating.m`. |
| `Electricity_Market_Function/Optimization_Function/Member_Set_Generation.m` | Enumerates admissible coalitions (nonempty subsets per VPP plus one outside DER). |
| `Electricity_Market_Function/Large_Case_Optimization_Function/Large_Da_Considered_Demand.m` | Two-stage stochastic day-ahead dispatch of one coalition; returns the expected profit. |
| `Electricity_Market_Function/Uncertain_Scenario/` | Scenario construction (`Creating.m`) and data workbooks (`Dataset/`, `Used_Data/`). |
| `Electricity_Market_Function/MLMF_Function/Export_Possible_Coalition.m` | Exports the coalition-profit workbook with a unique runTag. |
| `Electricity_Market_Function/Allocation_Function/` | `compute_dp.m`, `New_Shapley.m`, `compute_nucleolus.m` — allocation rules used in stage 2. |
| `Electricity_Market_Output/` | Saved stage-1 output of the paper run (`Possible_Coalition_DER20_VPP4_2026_08_20_11_10_35_464.xlsx` + matching `cfg_*.mat`). |
| `Contract_Info_Extract.m` | Stage-2 entry point (also callable as `Contract_Market_Function/Contract_Info_Extract.m` in the source repo). |
| `Contract_Market_Input/Contract_Info_2026_08_20_11_10_35_464.mat` | Saved stage-2 output used by stage 3. |
| `Gauss_Main.m` | Stage-3 entry point: loads the newest `Contract_Info_*.mat` and runs the iteration. |
| `Contract_Market_Function/Sub_Agent.m` | One VPP best response: continuous-affiliation MPEC with KKT complementarity, solved with YALMIP + Gurobi; DER/VPP counts inferred from `Parameter.FV`. |
| `Contract_Market_Output/` | Saved iteration results: `Save_Temp_20DER.mat` (decision history) and `Save_DER_Affiliation.mat` (full affiliation logs for the heat map). |
| `Heat_DER_Iteration.m`, `Figure_Plot/Decision_4VPP.m` | Figure scripts for the saved runs. |
| `Figs/` | Paper figure of this case. |

## Run

Run the stages in order (each from this folder in MATLAB):

```matlab
% Stage 1 (heavy; results for the paper run are already provided)
Electricity_Market

% Stage 2 (uses the Electricity_Market_Output pair with the newest runTag)
run('Contract_Info_Extract.m')     % function call: Contract_Info_Extract;

% Stage 3
Gauss_Main          % writes Contract_Market_Output/Gauss_Main_<runTag>.mat
Heat_DER_Iteration  % reads Contract_Market_Output/Save_DER_Affiliation.mat -> Figs/
```

To skip stages 1–2, directly run stage 3: it loads the provided
`Contract_Market_Input/Contract_Info_2026_08_20_11_10_35_464.mat` (the newest
`Contract_Info_*.mat` in the folder).

## Case configuration

Defined in `VPP_Info.m` (seed 42): `VPP_List = [5, 5, 1, 3, 6]` (WT, PV, TG,
ESS, DR), four VPPs of sizes `[4, 5, 5, 6]`, each VPP's allocation method,
contract length (integer in 2:6), switching factor, and per-member remaining
periods drawn reproducibly by `Random_Split.m`. Every VPP contains at least two
members from the first two resource types.

Iteration settings in `Gauss_Main.m`: initial decisions `x = 0.5` for all VPPs,
DER regularization `epis = 0.1`, convergence threshold `1e-5`.
