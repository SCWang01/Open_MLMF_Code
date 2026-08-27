# Two-VPP alternating-optimization figure package

This package reproduces the two-VPP, two-DER case with alternating VPP best
responses. Both leader subproblems use YALMIP/Gurobi KKT reformulations with
Big-M complementarity constraints. The objective scan solves the same
regularized DER response model in a batch quadratic program; it is not produced
by an analytical clipping shortcut.

The figures follow the wide MATLAB reference style of the paper: Times New
Roman bold axes, boxed axes, two-direction grid, MATLAB blue curves, and
upper-right legends.

## Model and iteration settings

- Contract lengths: `L_1 = L_2 = 2`.
- Completed durations: `l_1^t = l_2^t = 1`.
- Switching costs: `C_1^t = 40`, `C_2^t = 35`.
- KKT switching terms after candidate-contract amortization: `40/2 = 20`
  and `35/2 = 17.5`.
- Per-period switching-cost factors: `gamma_1 = 40`, `gamma_2 = 35`.
- Stand-alone profits: `nu(1) = 30`, `nu(2) = 20`.
- Joint increment: `I_{1,2} = 100`; individual increments: `I_1 = I_2 = 50`.
- DER regularization: `epsilon = 0.1`.
- Initial strategy: `(x_1, x_2) = (0.1, 0.1)`.
- Update order: Gauss-Seidel, VPP 1 followed by VPP 2.
- Convergence tolerance: `1e-8`; maximum sweeps: `50`.

## Active MATLAB files

- `Main.m`: primary entry point for the complete workflow and final run summary.
- `plot_nonconcave_contract_case.m`: solve, CSV generation, and figure export
  workflow.
- `Functions/`: internal parameter, optimization, response, and data-generation
  functions. These files are called by the two entry points and are not meant
  to be run directly.

## Run

Requirements:

- MATLAB
- YALMIP on the MATLAB path
- Gurobi with a valid MATLAB license

```matlab
result = Main();
```

## Outputs

All outputs are written to `Figs/`:

- `Figure_Nonconcave.pdf`, `.png`, and `.svg`: optimized VPP 1 nonconcave
  objective slice.
- `Figure_Iteration_Convergence.pdf`, `.png`, and `.svg`: `x_1` and `x_2`
  across Gauss-Seidel sweeps.
- `objective_scan.csv`: `x1, fixed_x2, y12, y21, R1`.
- `iteration_history.csv`: iteration, strategies, responses, payoffs, step
  norm, solver code/status, and convergence flag.

## Default-parameter reference

With the supplied parameters, the current case produces:

| Sweep | `x_1` | `x_2` | `R_1` | `R_2` | Converged |
|---:|---:|---:|---:|---:|:---:|
| 0 | 0.100 | 0.100 | 50.0 | 45.0 | No |
| 1 | 0.648 | 0.598 | 104.8 | 94.8 | No |
| 2 | 0.648 | 0.598 | 104.8 | 94.8 | Yes |

This table is an informational reference only; these values are not hard-coded
as validation conditions. Parameters can be changed in
`Functions/nonconcave_contract_parameters.m` without modifying the workflow. If a trial
does not converge within `max_iterations`, the final state is still returned
and exported with `converged = false` after a MATLAB warning.
