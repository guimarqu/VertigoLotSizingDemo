# Multi-item capacitated lot sizing with setup times (CLST): the compact model
# and its decomposition by item.
using JuMP
using Vertigo

struct LotSizingInstance
    name::String
    capacity::Vector{Float64}         # C[t]: time available in period t
    production_time::Vector{Float64}  # a[i]: time to produce one unit of item i
    setup_time::Vector{Float64}       # st[i]: time of one setup of item i
    setup_cost::Vector{Float64}       # f[i]: cost of one setup of item i
    holding_cost::Vector{Float64}     # h[i]: cost of one unit of i in stock for one period
    demand::Matrix{Float64}           # d[i, t]: units of item i due in period t
end

# The compact model, without a solver. There is no stock before period 1, no
# backlog and no overtime.
function build_model(inst)
    items, periods = axes(inst.demand)
    (; capacity, production_time, setup_time, setup_cost, holding_cost, demand) = inst
    C, a, st, f, h, d = capacity, production_time, setup_time, setup_cost, holding_cost, demand
    # Item i never needs to produce more than this in period t: the demand left,
    # and what fits in the period.
    M(i, t) = min(sum(d[i, t:end]), (C[t] - st[i]) / a[i])

    model = Model()
    @variable(model, x[i in items, t in periods] >= 0)    # units of i produced in t
    @variable(model, s[i in items, t in periods] >= 0)    # units of i in stock at the end of t
    @variable(model, y[i in items, t in periods], Bin)    # whether i is set up in t
    # Stock and production cover the demand; what is left is the new stock.
    @constraint(model, balance[i in items, t in periods],
        (t == 1 ? 0.0 : s[i, t-1]) + x[i, t] - s[i, t] == d[i, t])
    # An item is produced only in a period where it is set up.
    @constraint(model, setup[i in items, t in periods], x[i, t] <= M(i, t) * y[i, t])
    # Production and setups of all the items share the time of the period.
    @constraint(model, capa[t in periods],
        sum(a[i] * x[i, t] + st[i] * y[i, t] for i in items) <= C[t])
    @objective(model, Min,
        sum(f[i] * y[i, t] + h[i] * s[i, t] for i in items, t in periods))
    return model
end

# One subproblem per item: a column is the production plan of one item over the
# horizon, and each item has exactly one plan. Only the capacity links the items.
# `setup` is a row of the model above, not the `setup()` annotation of Vertigo.
function decompose(model)
    decomposition, _ = @dantzig_wolfe model begin
        x[i, _] => subproblem(i)
        s[i, _] => subproblem(i)
        y[i, _] => subproblem(i)
        balance[i, _] => subproblem(i)
        setup[i, _] => subproblem(i)
        capa[_] => master()
    end
    return decomposition
end
