# Benchmark: branch-and-price against the best known solutions of `benchmark/bks.csv`.

using Dates
using JSON
using Printf

include("../run.jl")

const INSTANCES = normpath(@__DIR__, "..", "instances")
const RESULTS = normpath(@__DIR__, "..", "results")

const BENCH_USAGE = """
usage: julia --project=. tools/bench.jl --set quick|full|all [options]

  --set quick         the example and tr6-15
  --set full          every instance with a published optimum: the six tr* of
                      LOTSIZELIB, G30, and the set F of Trigeiro et al.
  --set all           the 751 instances of Trigeiro et al. and the six tr*
  --only A,B          only these instances of the set
  --threads 1         only 1 is supported
$SETTINGS_USAGE, per instance (default: 300 for quick, 1800 otherwise)

All the sets need tools/fetch_instances.sh first.
"""

# ── Best known solutions ──────────────────────────────────────────────────────

# An empty cell of the file is `nothing`: no published value was found.
struct BestKnown
    family::String
    cost::Union{Nothing,Float64}
    is_optimal::Union{Nothing,Bool}
end

const UNKNOWN = BestKnown("example", nothing, nothing)

# The published values are integers, so they may be rounded.
const BKS_TOL = 0.5

"""
    read_best_known() -> Dict{String,BestKnown}

Read `benchmark/bks.csv`, by instance name. Its cells hold no comma.
"""
function read_best_known()
    value(T, cell) = isempty(cell) ? nothing : parse(T, cell)
    rows = [split(line, ",") for line in eachline(joinpath(@__DIR__, "..", "benchmark", "bks.csv"))]
    return Dict(
        String(row[1]) => BestKnown(row[2], value(Float64, row[3]), value(Bool, row[4]))
        for row in rows[2:end]
    )
end

# ── Sets ──────────────────────────────────────────────────────────────────────

function instance_paths(set, best_known)
    folder = joinpath(INSTANCES, "trigeiro")
    if !isdir(folder)
        error("$folder is missing: run tools/fetch_instances.sh")
    end
    path(name) = joinpath(folder, "$name.json")
    if set == "quick"
        return [joinpath(INSTANCES, "example.json"), path("tr6-15")]
    elseif set == "full"
        # G53, G57, G62, G69 and G72 are five of the tr*, under their first name.
        return [path(name) for (name, known) in best_known
                if !isnothing(known.cost) && (known.family in ("tr", "F") || name == "G30")]
    elseif set == "all"
        return readdir(folder; join = true)
    end
    throw(ArgumentError("unknown set $set"))
end

# ── One instance ──────────────────────────────────────────────────────────────

# The last one, the LP value of the compact model, is there to measure what the
# decomposition adds to the bound.
const COLUMNS = [
    :instance, :n, :m, :status, :time_s, :root_lp, :root_time_s, :dual_bound,
    :primal_bound, :bks, :bks_optimal, :gap_pct, :gap_to_bks_pct, :nodes,
    :vertigo_version, :julia_version, :cpu, :compact_lp,
]

# Distance from `value` up to `cost`, in percent of `cost`.
function _gap_pct(cost, value)
    return isnothing(cost) || isnothing(value) ? nothing : 100 * (cost - value) / cost
end

function bench_instance(inst, known, settings, machine)
    time_s = @elapsed result = solve(inst, settings)
    output, cost = result.output, result.cost
    bound = result.bound
    dual_bound = isfinite(bound) ? bound : nothing
    _check_against_references(inst, known, result.status, cost, dual_bound)

    nb_items, nb_periods = size(inst.demand)
    return (;
        instance = inst.name, n = nb_items, m = nb_periods,
        status = result.status, time_s,
        root_lp = result.root_lp,
        root_time_s = nothing,    # not exposed by Vertigo
        dual_bound, primal_bound = cost,
        bks = known.cost, bks_optimal = known.is_optimal,
        gap_pct = _gap_pct(cost, dual_bound),
        gap_to_bks_pct = isnothing(known.cost) || isnothing(cost) ? nothing :
            100 * (cost - known.cost) / known.cost,
        nodes = output.nodes_explored, machine...,
        compact_lp = solve_compact_lp(inst)
    )
end

# Throws an error if the result contradicts a published value, or the compact MIP
# when nothing is published and the instance is as small as the example.
function _check_against_references(inst, known, status, cost, dual_bound)
    reference = known.cost
    if isnothing(reference) && length(inst.demand) <= 20
        reference = solve_compact(inst).cost
    end
    if isnothing(reference)
        return nothing
    end
    if !isnothing(dual_bound) && dual_bound > reference + BKS_TOL
        error("$(inst.name): the bound $dual_bound is above a known cost $reference")
    end
    is_reference_optimal = isnothing(known.cost) || known.is_optimal
    if !isnothing(cost) && is_reference_optimal && cost < reference - BKS_TOL
        error("$(inst.name): the cost $cost is below the optimum $reference")
    end
    if status == "OPTIMAL" && cost > reference + BKS_TOL
        error("$(inst.name): the cost $cost is called optimal, $reference is known")
    end
    return nothing
end

