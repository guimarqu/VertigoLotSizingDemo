# Agent report: lot sizing demo

Branch `bks-bench`, Vertigo `bf376be` (not modified), Julia 1.12.2, HiGHS.jl 1.29.1.
Tests: 796 of 796 pass.

## 1. Steps

| Step | Status | Notes |
|---|---|---|
| 0. Review and restructuring | done | `REVIEW.md`; the same values before and after are checked by a test |
| README, worked example | done | the plan of the example was also checked by hand |
| 1. Check of #159 | done | really fixed: the original code solves the example to optimality in 19 nodes |
| 2. Wagner-Whitin pricer | done | O(T²), equal to the MIP on 200 random subproblems; same root bound to 1e-6 on `quick` |
| 3. Instances and BKS | partial | 757 rows in `instances/bks.csv`, 81 with a value; no value found for the others |
| 4. Measures | done for bounds | final gaps and times wait for the full bench |
| 5. Bench | done | `quick` was run; `full` was only run with 9 s per instance, as a check |

Choices that differ from the prompt:

- The prompt asked for an assertion that setup costs are nonnegative. A branch `y ≥ 1` can
  make them negative, so the pricer handles this case exactly. It throws an error only on
  a negative production or stock cost.
- The subproblem of `model.jl` keeps the capacity of a period in `M`. The Wagner-Whitin
  pricer ignores it and solves a relaxation. The bound is valid, and was the same on `quick`.
- A primal heuristic was added (`heuristics/fix_setups.jl`). Without it, no solution was
  found on `tr6-30` in 30 s.
- `lotsizing.jl` and `tools/fetch_tr12-30.sh` were replaced by `run.jl` and
  `tools/fetch_instances.sh`. `toy_3x6.json` is now `example.json`.
- The instances are downloaded and not committed: their sources state no licence.

## 2. Quick results

300 s per instance, on a shared machine: the times are indicative.

| Instance | n × T | Status | Compact LP | Root DW | Bound | Cost | BKS | Gap | Gap to BKS | Nodes | Time |
|---|---|---|---|---|---|---|---|---|---|---|---|
| toy_3x6 | 3 × 6 | OPTIMAL | 728.5 | 985.0 | 1375.0 | 1375.0 | – | 0.00 % | – | 19 | 0.0 s |
| tr6-15 | 6 × 15 | OPTIMAL | 13023.8 | 37201.2 | 37721.0 | 37721.0 | 37721.0 | 0.00 % | 0.00 % | 1017 | 36.5 s |

## 3. Best known solutions

- With a source: 81, all published as optimal. `tr`: 6 (Miller, Nemhauser and Savelsbergh,
  2000). `G`: 6 (de Araujo et al., 2015). `F`: 69 (file `ls-trigeiro.solu` of GCG).
- Without: 676 (`E`, `W`, `X`, 65 of `G`, and `F43`). Their rows are empty. HiGHS finds
  37351.6 on `F43`, which is not a published value, so it is not in the file.
- Convention: HiGHS on the compact model gives the published optimum of `G30`, of `tr6-15`
  and of the 69 instances `F`.
- `tr6-15` is not `G30`, but `G30` with unit production times.

## 4. Limits of Vertigo

| Limit | Reference | In the demo |
|---|---|---|
| Methods missing for a heuristic solution with a pricer | #182, reproduced | end of `pricers/wagner_whitin.jl` |
| Dominated open nodes are kept, so the bound can exceed the cost | new, draft 1 | `_capped_bound` in `run.jl` |
| A failure of HiGHS on a master LP stops the run | new, draft 2 | primal simplex, `VERTIGO_HIGHS` in `run.jl` |
| `primal_heuristic` only accepts a `Function` | new, draft 3 | `FixSetups <: Function` |
| **Wrong bound or status when the time runs out inside column generation** | #227, observed | `branching/guarded_branching.jl`, `solve` and `solve_root` in `run.jl` |
| **Strong branching drops feasible nodes** | #221, observed on `F3` and `G30` | `branching/guarded_branching.jl` |

#227 and #221 are the serious ones, and they can affect **the other demos** that use strong branching
with a time limit. `F1` was reported optimal at 40960; its optimum is 40854.

For #227, a run whose root is cut by the limit now gives `TIME_LIMIT`, without bound or root LP, and
keeps its solution if it has one; `solve_root` then returns `nothing`. Column generation after the root
has no limit of its own any more: it had one, as long as the limit of the run. A test makes the
time run out in each pricing call of the root (costs above 10000): in 17 or 18 runs of 114, Vertigo itself
gives a bound of `Inf` on a feasible problem, and the demo never does. No root was cut in the
results of this report.

For #221, `GuardedBranching` branches on the most fractional setup when the rule calls a node
infeasible. On `F3`, the LP probes wrongly dropped 265 of 272 nodes in 70 s. The results here
were measured again with this guard: the bounds and optima did not change.
The guard has a cost on `F3`: no solution after 150 s, against 37742 in 45 s without it
(published optimum 37739). The bounds obtained without it cannot be trusted.

## 5. Full set

```sh
tools/fetch_instances.sh
JULIA_NUM_THREADS=1 julia --project=. tools/bench.jl --set full --threads 1 --time-limit 1800
```

76 instances: 6 `tr`, `G30` and 69 `F`. The worst case is 38 h. With 9 s per instance, 30 were
solved, so 23 h is a safer upper estimate; the real time should be lower, by how much is not known.

In this check with 9 s, no run failed, the 30 optima were the published ones, no bound was above a
published optimum, and `F3` had no solution. The mean gap to the BKS was 0.28 % (75 instances)
and the largest 4.62 %.

## 6. To check first

1. The slower search on `F3` since the guard for #221; a better fallback may fix it.
2. Whether other demos are affected by #227 and #221.
3. Draft 2: the cause inside HiGHS is unknown. The primal simplex had no failure in 10 runs on
   `F2` (the default: 9 of 10) nor in the checks of the full set, which is not a proof.
4. The source of the `F` optima is a file of a solver, not a paper. We reproduced them all.
5. The licence of the instances, before anyone commits them.
