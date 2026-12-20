# Reader of the JSON instances.
using JSON

"""
    read_instance(path) -> LotSizingInstance

Read an instance in the JSON format of `instances/`: an object with `name`,
`capacity` (one value per period), `production_time`, `setup_time`,
`setup_cost` and `holding_cost` (one value per item), and `demand` (one array
of periods per item).
"""
function read_instance(path)
    data = JSON.parsefile(path)
    per_item(key) = Float64.(data[key])
    demand = reduce(vcat, permutedims(Float64.(row)) for row in data["demand"])
    inst = LotSizingInstance(
        data["name"], Float64.(data["capacity"]),
        per_item("production_time"), per_item("setup_time"),
        per_item("setup_cost"), per_item("holding_cost"), demand,
    )
    nb_items, nb_periods = size(demand)
    if length(inst.capacity) != nb_periods ||
       any(v -> length(v) != nb_items,
           (inst.production_time, inst.setup_time, inst.setup_cost, inst.holding_cost))
        error("$path: expected $nb_periods capacities and $nb_items values per item")
    end
    return inst
end

"Write an instance in the format that `read_instance` reads."
function write_instance(path, inst)
    (; name, capacity, production_time, setup_time, setup_cost, holding_cost) = inst
    data = (; name, capacity, production_time, setup_time, setup_cost, holding_cost,
        demand = collect.(eachrow(inst.demand)))
    open(path, "w") do io
        # inline_limit keeps each array of items or periods on one line.
        JSON.json(io, data; pretty = 2, inline_limit = maximum(size(inst.demand)) + 1)
        println(io)
    end
    return nothing
end
