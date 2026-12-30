# The only link between the benchmark and the model: a JSON file in, the unsolved
# model out.

import JSON

include("model.jl")

function build_model(instance_path::String)
    data = JSON.parsefile(instance_path)
    rows = data["demand"]    # one array of periods per item
    demand = [Float64(rows[i][t]) for i in eachindex(rows), t in eachindex(rows[1])]
    return build_model(LotSizingInstance(
        data["name"], Float64.(data["capacity"]), Float64.(data["production_time"]),
        Float64.(data["setup_time"]), Float64.(data["setup_cost"]),
        Float64.(data["holding_cost"]), demand
    ))
end
