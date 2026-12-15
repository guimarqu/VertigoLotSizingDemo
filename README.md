# Vertigo lot sizing demo

Branch-and-price for multi-item capacitated lot sizing with setup times (CLST)
with [Vertigo.jl](https://github.com/nablarise/Vertigo.jl). The compact model
is written in JuMP and decomposed by item with `@dantzig_wolfe`. The script
checks branch-and-price against the compact MIP solved by HiGHS, and fails if
they disagree.

## The model

Items `i` and periods `t`. The demand `d[i, t]` must be met from production,
with no initial stock and no backlog. Each period has a capacity, used by
production (`a[i]` per unit) and by setups (`st[i]` per setup). The cost is
the setup costs plus the holding costs.

```julia
@variable(model, x[i in items, t in periods] >= 0)    # production
@variable(model, s[i in items, t in periods] >= 0)    # stock at the end of t
@variable(model, y[i in items, t in periods], Bin)    # setup
@constraint(model, balance[i in items, t in periods], s[i, t-1] + x[i, t] - s[i, t] == d[i, t])
@constraint(model, setup[i in items, t in periods], x[i, t] <= M[i, t] * y[i, t])
@constraint(model, capacity[t in periods], sum(a[i] * x[i, t] + st[i] * y[i, t] for i in items) <= C[t])

decomp, _ = @dantzig_wolfe model begin
    x[i, _] => subproblem(i)
    s[i, _] => subproblem(i)
    y[i, _] => subproblem(i)
    balance[i, _] => subproblem(i)
    setup[i, _] => subproblem(i)
    capacity[_] => master()
end
```

A column is the production plan of one item over the horizon. Each item has
exactly one plan. The pricing is a single-item uncapacitated lot sizing
problem, solved for now as a MIP by HiGHS.

The lot sizing setups `y[i, t]` are not the `setup()` variable of the DML.
That one opens a copy of a subproblem; here each item always has one plan.

## Requirements

- Julia 1.11 or later.
- A checkout of Vertigo.jl next to this one, in `../Vertigo`, on `main`.
  `Project.toml` points at it by path.

## Run

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. lotsizing.jl instances/toy_3x6.json
julia --project=. lotsizing.jl --help
```

## Instances

An instance is a JSON object. Per-period arrays have one value per period;
per-item arrays have one value per item.

```json
{
  "name": "toy_3x6",
  "capacity": [90, 90, 90, 90, 90, 90],
  "production_time": [1, 1, 1],
  "setup_time": [10, 15, 10],
  "setup_cost": [100, 150, 80],
  "holding_cost": [1, 2, 1],
  "demand": [[0, 40, 30, 0, 50, 20], [20, 0, 40, 30, 0, 40], [30, 20, 0, 40, 30, 0]]
}
```

- `instances/toy_3x6.json`: 3 items, 6 periods, written by hand.
- `tr12-30`: 12 items, 30 periods, from MIPLIB 2017 (optimum 130596). It is
  fetched, not committed. `./tools/fetch_tr12-30.sh` downloads the MPS file
  and `tools/from_mps.jl` turns it into `instances/tr12-30.json`. The converter
  reads the structure from the MPS names, and fails if a cost or a time
  changes over the periods.

## Known limits

Branch-and-price does not solve the toy instance yet. Vertigo also branches on
the continuous variables `x` and `s` (Vertigo.jl#159). The run hits the
10 000-node limit after about 12 minutes without an incumbent, and the script
reports that it disagrees with the compact model. Expected values on
`toy_3x6`: compact LP 728.54, root column generation 985.0, optimum 1375.

## Next steps

- A Wagner-Whitin dynamic program as the pricer.
- The other Trigeiro instances.
