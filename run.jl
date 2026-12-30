# Command line: solve one instance by branch-and-price. Assembles the model, the
# pricer, the heuristic and the settings; `tools/bench.jl` uses the same `solve`.

include("model.jl")
include("decomposition.jl")
include("pricers/wagner_whitin.jl")
include("heuristics/fix_setups.jl")
include("branching/guarded_branching.jl")
include("tools/read_instance.jl")
include("tools/check_solution.jl")
include("tools/reference.jl")

# The solver of the master, and of the subproblems with the pricer "mip". The primal
# simplex (4) goes on from the last basis, which stays feasible when columns are
# added. With the default, a dual simplex, HiGHS sometimes fails on a master LP
# with an internal error, and Vertigo stops (ISSUES_DRAFT.md, 2).
const VERTIGO_HIGHS = optimizer_with_attributes(
    HiGHS.Optimizer, MOI.Silent() => true, "threads" => 1, "simplex_strategy" => 4
)

# ── Solve ─────────────────────────────────────────────────────────────────────

"""
    Settings(; pricer, alpha, search, branching, heuristic, time_limit, log)

How to solve an instance:
- `pricer`: `"ww"` (Wagner-Whitin) or `"mip"` (HiGHS)
- `alpha`: Wentges smoothing of the duals, in [0, 1)
- `search`: `"best"` (best bound first) or `"depth"` (depth first)
- `branching`: `"fractional"` or `"strong"`
- `heuristic`: whether to run `FixSetups`
- `time_limit`: in seconds
- `log`: whether to print the logs of Vertigo
"""
@kwdef struct Settings
    pricer::String = "ww"
    alpha::Float64 = 0.5
    search::String = "best"
    branching::String = "strong"
    heuristic::Bool = true
    time_limit::Float64 = Inf
    log::Bool = false
end

function _colgen_config(settings; time_limit)
    return ColGenConfig(;
        smoothing_alpha = settings.alpha,
        # The default, 1000, could stop before convergence. Only time stops it here.
        max_cg_iterations = 1_000_000,
        time_limit,
        silent = !settings.log
    )
end

function _guarded_branching(settings)
    rules = Dict(
        "fractional" => Vertigo.Branching.MostFractionalBranching(),
        "strong" => Vertigo.Branching.MultiPhaseStrongBranching()
    )
    return GuardedBranching(rules[settings.branching])
end

function _branch_and_price_config(settings, inst, model, guard)
    strategies = Dict(
        "best" => Vertigo.TreeSearch.DualBoundBestFirstStrategy(),
        "depth" => Vertigo.TreeSearch.DepthFirstStrategy()
    )
    return BranchCutPriceConfig(
        # The limit of the search already applies to the root. After it, each column
        # generation must end: see `GuardedBranching`.
        colgen = _colgen_config(settings; time_limit = Inf),
        strategy = strategies[settings.search],
        branching_strategy = guard,
        node_limit = typemax(Int),
        time_limit = settings.time_limit,
        log_level = settings.log ? 1 : 0,
        primal_heuristic =
            settings.heuristic ? FixSetups(inst, model, ONE_THREAD_HIGHS) : nothing
    )
end

# A decomposition is used by one run only: each run builds its own.
function _decomposition(inst, model, pricer; price = wagner_whitin)
    decomposition = decompose(model)
    if pricer == "ww"
        set_wagner_whitin_pricers!(decomposition, model, inst; price)
    elseif pricer != "mip"
        throw(ArgumentError("unknown pricer $pricer"))
    end
    return decomposition
end

"""
    solve_root(inst, settings; price) -> Union{Nothing,ColGenOutput}

Column generation alone: the bound of the root node, or `nothing` if the time limit
comes first. `price` replaces `wagner_whitin` in the pricer "ww".
"""
function solve_root(inst, settings; price = wagner_whitin)
    decomposition = _decomposition(inst, build_model(inst), settings.pricer; price)
    config = _colgen_config(settings; time_limit = settings.time_limit)
    optimizer = Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config)
    elapsed = @elapsed MOI.optimize!(optimizer)
    # Cut by the time limit, Vertigo can answer `optimal` with the value of its
    # Phase 1, or `master_infeasible` (Vertigo.jl#227).
    return elapsed < settings.time_limit ? optimizer.output : nothing
end

