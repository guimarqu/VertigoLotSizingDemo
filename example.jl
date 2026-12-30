# A tiny instance, solved by branch-and-price: 3 items over 6 periods.
#
#   julia --project=. example.jl

using HiGHS

include("model.jl")
include("decomposition.jl")

function main()
    capacity = fill(90.0, 6)           # time available in each period
    production_time = ones(3)          # one unit of any item takes one unit of time
    setup_time = [10.0, 15.0, 10.0]
    setup_cost = [100.0, 150.0, 80.0]
    holding_cost = [1.0, 2.0, 1.0]
    demand = [ 0.0 40.0 30.0  0.0 50.0 20.0
              20.0  0.0 40.0 30.0  0.0 40.0
              30.0 20.0  0.0 40.0 30.0  0.0]
    model = build_model(LotSizingInstance(
        "toy_3x6", capacity, production_time, setup_time, setup_cost, holding_cost, demand
    ))

    # HiGHS solves the master problem and the production plan of each item.
    highs = optimizer_with_attributes(HiGHS.Optimizer, "output_flag" => false)
    config = BranchCutPriceConfig(colgen = ColGenConfig(silent = true), log_level = 0)
    set_optimizer(model, Vertigo.Optimizer(decompose(model), highs, config))
    optimize!(model)

    println("Cheapest plan: ", round(Int, objective_value(model)))
    for i in axes(demand, 1), t in axes(demand, 2)
        units = value(model[:x][i, t])
        if units > 1e-6
            println("Item ", i, ": produce ", round(units; digits = 1), " in period ", t)
        end
    end
    return nothing
end

main()
