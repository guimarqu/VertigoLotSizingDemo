using Random
using Test

include("../run.jl")

const ROOT = normpath(@__DIR__, "..")
const EXAMPLE = joinpath(ROOT, "instances", "example.json")

fetched(name) = joinpath(ROOT, "instances", "trigeiro", "$name.json")

# The single-item subproblem as a MIP. The capacity is out of reach, so the row
# x ≤ M·y of the model only holds the remaining demand.
function solve_item_mip(demand, production_cost, stock_cost, setup_cost)
    inst = LotSizingInstance("item", fill(1e6, length(demand)), [1.0], [0.0],
        [0.0], [0.0], permutedims(demand))
    model = build_model(inst)
    x, s, y = model[:x], model[:s], model[:y]
    @objective(model, Min, sum(
        production_cost[t] * x[1, t] + stock_cost[t] * s[1, t] + setup_cost[t] * y[1, t]
        for t in eachindex(demand)))
    set_optimizer(model, ONE_THREAD_HIGHS)
    set_attribute(model, "mip_rel_gap", 0.0)
    optimize!(model)
    @assert is_solved_and_feasible(model)
    return objective_value(model)
end

# Whether x, s, y is a plan of the single-item problem, and its cost is `value`.
function is_plan_of_value(value, x, s, y, demand, production_cost, stock_cost, setup_cost)
    stock = cumsum(x .- demand)
    cost = sum(production_cost .* x .+ stock_cost .* s .+ setup_cost .* y)
    return s ≈ stock && all(>=(0), stock) && all(>=(0), x) &&
        all(in((0.0, 1.0)), y) && all(y[x .> 0] .== 1) && isapprox(cost, value; atol = 1e-6)
end

# Calls every node infeasible, as strong branching can do wrongly (Vertigo.jl#221).
struct AlwaysInfeasible <: Vertigo.Branching.AbstractBranchingStrategy end

Vertigo.Branching.select_branching_variable(
    ::AlwaysInfeasible, space, node, ::Dict{MOI.VariableIndex,Float64}
) = Vertigo.Branching.BranchingResult(Vertigo.Branching.node_infeasible)

