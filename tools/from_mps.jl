# Convert a Trigeiro lot sizing instance of MIPLIB (tr12-30) from MPS to the
# JSON format of instances/.
#
#   julia --project=. tools/from_mps.jl tr12-30.mps instances/tr12-30.json
#
# The MPS names give the structure: x..IILTT production, y..IILTT setup and
# s...IITT stock of item II in period TT; FL..IITT the flow balance, whose
# right-hand side is the demand; CCAP01TT the capacity of period TT. The VUB
# rows (x ≤ M·y) are not read: model.jl builds its own.
using JSON, JuMP

function per_item(values, what)
    for (i, row) in enumerate(eachrow(values))
        allequal(row) || error("$what of item $i changes over time: $(unique(row))")
    end
    return values[:, 1]
end

function _found(ref, n)
    isnothing(ref) && error("nothing named $n in the MPS file")
    return ref
end

function convert_instance(mps_path)
    model = read_from_file(mps_path)
    obj = objective_function(model)
    var(n) = _found(variable_by_name(model, n), n)
    con(n) = _found(constraint_by_name(model, n), n)

    ys = filter(n -> startswith(n, "y.."), name.(all_variables(model)))
    nb_items = maximum(parse(Int, n[4:5]) for n in ys)
    nb_periods = maximum(parse(Int, n[7:8]) for n in ys)
    items, periods = 1:nb_items, 1:nb_periods
    x(i, t) = var("x..$(lpad(i, 2, '0'))1$(lpad(t, 2, '0'))")
    y(i, t) = var("y..$(lpad(i, 2, '0'))1$(lpad(t, 2, '0'))")
    s(i, t) = var("s...$(lpad(i, 2, '0'))$(lpad(t, 2, '0'))")
    capacity(t) = con("CCAP01$(lpad(t, 2, '0'))")

    # Every cost must be on y or s, and the balance must be s[t-1] + x - s[t].
    for (v, _) in obj.terms
        startswith(name(v), "x") && error("production has a cost: $(name(v))")
    end
    for i in items, t in periods
        balance = con("FL..$(lpad(i, 2, '0'))$(lpad(t, 2, '0'))")
        coefs = (normalized_coefficient(balance, x(i, t)), normalized_coefficient(balance, s(i, t)),
                 t == 1 ? 1.0 : normalized_coefficient(balance, s(i, t - 1)))
        coefs == (1.0, -1.0, 1.0) || error("unexpected balance for item $i, period $t: $coefs")
    end

    cap(i, t, v) = normalized_coefficient(capacity(t), v(i, t))
    return (
        name = first(splitext(basename(mps_path))),
        capacity = [normalized_rhs(capacity(t)) for t in periods],
        production_time = per_item([cap(i, t, x) for i in items, t in periods], "production time"),
        setup_time = per_item([cap(i, t, y) for i in items, t in periods], "setup time"),
        setup_cost = per_item([coefficient(obj, y(i, t)) for i in items, t in periods], "setup cost"),
        holding_cost = per_item([coefficient(obj, s(i, t)) for i in items, t in periods], "holding cost"),
        demand = [[normalized_rhs(con("FL..$(lpad(i, 2, '0'))$(lpad(t, 2, '0'))")) for t in periods]
                  for i in items],
    )
end

function main(args)
    length(args) == 2 || error("usage: julia --project=. tools/from_mps.jl INSTANCE.mps OUTPUT.json")
    inst = convert_instance(args[1])
    open(args[2], "w") do io
        # inline_limit keeps each array of items or periods on one line.
        limit = max(length(inst.capacity), length(inst.demand)) + 1
        JSON.json(io, inst; pretty=2, inline_limit=limit)
        println(io)
    end
    println("wrote ", args[2], ": ", length(inst.demand), " items, ", length(inst.capacity), " periods")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
