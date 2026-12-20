# Command line: check branch-and-price against the compact MIP on one instance.
using HiGHS

include("model.jl")
include("tools/read_instance.jl")

function compact_model(inst)
    model = build_model(inst)
    set_optimizer(model, HiGHS.Optimizer)
    set_silent(model)
    return model
end

# The subproblems and the master need a solver, which `build_model` does not set.
_decomposition(inst) = decompose(compact_model(inst))

const USAGE = """
usage: julia --project=. run.jl INSTANCE [--log]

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

function main(args)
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

    root = run_col_gen(_decomposition(inst), ColGenConfig(silent=!log))
    println(rpad("root col gen", 18), rpad(string(root.status), 19),
        "LP ", rpad(something(root.master_lp_obj, "-"), 22),
        "dual bound ", something(root.incumbent_dual_bound, "-"))

    ws = BranchCutPriceWorkspace(_decomposition(inst), BranchCutPriceConfig(log_level=log ? 1 : 0))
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

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main(ARGS))
end