"""
    solve(inst, settings; price) -> NamedTuple

Branch-and-price. `cost` is the cost of the plan `x`, `y` as recomputed by
`check_solution`, or `nothing` without a solution; `bound` and `status` are those
of Vertigo, corrected as `_capped_bound` says; `root_lp` is the value of the root
node; `output` is the `BPOutput`, not corrected. `price` is as in `solve_root`.

If the time limit comes before the end of the root node, nothing is proved: the
status is `"TIME_LIMIT"`, and `bound` and `root_lp` are `nothing`.

Throws an error if the plan is infeasible or if Vertigo reports another cost.
"""
function solve(inst, settings; price = wagner_whitin)
    model = build_model(inst)
    decomposition = _decomposition(inst, model, settings.pricer; price)
    guard = _guarded_branching(settings)
    config = _branch_and_price_config(settings, inst, model, guard)
    optimizer = Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config)
    MOI.optimize!(optimizer)
    output = optimizer.output
    status, bound, root_lp = "TIME_LIMIT", nothing, nothing
    if guard.is_root_complete[]
        status, bound = string(output.status), output.best_dual_bound
        root_lp = output.root_lp_value
    end
    if isnothing(output.incumbent)
        return (; cost = nothing, bound, status, root_lp, output, x = nothing, y = nothing)
    end
    plan(variables) = MOI.get.(optimizer, MOI.VariablePrimal(), variables)
    x, y = plan(model[:x]), plan(model[:y])
    cost = check_solution(inst, x, y)
    reported = output.incumbent.obj_value
    if !isapprox(cost, reported; rtol = 1e-6)
        error("$(inst.name): Vertigo reports a cost of $reported, the plan costs $cost")
    end
    if !isnothing(bound)
        bound = _capped_bound(bound, cost)
        if cost - bound <= 1e-6 * cost
            status = "OPTIMAL"
        end
    end
    return (; cost, bound, status, root_lp, output, x, y)
end

# Vertigo reports the lowest bound of the open nodes, and keeps the nodes whose
# bound is above the incumbent open until it evaluates them. Its bound can thus be
# above the cost of the solution, which is then optimal, with the status TIME_LIMIT.
_capped_bound(bound, cost) = min(bound, cost)

# ── Command line ──────────────────────────────────────────────────────────────

# Joined by hand: a triple-quoted string would lose its indentation.
const SETTINGS_USAGE = join([
    "  --pricer P          ww (Wagner-Whitin, default) or mip (HiGHS)",
    "  --alpha A           Wentges smoothing, in [0, 1) (default: 0.5)",
    "  --search S          best (best bound first, default) or depth",
    "  --branching B       strong (default) or fractional",
    "  --heuristic B       true (default) or false",
    "  --time-limit S      seconds for branch-and-price",
], "\n")

const USAGE = """
usage: julia --project=. run.jl INSTANCE [options]

  INSTANCE            a JSON file in the format of instances/
  --check             also solve the compact MIP, and fail if the optima differ
  --log               print the logs of Vertigo
$SETTINGS_USAGE
"""

"""
    parse_options(args, flags) -> (positional, options)

Split the command line: `--name value` pairs, the `flags` that take no value,
and the rest.
"""
function parse_options(args, flags)
    positional = String[]
    options = Dict{String,String}()
    remaining = collect(args)
    while !isempty(remaining)
        arg = popfirst!(remaining)
        if arg in flags
            options[arg] = "true"
        elseif startswith(arg, "--") && !isempty(remaining)
            options[arg] = popfirst!(remaining)
        else
            push!(positional, arg)
        end
    end
    return positional, options
end

# Takes its options out of `options`: what is left is unknown.
function pop_settings!(options; time_limit)
    return Settings(
        pricer = pop!(options, "--pricer", "ww"),
        alpha = parse(Float64, pop!(options, "--alpha", "0.5")),
        search = pop!(options, "--search", "best"),
        branching = pop!(options, "--branching", "strong"),
        heuristic = parse(Bool, pop!(options, "--heuristic", "true")),
        time_limit = parse(Float64, pop!(options, "--time-limit", string(time_limit))),
        log = parse(Bool, pop!(options, "--log", "false"))
    )
end

# One line per item and one column per period: the production, `-` if none.
function print_plan(x)
    println("production  period ", join((lpad(t, 5) for t in axes(x, 2))))
    for i in axes(x, 1)
        cells = (lpad(x[i, t] > 1e-6 ? round(x[i, t]; digits = 1) : "-", 5) for t in axes(x, 2))
        println("            item ", rpad(i, 2), join(cells))
    end
    return nothing
end

function main(args)
    if "--help" in args
        print(USAGE)
        return 0
    end
    paths, options = parse_options(args, ["--check", "--log"])
    checks = !isnothing(pop!(options, "--check", nothing))
    settings = pop_settings!(options; time_limit = Inf)
    if length(paths) != 1 || !isempty(options)
        print(USAGE)
        return 1
    end

    inst = read_instance(only(paths))
    nb_items, nb_periods = size(inst.demand)
    println(inst.name, ": ", nb_items, " items, ", nb_periods, " periods")
    println("compact LP  ", solve_compact_lp(inst))
    elapsed = @elapsed result = solve(inst, settings)
    output = result.output
    println("status      ", result.status, " in ", round(elapsed; digits = 1), " s, ",
        output.nodes_explored, " nodes")
    println("root LP     ", something(result.root_lp, "-"))
    println("bound       ", something(result.bound, "-"))
    println("cost        ", something(result.cost, "no solution"))
    if !isnothing(result.x) && nb_periods <= 10
        print_plan(result.x)
    end
    if checks
        optimum = solve_compact(inst).cost
        println("compact     optimum ", optimum)
        if isnothing(result.cost) || !isapprox(result.cost, optimum; rtol = 1e-6)
            println("branch-and-price disagrees with the compact model")
            return 1
        end
    end
    return 0
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main(ARGS))
end