function failed_row(inst, known, machine)
    nb_items, nb_periods = size(inst.demand)
    missing_values = NamedTuple(column => nothing for column in COLUMNS)
    return merge(missing_values, (;
        instance = inst.name, n = nb_items, m = nb_periods, status = "ERROR",
        bks = known.cost, bks_optimal = known.is_optimal, machine...
    ))
end

# The version of Vertigo that runs, with its commit when it is a local checkout.
function vertigo_version()
    version, folder = string(pkgversion(Vertigo)), pkgdir(Vertigo)
    if ispath(joinpath(folder, ".git"))
        commit = readchomp(`git -C $folder describe --always --dirty --exclude "*"`)
        return "$version+$commit"
    end
    return version
end

function describe_machine()
    return (;
        vertigo_version = vertigo_version(),
        julia_version = string(VERSION),
        cpu = "$(Sys.CPU_NAME) ($(Sys.ARCH))"
    )
end

# ── Output ────────────────────────────────────────────────────────────────────

_cell(::Nothing) = ""
_cell(x::AbstractFloat) = @sprintf("%.10g", round(x; digits = 4))
_cell(x) = string(x)

function write_results(rows, path)
    open(path * ".csv", "w") do io
        println(io, join(COLUMNS, ","))
        for row in rows
            println(io, join((_cell(row[column]) for column in COLUMNS), ","))
        end
    end
    open(path * ".json", "w") do io
        JSON.print(io, [Dict(pairs(row)) for row in rows], 2)
    end
    return nothing
end

# A Markdown table with one line per instance. `Gap` is between the two bounds.
function results_table(rows)
    lines = [
        "| Instance | n × T | Status | Compact LP | Root DW | Bound | Cost | BKS | Gap | Gap to BKS | Nodes | Time |",
        "|---|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    number(x) = isnothing(x) ? "–" : @sprintf("%.1f", x)
    percent(x) = isnothing(x) ? "–" : @sprintf("%.2f %%", abs(x) < 0.005 ? 0.0 : x)
    for row in rows
        push!(lines, string(
            "| ", row.instance, " | ", row.n, " × ", row.m, " | ", row.status, " | ",
            number(row.compact_lp), " | ", number(row.root_lp), " | ",
            number(row.dual_bound), " | ", number(row.primal_bound), " | ",
            number(row.bks), " | ", percent(row.gap_pct), " | ",
            percent(row.gap_to_bks_pct), " | ", something(row.nodes, "–"), " | ",
            number(row.time_s), " s |"
        ))
    end
    return join(lines, "\n")
end

function print_row(row)
    @printf("%-9s %3d × %-3d %-21s %9s s   root %-11s bound %-11s cost %-11s bks %-8s nodes %s\n",
        row.instance, row.n, row.m, row.status, _cell(row.time_s), _cell(row.root_lp),
        _cell(row.dual_bound), _cell(row.primal_bound), _cell(row.bks), _cell(row.nodes))
    flush(stdout)
    return nothing
end

# ── Main ──────────────────────────────────────────────────────────────────────

# Solve `instances`, write the files after each one, and return the rows. An
# error on an instance is printed, and the run goes on.
function run_bench(instances, best_known, settings, path)
    machine = describe_machine()
    solve(read_instance(joinpath(INSTANCES, "example.json")), settings)    # compiles
    rows = NamedTuple[]
    for inst in instances
        known = get(best_known, inst.name, UNKNOWN)
        row = try
            bench_instance(inst, known, settings, machine)
        catch err
            if err isa InterruptException
                rethrow()
            end
            showerror(stderr, err, catch_backtrace())
            println(stderr)
            failed_row(inst, known, machine)
        end
        push!(rows, row)
        print_row(row)
        write_results(rows, path)
    end
    return rows
end

function bench_main(args)
    if "--help" in args
        print(BENCH_USAGE)
        return 0
    end
    rest, options = parse_options(args, ["--log"])
    set = pop!(options, "--set", "quick")
    only_names = pop!(options, "--only", nothing)
    threads = pop!(options, "--threads", "1")
    settings = pop_settings!(options; time_limit = set == "quick" ? 300 : 1800)
    if !isempty(rest) || !isempty(options) || threads != "1" || !(set in ("quick", "full", "all"))
        print(BENCH_USAGE)
        return 1
    end

    best_known = read_best_known()
    instances = [read_instance(path) for path in instance_paths(set, best_known)]
    if !isnothing(only_names)
        filter!(inst -> inst.name in split(only_names, ","), instances)
    end
    sort!(instances; by = inst -> (length(inst.demand), inst.name))

    mkpath(RESULTS)
    stamp = Dates.format(now(UTC), "yyyymmddTHHMMSSZ")
    path = joinpath(RESULTS, "$stamp-$set")
    println("$(length(instances)) instances, $settings")
    rows = run_bench(instances, best_known, settings, path)

    table = results_table(rows)
    write(path * ".md", "Settings: `$settings`\n\n$table\n")
    println("\n", table, "\n\nresults: $path.{csv,json,md}")
    return any(row -> row.status == "ERROR", rows) ? 1 : 0
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(bench_main(ARGS))
end
