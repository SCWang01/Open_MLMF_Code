# Open_MLMF_Code

Code for the paper on **Multi-Leader Multi-Follower (MLMF) contract markets** among
Virtual Power Plants (VPPs): VPPs compete over profit-taking ratios `x_v` in a
contract market, while Distributed Energy Resources (DERs) respond by choosing
their VPP affiliation. The equilibrium is computed by ordered Gauss–Seidel
best-response iteration, with each leader problem reformulated as an MPEC
(KKT complementarity, solved with YALMIP + Gurobi).

## Repository layout

| Folder | Case | Scale | Main entry |
|---|---|---|---|
| `Case1_2VPP_2DER` | Two-VPP nonconcave contract case | 2 DERs, 2 VPPs | `Main.m` |
| `Case2_2VPP_5DER` | Two-VPP five-DER paper case | 5 DERs, 2 VPPs | `Gauss_Main.m` |
| `Case3_20DER_4VPP` | Large-scale case | 20 DERs, 4 VPPs | `Electricity_Market.m` → `Contract_Info_Extract.m` → `Gauss_Main.m` |

## Case descriptions

### Case1_2VPP_2DER
Minimal two-VPP / two-DER example. Alternating VPP best responses with
YALMIP/Gurobi KKT reformulations and Big-M complementarity. Produces the
nonconcave objective slice of VPP 1 and the Gauss–Seidel convergence figure.
Run `result = Main();` — everything (parameters, iteration, scan, figures)
is configured in `Functions/nonconcave_contract_parameters.m`.

### Case2_2VPP_5DER
Five-DER case (WT, PV, TG, ESS, DR) with two VPPs. Reads the per-contract-period
coalition-profit workbook in `Input_Electricity/`, builds the optimization
parameters via `Contract_Info_Extract.m` (with DP / Shapley allocation rules),
and runs the Gauss–Seidel iteration `Gauss_Main.m`. Plotting scripts
(`Heat_Iteration.m`, `Heat_DERs_NonConcave.m`, `Figure_Plot_Gauss.m`) reproduce
the paper figures from the saved solution in `Solution_Record/`.

### Case3_20DER_4VPP
Full large-scale pipeline in three stages:

1. **Electricity market** — `Electricity_Market.m` enumerates admissible DER
   coalitions and solves each coalition's two-stage stochastic dispatch problem
   (`Large_Da_Considered_Demand.m`) to obtain per-coalition expected profits;
   the VPP configuration is drawn reproducibly by `VPP_Info.m` / `Random_Split.m`
   (seed 42).
2. **Contract market parameters** — `Contract_Info_Extract.m` converts the
   coalition-profit workbook into the leader/follower optimization parameters
   (`Parameter.FV`, `CV`, `IV`, `Sc`, `Switching`), using DP, Shapley, or
   Nucleolus allocation.
3. **Iteration** — `Gauss_Main.m` runs the ordered Gauss–Seidel best-response
   iteration over all VPPs (`Contract_Market_Function/Sub_Agent.m`), and
   `Heat_DER_Iteration.m` plots the DER-affiliation heat map from the saved run.

Pre-computed inputs and outputs (so stage 2–3 can be run without re-solving the
electricity market) are included in `Electricity_Market_Output/` and
`Contract_Market_Input/`.

## Requirements

- MATLAB (R2021b or newer recommended; `exportgraphics`, `xline`/`yline` used)
- [YALMIP](https://yalmip.github.io/) on the MATLAB path
- [Gurobi](https://www.gurobi.com/) with a valid license and its MATLAB interface
  (nonconvex QCQP support, `NonConvex = 2`)

Check the installation in MATLAB:

```matlab
which sdpvar     % YALMIP
which gurobi     % Gurobi MATLAB interface
yalmiptest
```

## How to run

Each case folder is self-contained. `cd` into the case folder in MATLAB and run
the entry script/function listed in the table above, e.g.

```matlab
cd Case2_2VPP_5DER
Gauss_Main
```

Each case folder contains its own `README.md` with case-specific details,
model parameters, and the mapping between scripts and figures.

## Data provenance

- `Case1` — all parameters are defined in code; no external data.
- `Case2` — coalition profits in `Input_Electricity/Operation_Expected_Profit_Per_Period.xlsx`.
- `Case3` — scenario data in `Electricity_Market_Function/Uncertain_Scenario/`
  and the coalition-profit export in `Electricity_Market_Output/`. The VPP
  configuration is reproducible from seed 42 (`VPP_Info.m`, `Random_Split.m`).

## License

Released under the [MIT License](LICENSE).
