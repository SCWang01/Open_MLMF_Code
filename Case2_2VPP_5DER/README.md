# Case 2 — Two-VPP / Five-DER Contract-Market Case

This case reproduces the paper's five-DER, two-VPP example (WT, PV, TG, ESS, DR
in two VPPs). Two VPP leaders compete over their profit-taking ratios
`x_1, x_2` in an ordered Gauss–Seidel best-response iteration; each leader
problem is an MPEC reformulated with KKT complementarity conditions (Big-M)
and solved with YALMIP + Gurobi.

## Requirements

- MATLAB
- YALMIP on the MATLAB path
- Gurobi with a valid MATLAB license

```matlab
which sdpvar   % YALMIP
which gurobi   % Gurobi MATLAB interface
```

## Pipeline

```text
VPP_Info.m ───────────────┐
                          ├─> Contract_Info_Extract.m ──> Parameter (+ audit)
Coalition-profit workbook ┘                                        │
                                                                   ▼
                                              Gauss_Main.m  (Gauss–Seidel)
                                               ├── Iteration_Function/Sub_Agent.m
                                               ├── Iteration_Function/Sub_VPP_1.m
                                               └── Iteration_Function/Sub_VPP_2.m
                                                                   │
                                        Solution_Record/Solution_For_Paper_MLMF_2VPP.mat
```

## Files

| File | Purpose |
|---|---|
| `VPP_Info.m` | Single source of truth for the VPP configuration: members, allocation rule (DP/Shapley), contract lengths, switching factors, remaining periods. |
| `Input_Electricity/Operation_Expected_Profit_Per_Period.xlsx` | Per-contract-period expected profit `nu(S)` for every coalition (0/1 indicator columns + `Expected Profit`). |
| `Contract_Info_Extract.m` | Builds and validates the optimization parameters `Parameter.FV / CV / IV / Sc / Switching` from the workbook; checks allocation efficiency. |
| `Allocation_Function/New_Shapley.m`, `compute_dp.m` | Profit-allocation rules (exact Shapley on bit masks; disruption-propensity DP). |
| `Iteration_Function/Sub_VPP_1.m`, `Sub_VPP_2.m` | Compact best-response MPECs of the two VPPs (structure reference). |
| `Iteration_Function/Sub_Agent.m` | Generalized best-response solver with conditional minimum-adjustment tie-breaking for multiple optimal `x`. |
| `Gauss_Main.m` | Entry point: runs the ordered Gauss–Seidel iteration and saves the history. |
| `Heat_Iteration.m` | DER-affiliation heat map over VPP update steps (uses the saved solution). |
| `Heat_DERs_NonConcave.m` | Affiliation probability as `x_1` varies with `x_2 = 0.1` (shows the nonconcavity of VPP 1's payoff). |
| `Figure_Plot_Gauss.m` | Decision-value trajectories of the two VPPs. |
| `tests/test_Contract_Info_Extract.m` | Unit test: the extracted parameters must match the published case parameters. |
| `Solution_Record/Solution_For_Paper_MLMF_2VPP.mat` | Saved iteration history (`storage`, `storage_y_1`, `storage_y_2`, ...) used by the plotting scripts. |
| `Figs/` | Paper figures generated from this case. |

## Run

```matlab
cd Case2_2VPP_5DER        % this folder
Gauss_Main                % runs the iteration (writes storage / storage_y_* / storage_obj_*)
```

Plotting scripts read `Solution_Record/Solution_For_Paper_MLMF_2VPP.mat` and
rebuild the parameters from the workbook:

```matlab
Heat_Iteration
Heat_DERs_NonConcave
Figure_Plot_Gauss
```

Run the unit test with:

```matlab
results = runtests('tests')
```

## Case configuration

Defined in `VPP_Info.m`:

| VPP | Members | Allocation | Contract length `L_v` | Switching factor `gamma_v` | Remaining periods |
|---|---|---|---|---|---|
| 1 | WT, TG, ESS | DP | 5 | 200 | 4, 2, 1 |
| 2 | PV, DR | Shapley | 4 | 250 | 2, 1 |

Iteration settings in `Gauss_Main.m`: initial strategies `x_1 = x_2 = 0.5`,
DER regularization `epsilon = 0.1`, convergence tolerance `1e-4`.
