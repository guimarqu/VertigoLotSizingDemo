# Review of the demo before restructuring

Commit reviewed: `588a986`. Vertigo `bf376be`, Julia 1.12.2, HiGHS.jl 1.29. Nothing is fixed here.

## README commands, run again

| Command | README says | Measured |
|---|---|---|
| `lotsizing.jl instances/toy_3x6.json`, compact LP | 728.54 | 728.5446 |
| same, root column generation | 985.0 | 984.99999975 |
| same, compact optimum | 1375 | 1375 |
| same, branch-and-price | 10 000 nodes, about 12 min, no incumbent, disagrees | **OPTIMAL, 1375, 19 nodes, 3.2 s**, exit code 0 |
| `tools/fetch_tr12-30.sh` | writes `instances/tr12-30.json` | works: 12 items, 30 periods |

`lotsizing.jl instances/tr12-30.json` was not run: the README announces no value,
and the script first solves the compact MIP without a time limit.

## Findings

| # | Class | Point |
|---|---|---|
| 1 | bug (README) | "Known limits" is wrong now. Vertigo.jl#159 is closed, and the toy is solved to optimality. |
| 2 | bug (README) | "The pricing is a single-item *uncapacitated* lot sizing problem" does not match the code. `big_m` holds the capacity of the period, so one item cannot produce more than one period allows. The subproblem is capacitated when that bound is below the remaining demand, as for items of `toy_3x6`. |
| 3 | debt | No time limit and no thread setting, for HiGHS or Vertigo. The script cannot be used on `tr12-30`. |
| 4 | debt | The solution is never checked. Only its value is compared, and only with a MIP solved to optimality each time. |
| 5 | debt | No test. |
| 6 | debt | `compact_model` sets the solver, so the model is not solver-free. |
| 7 | debt | `lotsizing.jl` mixes instance type, reader, model, decomposition and command line. |
| 8 | debt | The MIPLIB download is not checked against a `sha256`. |
| 9 | debt | `MathOptInterface` is a dependency that no file uses. |
| 10 | debt | `from_mps.jl` runs `main(ARGS)` on `include`, so it cannot be tested. |
| 11 | cosmetic | The stock before the first period is a ternary inside the balance constraint. |
| 12 | cosmetic | `setup` is the name of a constraint here and of a DML annotation in Vertigo. The README has to explain it. |
| 13 | cosmetic | The README gives no optimal plan for the toy and no mathematical formulation. |

Dead code: none besides the dependency of point 9.

Workarounds: none in the code. The only one is the limit announced for #159, no longer needed.
