# Do the model and the published values speak of the same problem? HiGHS solves
# the model on small instances, and must find their published optima again.
#
#   benchmark/fetch_instances.sh
#   julia --project=benchmark/reference benchmark/check_base.jl

using HiGHS

include("reference/load_instance.jl")

# At least one instance per set that has a published optimum.
const CHECKED = ["tr6-15", "G30", "F1", "F41"]

function published_optimum(instance)
    for line in eachline(joinpath(@__DIR__, "bks.csv"))
        name, _, value, proved = split(line, ",")
        if name == instance && proved == "true"
            return parse(Float64, value)
        end
    end
    error("$instance has no proven optimum in bks.csv")
end

function solve_to_optimality(instance)
    model = build_model(joinpath(@__DIR__, "instances", "$instance.json"))
    set_optimizer(model, HiGHS.Optimizer)
    set_silent(model)
    # The default gap could stop above the optimum.
    set_attribute(model, "mip_rel_gap", 0.0)
    optimize!(model)
    assert_is_solved_and_feasible(model)
    return objective_value(model)
end

function main()
    for instance in CHECKED
        optimum, published = solve_to_optimality(instance), published_optimum(instance)
        if !isapprox(optimum, published; rtol = 1e-6)
            error("$instance: the model gives $optimum, the published optimum is $published")
        end
        println(instance, ": ", published, ", as published")
    end
    return nothing
end

main()
