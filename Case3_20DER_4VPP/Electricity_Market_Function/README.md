# Electricity_Market_Function

Supporting functions for stage 1 (electricity-market coalition-profit
evaluation) and the allocation rules used by stage 2:

- `Allocation_Function/` — profit-allocation rules: `compute_dp.m` (disruption
  propensity), `New_Shapley.m` (exact Shapley values), `compute_nucleolus.m`
  (least-core / nucleolus).
- `Large_Case_Optimization_Function/Large_Da_Considered_Demand.m` — two-stage
  stochastic day-ahead dispatch of one DER coalition; returns the expected
  profit used as the coalition value.
- `MLMF_Function/Export_Possible_Coalition.m` — exports the coalition-profit
  workbook (runTag-stamped) consumed by `Contract_Info_Extract.m`.
- `Optimization_Function/` — `data_definition_large.m` (system data), and
  `Member_Set_Generation.m` (admissible coalition enumeration).
- `Uncertain_Scenario/` — `Creating.m` builds the scenario parameters from the
  workbooks in `Dataset/` and `Used_Data/`.

Entry point for stage 1 is `../Electricity_Market.m`. See the case README for
the full pipeline.
