# Vertigo lot sizing demo

Branch-and-price for multi-item capacitated lot sizing with setup times (CLST)
with [Vertigo.jl](https://github.com/nablarise/Vertigo.jl), measured against the
published optima of the instances of Trigeiro, Thomas and McClain (1989).

## The problem

A factory makes several items on one machine, over a horizon of a few weeks. Each
item has a known demand in each period, which must be delivered on time. Making
something early costs stock. Making it in small batches costs setups, and each
setup also takes machine time. The machine has a limited time per period, shared by
all the items. The goal is to meet the demand at the lowest setup and stock cost.

Data: demand `d[i,t]`, capacity `C[t]`, unit production time `a[i]`, setup time
`st[i]`, setup cost `f[i]`, holding cost `h[i]`. Variables: production `x[i,t]`,
stock at the end of the period `s[i,t]`, setup `y[i,t]`.

```math
\begin{aligned}
\min\ & \sum_{i,t} f_i\, y_{it} + h_i\, s_{it} \\
\text{s.t. } & s_{i,t-1} + x_{it} - s_{it} = d_{it} && \forall i, t \quad (s_{i0} = 0)\\
& x_{it} \le M_{it}\, y_{it} && \forall i, t \\
& \sum_i a_i\, x_{it} + st_i\, y_{it} \le C_t && \forall t \\
& x, s \ge 0,\quad y \in \{0, 1\}
\end{aligned}
```

with `M[i,t] = min(d[i,t] + … + d[i,T], (C[t] - st[i]) / a[i])`. There is no backlog,
no overtime, no initial stock and no production cost.

## An example

`instances/example.json` (`toy_3x6`) has 3 items and 6 periods of capacity 90. A unit
takes 1 unit of time.

| Item | Setup time | Setup cost | Holding cost | Demand, periods 1 to 6 |
|---|---|---|---|---|
| 1 | 10 | 100 | 1 | 0, 40, 30, 0, 50, 20 |
| 2 | 15 | 150 | 2 | 20, 0, 40, 30, 0, 40 |
| 3 | 10 | 80 | 1 | 30, 20, 0, 40, 30, 0 |

An optimal plan costs **1375**. The table gives the production, and the stock left
at the end of the period in parentheses when there is some.

| Period | 1 | 2 | 3 | 4 | 5 | 6 | Cost |
|---|---|---|---|---|---|---|---|
| Item 1 | – | 45 (5) | 25 | – | 50 | 20 | 4 × 100 + 5 = 405 |
| Item 2 | 20 | – | 40 | 30 | – | 40 | 4 × 150 = 600 |
| Item 3 | 40 (10) | 25 (15) | – (15) | 35 (10) | 20 | – | 4 × 80 + 50 = 370 |
| Time used | 85 | 90 | 90 | 90 | 90 | 85 | |

In period 2, for instance, the time used is 45 + 10 for item 1 and 25 + 10 for item 3.

| Bound or value | |
|---|---|
| Linear relaxation of the compact model | 728.54 |
| Column generation, root node | 985 |
| Optimum | 1375 |

```sh
julia --project=. run.jl instances/example.json --check
```

`--check` also solves the compact model with HiGHS, and fails if the optima differ.

## The model

From `model.jl`:

```julia
@variable(model, x[i in items, t in periods] >= 0)    # units of i produced in t
@variable(model, s[i in items, t in periods] >= 0)    # units of i in stock at the end of t
@variable(model, y[i in items, t in periods], Bin)    # whether i is set up in t
@constraint(model, balance[i in items, t in periods],
    (t == 1 ? 0.0 : s[i, t-1]) + x[i, t] - s[i, t] == d[i, t])
@constraint(model, setup[i in items, t in periods], x[i, t] <= M(i, t) * y[i, t])
@constraint(model, capa[t in periods],
    sum(a[i] * x[i, t] + st[i] * y[i, t] for i in items) <= C[t])

decomposition, _ = @dantzig_wolfe model begin
    x[i, _] => subproblem(i)
    s[i, _] => subproblem(i)
    y[i, _] => subproblem(i)
    balance[i, _] => subproblem(i)
    setup[i, _] => subproblem(i)
    capa[_] => master()
end
```

- A **column** is the production plan of one item over the whole horizon. The master
  picks one plan per item, or a mix of plans, within the capacity.
- The **pricing** of an item is a lot sizing problem for that item alone, where the
  time of each period has a price.
- The root bound is the Lagrangian bound that Trigeiro et al. compute by relaxing the
  capacity.
- Branching is on the setups `y`. The branching rows stay in the master, so the pricing
  problem keeps its structure.

The constraint `setup` is not the `setup()` annotation of Vertigo, which marks the
variable that opens a copy of a subproblem. Here each item always has one plan.

## The pricer

With the dual `π[t] ≤ 0` of the capacity of period `t`, the subproblem of item `i` has
the costs

```math
p'_t = -a_i \pi_t, \qquad f'_t = f_i - st_i \pi_t, \qquad h_i .
```

Production and stock costs are nonnegative, so some optimal plan produces only when
the stock is empty. With `G(t)` the best cost of the periods `t` to `T` without
initial stock, the dynamic program of Wagner and Whitin is

```math
G(T+1) = 0, \qquad
G(t) = \min_{k \ge t}\ f'_t + \sum_{j=t}^{k} \Big(p'_t + \sum_{u=t}^{j-1} h_i\Big) d_{ij} + G(k+1),
```

with also `G(t) = G(t+1)` if `d[i,t] = 0`. It takes **O(T²)** per item.

Two details matter:

- **Negative setup costs.** After a branch `y[i,t] ≥ 1`, the dual of the branching row
  can make `f'_t` negative. The setup is then paid in every plan, used or not, and the
  dynamic program sees a cost of 0. The result stays exact. Only a negative production or
  stock cost would break the argument, and the pricer throws an error in that case.
- **The capacity in `M`.** The subproblem of `model.jl` also limits the production of
  one period to what fits in it. The pricer ignores this limit, so it solves a
  relaxation. Its bound is valid, and the capacity rows of the master forbid the plans
  concerned in any integer solution. The root bound is the same with both pricers on
  the instances `quick`, which a test checks to 1e-6.

| File | What it does | Reference |
|---|---|---|
| `pricers/wagner_whitin.jl` | exact pricer, O(T²) | Wagner and Whitin, *Management Science* 5(1), 1958 |
| `heuristics/fix_setups.jl` | fixes the setups the master has settled, and optimizes the rest with HiGHS, 5 s at most | a relax-and-fix idea; see Pochet and Wolsey, *Production Planning by Mixed Integer Programming*, 2006 |

`branching/guarded_branching.jl` wraps the branching rule of Vertigo, for the reason given in
"Known limits". There are no cuts.

## Run

Requirements: Julia 1.11 or later, and a checkout of Vertigo.jl in `../Vertigo`.

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. run.jl instances/example.json --check
tools/fetch_instances.sh                                 # the Trigeiro instances
julia --project=. run.jl instances/trigeiro/tr6-15.json --time-limit 300
julia --project=. test/runtests.jl
julia --project=. tools/bench.jl --set quick
```

`run.jl --help` lists the options: pricer, smoothing, search, branching, heuristic.

## Instances and BKS

`tools/fetch_instances.sh` downloads the instances, checks their `sha256` and converts
them to JSON. They are not committed, because their sources state no licence.

| Set | Instances | Items × periods | Published optimum |
|---|---|---|---|
| `tr` | 6, LOTSIZELIB | 6 to 24 × 15 or 30 | 6 |
| `F` | 70 | 6 × 15 | 69, all but F43 |
| `G` | 71 | 6 to 24 × 15 or 30 | 6, of which 5 are also `tr` instances |
| `E`, `W`, `X` | 58, 12, 540 | 6 × 15, 4 or 8 × 15, 10 to 30 × 20 | none found |

- **Source of the data**: the [test sets of C. Sürie](https://suerie.de/testsets/clspl/),
  751 instances of Trigeiro et al. `tr12-30` also comes from
  [MIPLIB 2017](https://miplib.zib.de/instance_details_tr12-30.html). A test checks
  that it equals `G69`.
- **Names**: `tr6-30`, `tr12-15`, `tr12-30`, `tr24-15` and `tr24-30` are `G62`, `G53`,
  `G69`, `G57` and `G72`. `tr6-15` is **not** `G30`: it is `G30` with a production time of
  1 for every item, called `G30b` in the literature. Their optima are 37721 and 37809.
- **Sources of the optima**: `instances/bks.csv` gives one for each value.
  - `tr`: Miller, Nemhauser and Savelsbergh, CORE discussion paper 2000/39, table 1.
  - `G`: de Araujo et al., *INFORMS Journal on Computing* 27(3), 2015, table 5a.
  - `F`: the file `ls-trigeiro.solu` of the solver GCG.
- **Convention**: setup and holding costs only, no production cost, no overtime. It is the
  one of the published values: HiGHS finds the published optimum of `G30`, of `tr6-15` and
  of the 69 instances `F` with the compact model of this demo.
- For the instances `X`, de Araujo et al. (table 6) only publish mean gaps by group, so
  there is no value to compare with instance by instance.

An instance is a JSON object. Per-period arrays have one value per period, and per-item
arrays one value per item; `demand` has one array of periods per item.

## Results

Machine: Cortex-X925 and A725, 119 GiB; Julia 1.12.2, HiGHS.jl 1.29.1, Vertigo `bf376be`,
one thread.

Bounds and published optima. `LB₀` is the bound that Miller et al. get with all the
(l, S) inequalities. Our root bound should be equal to it, and it is.

| Instance | n × T | Compact LP | LB₀ | Root DW | Published optimum | Root gap | Source |
|---|---|---|---|---|---|---|---|
| tr6-15 | 6 × 15 | 13023.8 | 37201 | 37201.2 | 37721 | 1.38 % | Miller et al., table 1 |
| tr6-30 | 6 × 30 | 16530.2 | 60946 | 60946.2 | 61746 | 1.30 % | Miller et al., table 1 |
| tr12-15 | 12 × 15 | 24738.5 | 73848 | 73848.0 | 74634 | 1.05 % | Miller et al., table 1 |
| tr12-30 | 12 × 30 | 29179.9 | 130177 | 130177.2 | 130596 | 0.32 % | Miller et al., table 1 |
| tr24-15 | 24 × 15 | 43021.4 | 136366 | 136365.7 | 136509 | 0.10 % | Miller et al., table 1 |
| tr24-30 | 24 × 30 | 57136.1 | 287753 | 287753.3 | 287929 | 0.06 % | Miller et al., table 1 |
| G30 | 6 × 15 | 13037.1 | – | 37103.1 | 37809 | 1.87 % | de Araujo et al., table 5a |

On the 69 instances `F` with a published optimum (source: GCG), the root gap is 1.85 % on average
and 8.41 % at most. The gap of the compact LP is 65 % on average. Both gaps are
relative to the published optimum.

Branch-and-price, 1800 s per instance:

| Set | Solved | Gap | Gap to BKS | Time |
|---|---|---|---|---|
| `tr` | pending full bench | pending full bench | pending full bench | pending full bench |
| `G30` and `F` | pending full bench | pending full bench | pending full bench | pending full bench |

Before the full bench, two checks were made. On `tr6-15`, branch-and-price proves the
published optimum within the 300 s of the set `quick`. With 9 s per instance on the whole
set, no bound was above a published optimum, and no solution was below one.

The decomposition gives a strong bound, but the last percent is closed by branching
alone, with no cut. Expect instances that end at the time limit. The best known solutions
of large lot sizing instances often come from heuristics or from dedicated
branch-and-cut codes, so a gap to the BKS of 1 to 2 % on them is not a failure.
Published times come from other machines and are not compared here.

## Known limits

| What | Why | Tracked in |
|---|---|---|
| The pricer file extends `MOI.get` for its own type | Vertigo checks the solutions of a heuristic on the subproblem model, which a pricer replaces | Vertigo.jl#182 |
| `run.jl` caps the bound of Vertigo by the cost of the solution | Vertigo keeps the open nodes that a new solution dominates | `ISSUES_DRAFT.md`, 1 |
| The master uses the primal simplex of HiGHS | With the default, HiGHS sometimes fails on a master LP, and Vertigo stops instead of solving it again | `ISSUES_DRAFT.md`, 2 |
| A run can end a little after its limit. If the limit cuts the root node, the status is `TIME_LIMIT`, without bound or root LP (`branching/guarded_branching.jl`, `run.jl`) | When the time runs out inside a column generation, Vertigo can report a wrong bound, `INFEASIBLE` or `OPTIMAL` | Vertigo.jl#227 |
| A node that strong branching calls infeasible is branched on its most fractional setup, by `branching/guarded_branching.jl`. The search can be slower: `F3` has no solution after 150 s | Vertigo probes only with the columns generated so far, so it can drop a feasible node and report a wrong `OPTIMAL` or `INFEASIBLE` | Vertigo.jl#221 |
| A heuristic is declared `<: Function` | `primal_heuristic` refuses other callable types | `ISSUES_DRAFT.md`, 3 |
| `root_time_s` is empty in the results | Vertigo does not report the time of the root node | not filed |

## License

MIT, see [LICENSE](LICENSE).

The files that `tools/fetch_instances.sh` downloads are not covered and keep the terms of their authors.
