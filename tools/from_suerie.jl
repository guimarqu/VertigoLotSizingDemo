# Convert the instances of Trigeiro, Thomas and McClain (1989) from the files of
# https://suerie.de/testsets/clspl/ to the JSON format of `read_instance`.
#
#   julia --project=. tools/from_suerie.jl EXTRACTED_ARCHIVE conv_ttm_new.txt OUTPUT_FOLDER
#
# The archive has one folder `test0NNN` per instance, with one file per field;
# `conv_ttm_new.txt` gives the original name of each number.

include("../model.jl")
include("read_instance.jl")

# The instances tr* of LOTSIZELIB, under the name they have in the original set.
# tr6-15 is G30 with a production time of 1 for every item, also called G30b:
# de Araujo et al. (2015), tables 4 and 5, and Miller et al. (2000), table 1.
const LOTSIZELIB_NAMES = Dict(
    "tr6-15" => "G30", "tr6-30" => "G62", "tr12-15" => "G53",
    "tr12-30" => "G69", "tr24-15" => "G57", "tr24-30" => "G72",
)

function read_suerie(folder, name)
    numbers(file) = [parse(Float64, m.match)
                     for m in eachmatch(r"-?\d+(\.\d+)?", read(joinpath(folder, file), String))]
    # Rows of `machine, item, value`.
    per_item(file) = numbers(file)[3:3:end]

    nb_items, nb_periods, nb_machines = Int.(numbers("index.prn")[1:3])
    nb_machines == 1 || error("$name: $nb_machines machines")
    all(iszero, numbers("l0.prn")) || error("$name: there is an initial stock")
    demand = permutedims(reshape(numbers("p-bedarf.prn"), nb_periods, nb_items))
    inst = LotSizingInstance(
        name, numbers("kapaz.prn"), per_item("prodkoef.prn"), per_item("ruestz.prn"),
        numbers("ruestk.prn"), numbers("lagkost.prn"), demand
    )
    if length(inst.capacity) != nb_periods ||
       any(field -> length(field) != nb_items,
           (inst.production_time, inst.setup_time, inst.setup_cost, inst.holding_cost))
        error("$name: the files do not match $nb_items items and $nb_periods periods")
    end
    return inst
end

# The same instance under another name, with other production times.
function _renamed(inst, name; production_time = inst.production_time)
    return LotSizingInstance(name, inst.capacity, production_time, inst.setup_time,
        inst.setup_cost, inst.holding_cost, inst.demand)
end

function convert_archive(archive, names_path, output)
    mkpath(output)
    instances = Dict{String,LotSizingInstance}()
    for m in eachmatch(r"TTM:(\w+)(?:\.dat)?\s+New format:\s*(\d+)", read(names_path, String))
        name, number = uppercase(m[1]), lpad(m[2], 4, '0')
        instances[name] = read_suerie(joinpath(archive, "test$number"), name)
    end
    for (name, original) in LOTSIZELIB_NAMES
        source = instances[original]
        production_time = name == "tr6-15" ? ones(length(source.production_time)) : source.production_time
        instances[name] = _renamed(source, name; production_time)
    end
    for (name, inst) in instances
        write_instance(joinpath(output, "$name.json"), inst)
    end
    return length(instances)
end

function main(args)
    length(args) == 3 || error(
        "usage: julia --project=. tools/from_suerie.jl EXTRACTED_ARCHIVE conv_ttm_new.txt OUTPUT_FOLDER")
    println("wrote ", convert_archive(args...), " instances in ", args[3])
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
