# Issue drafts for Vertigo.jl

Found with Vertigo bf376be, HiGHS.jl 1.29, Julia 1.12.2. Nothing was filed.

## 1. Branch-and-price keeps open nodes whose bound is above the incumbent

When a new incumbent is found, only `unbranchable_node_bounds` is filtered
(`_set_improving_incumbent!`, `src/BranchCutPrice/evaluator.jl`). The open nodes
that it dominates stay in `open_node_bounds` and in the container of the search.

Two consequences:

- Each dominated node is still popped, and column generation still starts on it.
- `best_dual_bound` is the minimum over the open nodes, so it can exceed the cost of
  the incumbent. The incumbent is then proved optimal, but the status is
  `TIME_LIMIT` or `NODE_LIMIT`.

**Reproduction** (from this demo, after `tools/fetch_instances.sh`): branch-and-price
on `F10`, best bound first, strong branching, 30 s. One run ended with
`TIME_LIMIT`, an incumbent of 31208 and `best_dual_bound = 31218.64`. The
optimum is 31208. Where the time runs out changes from run to run. On `tr6-15`,
after 30 s, 176 of the 235 open nodes had a bound above the incumbent.

**Expected**: with best bound first, the search stops as soon as the best open node
is dominated. In all cases, `best_dual_bound` is at most the incumbent in
minimization, and the status is `OPTIMAL` when they meet.

**In the demo**: `_capped_bound` in `run.jl` corrects the bound and the status. The
time spent on dominated nodes is not avoided.

## 2. The objective of a master LP without a solution is read without a check

`optimize_master_lp_problem!` (`src/ColGen/master_optimization.jl`) reads
`ObjectiveValue` right after `optimize!`, before the termination status. If the
solver returns no solution, the run dies with

    Result index of attribute MathOptInterface.ObjectiveValue(1) is out of bounds.
    There are currently 0 solution(s) in the model.

**Cause**: HiGHS itself fails on a warm-started master LP. At the crash, the status is
`OTHER_ERROR` ("There was an error calling optimize!"), without a primal or dual
solution. Calling `optimize!` again on the same model returns `OPTIMAL`, and so does a
fresh copy of the model. What fails inside HiGHS was not found.

**Reproduction** (from this demo, after `tools/fetch_instances.sh`): in `run.jl`, remove
`"simplex_strategy" => 4`, then run

```sh
julia --project=. run.jl instances/trigeiro/F2.json --time-limit 12
```

Failures on `F2`, 10 runs of 12 s for each setting of HiGHS, on a shared machine:

| Setting | Failures |
|---|---|
| default | 9 |
| `presolve = off` | 9 |
| `simplex_scale_strategy = 0` | 6 |
| `simplex_strategy = 4` (primal) | 0 |

**Expected**: the status is read first. On `OTHER_ERROR`, the LP is solved once more
from scratch before giving up, and the error names the status. The primal simplex may
also be a better default for a master: adding columns keeps the basis primal feasible.
On `F2`, the 10 runs explored 2610 nodes with it.

**In the demo**: `VERTIGO_HIGHS` in `run.jl` sets the primal simplex.

## 3. `primal_heuristic` only accepts a `Function`

A callable struct, natural for a heuristic that keeps a model between calls, is
refused with a `TypeError` unless it is declared `<: Function`.

**Reproduction**

```julia
struct Heuristic end
(::Heuristic)(x) = nothing
BranchCutPriceConfig(primal_heuristic = Heuristic())   # TypeError
```

**Expected**: any callable is accepted, as `set_pricer!` does for its pricing
function.

## 4. A time limit inside column generation can give a wrong `OPTIMAL`

When the deadline passes during Phase 0, `run!` (`src/ColGen/coluna.jl`) leaves its
loop before Phase 1. If artificial variables are still used and the last iteration
added no column, `new_output` (`src/ColGen/context.jl`) returns `master_infeasible`.
Only Phase 1 can prove that. The caller trusts the status:

- strong branching drops a node when both probes are "infeasible"
  (`run_branching_selection`);
- `evaluate!` cuts off an "infeasible" node before it looks at the time limit. This
  case was read in the code, not observed.

This is not #221, where the LP probes drop a node without any time limit.

The dropped node no longer counts in `best_dual_bound`. If it was the last one open, the
status is `OPTIMAL` with a wrong cost.

**Reproduction** (from this demo, after `tools/fetch_instances.sh`): in `run.jl`, pass
`branching_rules[settings.branching]` without `GuardedBranching`, and run the tests: "a node
is not dropped when the time is up" fails with `node_infeasible`. In whole runs on `F1`
with 50 time limits from 0.2 to 1.6 s, 2 ended with `OPTIMAL` and a cost of 40960. The
optimum is 40854. With `GuardedBranching`, none did.

**Expected**: a run stopped by the time before Phase 1 ends returns `time_limit`, and a
probe with this status does not count as infeasible.

**In the demo**: `branching/guarded_branching.jl` removes the deadline of column generation
after the root. The search still stops between two nodes.

## Already filed

- #221 (open): observed on this demo, without a time limit on column generation. On `F3`,
  in 70 s, the probes called 272 nodes infeasible. Column generation to its end, on both
  sides of one candidate, found 265 of them feasible, 264 with a bound below the published
  optimum. On `G30`, 12 of 12 were feasible, 4 with such a bound. No wrong final status was
  seen. Workaround in `branching/guarded_branching.jl`.
- #182 (open): reproduced. With a pricer, the first solution of a
  `primal_heuristic` throws a `MethodError`. Workaround at the end of
  `pricers/wagner_whitin.jl`.
- #159 (closed): checked. Only `y` is branched on, and the example is solved.