@testset "VertigoLotSizingDemo" begin
    inst = read_instance(EXAMPLE)

    # Measured with the code as it was before the demo was restructured, with the
    # MIP pricer and the default settings of Vertigo.
    @testset "same values as before the restructuring" begin
        before = Settings(pricer = "mip", alpha = 0.0, search = "depth",
            branching = "fractional", heuristic = false)
        @test solve_compact_lp(inst) ≈ 728.5446428571429 rtol = 1e-9
        @test solve_compact(inst).cost ≈ 1375 rtol = 1e-9
        @test solve_root(inst, before).master_lp_obj ≈ 984.99999975 rtol = 1e-9
        result = solve(inst, before)
        @test result.cost ≈ 1375 rtol = 1e-9
        @test result.output.best_dual_bound ≈ 1375 rtol = 1e-9
    end

    @testset "example of the README, $pricer, heuristic $heuristic" for pricer in ("ww", "mip"),
            heuristic in (true, false)
        result = solve(inst, Settings(; pricer, heuristic))
        @test result.status == "OPTIMAL"
        @test result.cost ≈ 1375
        @test result.root_lp ≈ 985 rtol = 1e-6
    end

    @testset "Wagner-Whitin against the MIP" begin
        rng = Xoshiro(1)
        # A negative setup cost is what a branch y ≥ 1 can give.
        for lowest_setup_cost in (0, -60), _ in 1:100
            nb_periods = rand(rng, 1:12)
            demand = [rand(rng) < 0.3 ? 0.0 : Float64(rand(rng, 1:50)) for _ in 1:nb_periods]
            production_cost = 3 .* rand(rng, nb_periods)
            stock_cost = 2 .* rand(rng, nb_periods)
            setup_cost = lowest_setup_cost .+ 150 .* rand(rng, nb_periods)
            costs = (production_cost, stock_cost, setup_cost)
            value, x, s, y = wagner_whitin(demand, costs...)
            @test value ≈ solve_item_mip(demand, costs...) atol = 1e-6
            @test is_plan_of_value(value, x, s, y, demand, costs...)
        end
    end

    @testset "Wagner-Whitin, by hand" begin
        # One setup of 10 and 5 units kept for one period at 1, against two setups.
        value, x, s, y = wagner_whitin([3.0, 5.0], [0.0, 0.0], [1.0, 1.0], [10.0, 10.0])
        @test (value, x, s, y) == (15.0, [8.0, 0.0], [5.0, 0.0], [1.0, 0.0])
        # The setup of period 2 pays off: it is used, or left idle without demand.
        @test wagner_whitin([3.0, 5.0], [0.0, 0.0], [1.0, 1.0], [10.0, -2.0])[1] == 8.0
        @test wagner_whitin([3.0, 0.0], [0.0, 0.0], [1.0, 1.0], [10.0, -2.0])[4] == [1.0, 1.0]
        @test wagner_whitin([0.0], [1.0], [1.0], [5.0]) == (0.0, [0.0], [0.0], [0.0])
        @test_throws ArgumentError wagner_whitin([1.0], [-1.0], [0.0], [0.0])
        @test_throws ArgumentError wagner_whitin([1.0], [0.0], [-1.0], [0.0])
    end

    @testset "check_solution" begin
        (; cost, x, y) = solve_compact(inst)
        @test check_solution(inst, x, y) ≈ cost
        broken(change!) = (plan = (copy(x), copy(y)); change!(plan...); plan)
        t = findfirst(>(1), x[1, :])
        @test_throws ErrorException check_solution(inst, broken((x, y) -> x[1, t] -= 1)...)
        @test_throws ErrorException check_solution(inst, broken((x, y) -> y[1, t] = 0)...)
        @test_throws ErrorException check_solution(inst, broken((x, y) -> y[1, t] = 0.5)...)
        @test_throws ErrorException check_solution(inst, broken((x, y) -> x[1, t] += 1000)...)
    end

    @testset "same root bound with both pricers, $name" for name in ("example", "tr6-15")
        path = name == "example" ? EXAMPLE : fetched(name)
        if isfile(path)
            item = read_instance(path)
            # Without smoothing: with it, the tolerances of HiGHS leave 1.3e-6 on the example.
            ww, mip = (solve_root(item, Settings(; pricer, alpha = 0.0)) for pricer in ("ww", "mip"))
            @test ww.master_lp_obj ≈ mip.master_lp_obj atol = 1e-6
            @test ww.incumbent_dual_bound ≈ mip.incumbent_dual_bound atol = 1e-6
        else
            @test_skip "run tools/fetch_instances.sh"
        end
    end

    # Vertigo.jl#182: without the methods at the end of the pricer file, the check of
    # a heuristic solution throws a MethodError.
    @testset "heuristic solutions are accepted with a pricer" begin
        model = build_model(inst)
        decomposition = _decomposition(inst, model, "ww")
        (; x, y) = solve_compact(inst)
        s = cumsum(x .- inst.demand; dims = 2)
        variables = [vec(model[:x]); vec(model[:s]); vec(model[:y])]
        known = Dict(zip(variables, max.([vec(x); vec(s); round.(vec(y))], 0.0)))
        config(solution) = BranchCutPriceConfig(initial_solution = solution, time_limit = 0.0)
        optimizer = Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config(known))
        MOI.optimize!(optimizer)
        @test optimizer.output.incumbent.obj_value ≈ 1375
        # The rows of the subproblem are really read: a production without setup.
        model = build_model(inst)
        decomposition = _decomposition(inst, model, "ww")
        wrong = Dict(v => known[w] for (v, w) in zip([vec(model[:x]); vec(model[:s])], variables))
        @test_throws ArgumentError Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config(wrong))
    end

    @testset "a node called infeasible by the branching rule is kept" begin
        function solve_example(branching_strategy)
            config = BranchCutPriceConfig(; branching_strategy, node_limit = typemax(Int))
            decomposition = _decomposition(inst, build_model(inst), "ww")
            optimizer = Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config)
            MOI.optimize!(optimizer)
            return optimizer.output
        end
        output = solve_example(GuardedBranching(AlwaysInfeasible()))
        @test string(output.status) == "OPTIMAL"
        @test output.incumbent.obj_value ≈ 1375
        @test output.best_dual_bound ≈ 1375
        # The rule alone really drops the root, which is feasible.
        @test string(solve_example(AlwaysInfeasible()).status) != "OPTIMAL"
    end

    # Vertigo.jl#227. The costs are above the one of an artificial variable, 10000, so
    # some columns stay out of the master in Phase 0. The pricer makes the time run out
    # in its `nb_calls`-th call, for every call of the root.
    @testset "the time limit cuts the root" begin
        costly = LotSizingInstance("costly", inst.capacity, inst.production_time,
            inst.setup_time, 100 .* inst.setup_cost, 100 .* inst.holding_cost, inst.demand)
        optimum, root_lp, time_limit = 137500, 98500, 0.05
        function cutting_pricer(nb_calls)
            calls = 0
            return function (data...)
                calls += 1
                if calls == nb_calls
                    sleep(time_limit)
                end
                return wagner_whitin(data...)
            end
        end
        is_true(status, cost, bound) =
            (isnothing(bound) || bound <= optimum * (1 + 1e-6)) && status != "INFEASIBLE" &&
            (status != "OPTIMAL" || isapprox(cost, optimum; rtol = 1e-6))

        calls = 0
        counting(data...) = (calls += 1; wagner_whitin(data...))
        @test solve_root(costly, Settings(); price = counting).master_lp_obj ≈ root_lp rtol = 1e-6
        nb_wrong_of_vertigo = 0
        for heuristic in (true, false), nb_calls in 1:calls
            settings = Settings(; time_limit, heuristic)
            result = solve(costly, settings; price = cutting_pricer(nb_calls))
            @test (result.status, result.bound, result.root_lp) == ("TIME_LIMIT", nothing, nothing)
            output = result.output
            nb_wrong_of_vertigo +=
                !is_true(string(output.status), result.cost, output.best_dual_bound)
            @test isnothing(solve_root(costly, settings; price = cutting_pricer(nb_calls)))
        end
        # The test reaches the bug: what Vertigo itself answers is sometimes wrong.
        @test nb_wrong_of_vertigo > 0
        println("root cut in $(2calls) runs, $nb_wrong_of_vertigo wrong answers of Vertigo")

        # Limits from 0 to beyond the end of the root, without help from the pricer.
        elapsed = @elapsed solve_root(costly, Settings())
        for time_limit in range(0, 3elapsed; length = 60)
            settings = Settings(; time_limit)
            (; status, cost, bound) = solve(costly, settings)
            @test is_true(status, cost, bound)
            root = solve_root(costly, settings)
            @test isnothing(root) || isapprox(root.master_lp_obj, root_lp; rtol = 1e-6)
        end
    end

    # Vertigo.jl#227: once the time is up, the probes of the root of F1 wrongly find
    # both children infeasible. `GuardedBranching` lets them run to their end.
    @testset "a node is not dropped when the time is up" begin
        if isfile(fetched("F1"))
            f1 = read_instance(fetched("F1"))
            model = build_model(f1)
            guard = _guarded_branching(Settings())
            config = _branch_and_price_config(Settings(), f1, model, guard)
            decomposition = _decomposition(f1, model, "ww")
            space = Vertigo.Optimizer(decomposition, VERTIGO_HIGHS, config).workspace
            cg_output = Vertigo.ColGen.run_column_generation(space.ws)
            values = Vertigo.ColGen.master_lp_primal_values(cg_output)
            node = (; user_data = (; cg_output, branching_var = nothing))
            select(rule) = Vertigo.Branching.select_branching_variable(rule, space, node, values)
            Vertigo.ColGen.set_deadline!(space.ws, time() - 1)
            @test select(guard.rule).status == Vertigo.Branching.node_infeasible
            # The root has ended in time: the probes are no longer cut.
            space.nodes_explored = 1
            Vertigo.Branching.on_node_evaluated(guard, space, node, cg_output)
            @test guard.is_root_complete[]
            @test select(guard.rule).status == Vertigo.Branching.branching_ok
        else
            @test_skip "run tools/fetch_instances.sh"
        end
    end

    # The published optima tell G30 from tr6-15, which is also called G30b.
    @testset "published optimum of $name" for (name, optimum) in ("G30" => 37809, "tr6-15" => 37721)
        if isfile(fetched(name))
            (; cost, x, y) = solve_compact(read_instance(fetched(name)))
            @test cost ≈ optimum atol = 0.5
            @test check_solution(read_instance(fetched(name)), x, y) ≈ cost
        else
            @test_skip "run tools/fetch_instances.sh"
        end
    end

    @testset "tr12-30 of MIPLIB is G69" begin
        miplib = joinpath(ROOT, "instances", "miplib", "tr12-30.json")
        if isfile(miplib)
            a, b = read_instance(miplib), read_instance(fetched("G69"))
            @test all(getfield(a, f) == getfield(b, f)
                      for f in fieldnames(LotSizingInstance) if f != :name)
        else
            @test_skip "run tools/fetch_instances.sh"
        end
    end
end
