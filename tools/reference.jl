# Solve the compact model with HiGHS, without Vertigo. Needs `model.jl`.
using HiGHS

const ONE_THREAD_HIGHS = optimizer_with_attributes(
    HiGHS.Optimizer, MOI.Silent() => true, "threads" => 1
)

"Value of the linear relaxation of the compact model."
function solve_compact_lp(inst)
    model = build_model(inst)
    relax_integrality(model)
    set_optimizer(model, ONE_THREAD_HIGHS)
    optimize!(model)
    is_solved_and_feasible(model) || error("$(inst.name): LP $(termination_status(model))")
    return objective_value(model)
end

"""
    solve_compact(inst; time_limit = Inf) -> (cost, bound, x, y)

Solve the compact MIP. Without a solution in the time limit, `cost`, `x` and `y`
are `nothing`.
"""
function solve_compact(inst; time_limit = Inf)
    model = build_model(inst)
    set_optimizer(model, ONE_THREAD_HIGHS)
    # The default gap, 1e-4, is above 1 for the costs of Trigeiro.
    set_attribute(model, "mip_rel_gap", 1e-7)
    if isfinite(time_limit)
        set_time_limit_sec(model, time_limit)
    end
    optimize!(model)
    bound = objective_bound(model)
    if !has_values(model)
        return (; cost = nothing, bound, x = nothing, y = nothing)
    end
    x, y = value.(model[:x]), value.(model[:y])
    return (; cost = objective_value(model), bound, x, y)
end
