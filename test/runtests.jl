using HiGHS
using Test

include("../run.jl")

const EXAMPLE = joinpath(@__DIR__, "..", "instances", "example.json")

@testset "VertigoLotSizingDemo" begin
    # Measured with the code as it was before the demo was restructured.
    @testset "same values as before the restructuring" begin
        inst = read_instance(EXAMPLE)
        compact = compact_model(inst)
        optimize!(compact)
        @test objective_value(compact) ≈ 1375 rtol = 1e-9
        relax_integrality(compact)
        optimize!(compact)
        @test objective_value(compact) ≈ 728.5446428571429 rtol = 1e-9
        root = run_col_gen(_decomposition(inst), ColGenConfig(silent = true))
        @test root.master_lp_obj ≈ 984.99999975 rtol = 1e-9
        search = run_branch_and_price(
            BranchCutPriceWorkspace(_decomposition(inst), BranchCutPriceConfig()))
        @test search.incumbent.obj_value ≈ 1375 rtol = 1e-9
        @test search.best_dual_bound ≈ 1375 rtol = 1e-9
    end
end
