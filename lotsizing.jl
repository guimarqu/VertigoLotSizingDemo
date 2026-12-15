using JSON
using JuMP
using HiGHS
using Vertigo

# ── Instance ──────────────────────────────────────────────────────────────────

# Multi-item capacitated lot sizing with setup times (CLST).
struct LotSizingInstance
    name::String
    capacity::Vector{Float64}       # per period
    production_time::Vector{Float64} # per item, per unit produced
    setup_time::Vector{Float64}      # per item
    setup_cost::Vector{Float64}      # per item
    holding_cost::Vector{Float64}    # per item, per unit and period
    demand::Matrix{Float64}          # item × period
end

"""
    read_instance(path) -> LotSizingInstance

Read an instance in the JSON format of `instances/`: an object with `name`,
`capacity` (one value per period), `production_time`, `setup_time`,
`setup_cost` and `holding_cost` (one value per item), and `demand` (one array
of periods per item).
"""
function read_instance(path)
    data = JSON.parsefile(path)
    per_item(key) = Float64.(data[key])
    demand = reduce(vcat, permutedims(Float64.(row)) for row in data["demand"])
    inst = LotSizingInstance(
        data["name"], Float64.(data["capacity"]),
        per_item("production_time"), per_item("setup_time"),
        per_item("setup_cost"), per_item("holding_cost"), demand,
    )
    nb_items, nb_periods = size(demand)
    if length(inst.capacity) != nb_periods ||
       any(v -> length(v) != nb_items,
           (inst.production_time, inst.setup_time, inst.setup_cost, inst.holding_cost))
        error("$path: expected $nb_periods capacities and $nb_items values per item")
    end
    return inst
end

# ── Compact formulation ───────────────────────────────────────────────────────

"""
    compact_model(inst) -> Model

The compact CLST model: `x[i, t]` units of item `i` produced in period `t`,
`s[i, t]` units held at the end of `t`, `y[i, t]` the setup of `i` in `t`.
Production and setups of all items share the capacity of each period. No
initial stock and no backlog.
"""
function compact_model(inst::LotSizingInstance)
    items, periods = axes(inst.demand)
    d, a, st = inst.demand, inst.production_time, inst.setup_time
    # The most item i can usefully produce in period t.
    big_m(i, t) = min(sum(d[i, t:end]), (inst.capacity[t] - st[i]) / a[i])

    model = Model(HiGHS.Optimizer)
    set_silent(model)
    @variable(model, x[i in items, t in periods] >= 0)
    @variable(model, s[i in items, t in periods] >= 0)
    @variable(model, y[i in items, t in periods], Bin)
    @constraint(model, balance[i in items, t in periods],
        (t == 1 ? 0.0 : s[i, t-1]) + x[i, t] - s[i, t] == d[i, t])
    @constraint(model, setup[i in items, t in periods], x[i, t] <= big_m(i, t) * y[i, t])
    @constraint(model, capacity[t in periods],
        sum(a[i] * x[i, t] + st[i] * y[i, t] for i in items) <= inst.capacity[t])
    @objective(model, Min,
        sum(inst.setup_cost[i] * y[i, t] + inst.holding_cost[i] * s[i, t]
            for i in items, t in periods))
    return model
end

"""
    item_decomposition(inst) -> DWReformulation

The compact model decomposed by item: one subproblem per item holds its
production plan, the master holds the capacity rows. The lot sizing setups
`y[i, t]` are ordinary subproblem variables, not the `setup()` variable of the
DML: each item has exactly one plan.
"""
function item_decomposition(inst::LotSizingInstance)
    model = compact_model(inst)
    decomp, _ = @dantzig_wolfe model begin
        x[i, _] => subproblem(i)
        s[i, _] => subproblem(i)
        y[i, _] => subproblem(i)
        balance[i, _] => subproblem(i)
        setup[i, _] => subproblem(i)
        capacity[_] => master()
    end
    return decomp
end

# ── Command line ──────────────────────────────────────────────────────────────

const USAGE = """
usage: julia --project=. lotsizing.jl INSTANCE [--log]

  INSTANCE    a JSON file in the format of instances/
  --log       print the column generation and branch-and-price logs
"""

function parse_args(args)
    flags = filter(startswith("-"), args)
    paths = filter(!startswith("-"), args)
    if "-h" in flags || "--help" in flags
        print(USAGE)
        exit(0)
    end
    if length(paths) != 1 || !issubset(flags, ["--log"])
        print(USAGE)
        exit(1)
    end
    return only(paths), "--log" in flags
end

function (@main)(args)
    path, log = parse_args(args)
    inst = read_instance(path)
    println(inst.name, ": ", size(inst.demand, 1), " items, ", size(inst.demand, 2), " periods")

    compact = compact_model(inst)
    optimize!(compact)
    termination_status(compact) == OPTIMAL || error("compact model: $(termination_status(compact))")
    relax = compact_model(inst)
    relax_integrality(relax)
    optimize!(relax)
    println(rpad("compact", 18), "LP ", rpad(objective_value(relax), 22), "IP ", objective_value(compact))

    root = run_col_gen(item_decomposition(inst), ColGenConfig(silent=!log))
    println(rpad("root col gen", 18), rpad(string(root.status), 19),
        "LP ", rpad(something(root.master_lp_obj, "-"), 22),
        "dual bound ", something(root.incumbent_dual_bound, "-"))

    ws = BranchCutPriceWorkspace(item_decomposition(inst), BranchCutPriceConfig(log_level=log ? 1 : 0))
    elapsed = @elapsed bp = run_branch_and_price(ws)
    incumbent = bp.incumbent === nothing ? nothing : bp.incumbent.obj_value
    println(rpad("branch-and-price", 18), rpad(string(bp.status), 19),
        "IP ", rpad(something(incumbent, "-"), 22),
        "dual bound ", rpad(bp.best_dual_bound, 22),
        bp.nodes_explored, " nodes, ", round(elapsed; digits=1), " s")

    if incumbent === nothing || abs(incumbent - objective_value(compact)) > 1e-6
        println("branch-and-price disagrees with the compact model")
        return 1
    end
    return 0
end
