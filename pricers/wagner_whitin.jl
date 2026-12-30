# Pricer: single-item uncapacitated lot sizing, by the dynamic program of Wagner
# and Whitin, in O(T²).
#
# With the dual π[t] ≤ 0 of the capacity of period t, a unit of item i produced in
# t costs -a[i]·π[t], a setup f[i] - st[i]·π[t], and a unit in stock h[i]. The
# production and stock costs are nonnegative, so some optimal plan produces only
# when the stock is empty (zero-inventory ordering): each production covers the
# demand of consecutive periods.
#
# Two points where the subproblem differs from the textbook problem:
# - Setup costs can be negative. Branching on y[i, t] ≥ 1 adds a row whose dual
#   rewards the setup. A setup with a negative cost is then paid in every plan,
#   with or without production, and is free for the dynamic program.
# - The row x ≤ M·y of the model also bounds a production by the capacity of its
#   period, which the pricer ignores. It solves a relaxation, so its bound is
#   valid. The plans that break this bound need no check: the capacity rows of
#   the master forbid them in a solution with integer setups.
#
# Reference: H. M. Wagner and T. M. Whitin, Dynamic version of the economic lot
# size model, Management Science 5(1), 1958.

# Costs below zero by less than this are rounding errors of the duals.
const COST_TOL = 1e-6

"""
    wagner_whitin(demand, production_cost, stock_cost, setup_cost) -> (value, x, s, y)

Solve a single-item uncapacitated lot sizing problem without initial stock nor
backlog. All the arguments have one value per period.

`production_cost` and `stock_cost` must be nonnegative, or an `ArgumentError` is
thrown; `setup_cost` can have any sign.
"""
function wagner_whitin(demand, production_cost, stock_cost, setup_cost)
    if minimum(production_cost) < -COST_TOL || minimum(stock_cost) < -COST_TOL
        throw(ArgumentError(
            "negative production or stock cost: zero-inventory ordering does not hold"
        ))
    end
    nb_periods = length(demand)
    # cost_from[t]: best cost of the periods t and later, without stock before t.
    # next_start[t]: first period that the production of t does not cover, or t
    # if nothing is produced in t.
    cost_from = zeros(nb_periods + 1)
    next_start = collect(1:nb_periods)
    for t in nb_periods:-1:1
        cost_from[t] = iszero(demand[t]) ? cost_from[t+1] : Inf
        covering_cost = max(setup_cost[t], 0.0)
        unit_cost = production_cost[t]
        for last in t:nb_periods
            covering_cost += unit_cost * demand[last]
            if covering_cost + cost_from[last+1] < cost_from[t]
                cost_from[t] = covering_cost + cost_from[last+1]
                next_start[t] = last + 1
            end
            unit_cost += stock_cost[last]
        end
    end
    value = cost_from[1] + sum(min(cost, 0.0) for cost in setup_cost)
    return (value, _plan(demand, next_start, setup_cost)...)
end

function _plan(demand, next_start, setup_cost)
    nb_periods = length(demand)
    x, s = zeros(nb_periods), zeros(nb_periods)
    y = [cost < 0 ? 1.0 : 0.0 for cost in setup_cost]
    t = 1
    while t <= nb_periods
        if next_start[t] > t
            y[t] = 1.0
            x[t] = sum(demand[t:next_start[t]-1])
            for u in t:next_start[t]-2
                s[u] = sum(demand[u+1:next_start[t]-1])
            end
            t = next_start[t]
        else
            t += 1
        end
    end
    return x, s, y
end

# ── Connection to Vertigo ─────────────────────────────────────────────────────

# The pricing function of one item. It keeps the model it replaces, only for the
# check of the solutions of a primal heuristic (see below).
struct WagnerWhitinPricer{P,M}
    price::P
    demand::Vector{Float64}
    model::M
end

# The variables are in the order x, s, y, with one value per period in each.
function (pricer::WagnerWhitinPricer)(query)
    production, stock, setup = eachcol(reshape(query.costs, :, 3))
    value, x, s, y = pricer.price(pricer.demand, production, stock, setup)
    return OracleAnswer([[x; s; y]], value)
end

"""
    set_wagner_whitin_pricers!(decomposition, model, inst; price)

Price every item with `price`, a function like `wagner_whitin`. `decomposition` comes
from `model`.
"""
function set_wagner_whitin_pricers!(decomposition, model, inst; price = wagner_whitin)
    x, s, y = model[:x], model[:s], model[:y]
    for i in axes(inst.demand, 1)
        variables = [x[i, :]; s[i, :]; y[i, :]]
        sp_id, _ = Vertigo.mapped_subproblem_var(decomposition, first(variables))
        pricer = WagnerWhitinPricer(price, inst.demand[i, :], Vertigo.sp_models(decomposition)[sp_id])
        set_pricer!(pricer, decomposition, variables)
    end
    return nothing
end

# Workaround for Vertigo.jl#182: a solution of a primal heuristic is checked by
# reading the rows of the subproblem model, which `set_pricer!` has replaced. Read
# them in the model that the pricer keeps. Remove once #182 is closed.
const _PricedByWagnerWhitin = Vertigo.Pricers.OraclePricer{<:WagnerWhitinPricer}

MOI.get(p::_PricedByWagnerWhitin, attr::MOI.AbstractModelAttribute) =
    MOI.get(p.solve.model, attr)
MOI.get(p::_PricedByWagnerWhitin, attr::MOI.AbstractConstraintAttribute, row::MOI.ConstraintIndex) =
    MOI.get(p.solve.model, attr, row)
MOI.get(p::_PricedByWagnerWhitin, attr::MOI.AbstractVariableAttribute, var::MOI.VariableIndex) =
    MOI.get(p.solve.model, attr, var)
MOI.Utilities.eval_variables(
    value_of::Function, p::_PricedByWagnerWhitin, func::MOI.AbstractFunction
) = MOI.Utilities.eval_variables(value_of, p.solve.model, func)
