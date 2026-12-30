# Primal heuristic: fix the setups that the master LP solution has settled, and
# solve the rest of the compact model.
#
# The restricted master alone gives poor solutions. Its columns produce only when
# the stock is empty, while a good solution under a tight capacity often spreads a
# production over several periods. Here the setups come from the master, and the
# quantities are optimized again.
#
# When all the setups are integer, the master solution is a feasible plan even if
# it mixes several columns of an item. The model below is then a linear program
# that finds this plan, or a better one.

# A setup is settled when its value is within this distance of 0 or 1.
const SETTLED = 0.1
const INTEGRAL = 1e-6

"""
    FixSetups(inst, model, optimizer; node_period = 10, time_limit = 5.0)

A `primal_heuristic` for Vertigo. `model` is the model that is decomposed: the
solutions are given in its variables.

A node with integer setups is always solved. At the others, the heuristic runs
at the first one and then every `node_period` calls, for at most `time_limit`
seconds.
"""
mutable struct FixSetups{V} <: Function    # the type Vertigo expects
    const compact::Model
    const original::Vector{V}    # the variables of the decomposed model...
    const copies::Vector{V}      # ... and the same ones in `compact`
    const nb_setups::Int         # the setups come first in both
    const node_period::Int
    const time_limit::Float64
    nb_calls::Int
end

function FixSetups(inst, model, optimizer; node_period = 10, time_limit = 5.0)
    compact = build_model(inst)
    set_optimizer(compact, optimizer)
    variables(m) = [vec(m[:y]); vec(m[:x]); vec(m[:s])]
    return FixSetups(
        compact, variables(model), variables(compact), length(inst.demand),
        node_period, time_limit, 0
    )
end

function (heuristic::FixSetups)(master_solution)
    setups = 1:heuristic.nb_setups
    values = [get(master_solution, heuristic.original[j], 0.0) for j in setups]
    distances = [abs(value - round(value)) for value in values]
    is_integral = maximum(distances) <= INTEGRAL
    is_due = heuristic.nb_calls % heuristic.node_period == 0
    heuristic.nb_calls += 1
    if !is_integral && !is_due
        return nothing
    end

    _set_domains!(heuristic, [d <= SETTLED ? round(v) : nothing for (v, d) in zip(values, distances)])
    if !_optimize!(heuristic)
        return nothing
    end
    if !is_integral
        # A MIP solution is integer up to a tolerance, which a large M amplifies:
        # compute the production again with the rounded setups.
        _set_domains!(heuristic, [round(value(heuristic.copies[j])) for j in setups])
        if !_optimize!(heuristic)
            return nothing
        end
    end
    solution = value.(heuristic.copies)
    return Dict(zip(heuristic.original, max.(solution, 0.0)))
end

# Recent versions of Vertigo also give information on the node, not used here.
(heuristic::FixSetups)(master_solution, _node_info) = heuristic(master_solution)

# Fix each setup to its value in `fixed`, and leave it free where this is `nothing`.
function _set_domains!(heuristic, fixed)
    for (setup, value) in zip(heuristic.copies, fixed)
        set_lower_bound(setup, something(value, 0.0))
        set_upper_bound(setup, something(value, 1.0))
    end
    return nothing
end

# Solve the compact model, and return whether it found a solution.
function _optimize!(heuristic)
    set_time_limit_sec(heuristic.compact, heuristic.time_limit)
    optimize!(heuristic.compact)
    return has_values(heuristic.compact)
end
