# Check of a solution and its cost, from the instance data alone: no Vertigo, no JuMP.

# Relative to the size of each right-hand side.
const CHECK_TOL = 1e-6

"""
    check_solution(inst, x, y) -> Float64

Return the cost of a production plan: `x[i, t]` units of item `i` produced in
period `t`, and `y[i, t]` whether `i` is set up in `t`. The stocks are computed
from `x` and the demand.

Throws an error if the plan breaks a constraint.
"""
function check_solution(inst, x, y)
    size(x) == size(y) == size(inst.demand) || error("$(inst.name): wrong plan size")
    cost = 0.0
    for i in axes(x, 1)
        stock = 0.0
        tol = CHECK_TOL * max(1.0, sum(inst.demand[i, :]))
        for t in axes(x, 2)
            is_set_up = y[i, t] > 0.5
            if abs(y[i, t] - is_set_up) > CHECK_TOL
                error("$(inst.name): the setup of item $i in period $t is $(y[i, t])")
            elseif x[i, t] < -tol
                error("$(inst.name): negative production of item $i in period $t")
            elseif x[i, t] > tol && !is_set_up
                error("$(inst.name): item $i is produced in period $t without a setup")
            end
            stock += x[i, t] - inst.demand[i, t]
            if stock < -tol
                error("$(inst.name): the demand of item $i in period $t is not met")
            end
            cost += inst.setup_cost[i] * is_set_up + inst.holding_cost[i] * stock
        end
    end
    for t in axes(x, 2)
        load = sum(inst.production_time[i] * x[i, t] + inst.setup_time[i] * round(y[i, t])
                   for i in axes(x, 1))
        if load > inst.capacity[t] * (1 + CHECK_TOL)
            error("$(inst.name): period $t uses $load of a capacity of $(inst.capacity[t])")
        end
    end
    return cost
end
