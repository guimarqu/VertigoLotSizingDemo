# Workaround for a wrong `OPTIMAL` of Vertigo (ISSUES_DRAFT.md, 4). When
# the time runs out inside a column generation, Vertigo can call the node infeasible
# and drop it: its bound, and even its status, are then wrong.

"""
    CompleteRuns(rule) <: AbstractBranchingStrategy

Branch as `rule` does, and let every column generation after the root run to its end.

The time limit still stops the search between two nodes: a run ends late by one node
and its probes. The root keeps the limit, as no branching comes before it.
"""
struct CompleteRuns{R} <: Vertigo.Branching.AbstractBranchingStrategy
    rule::R
end

function Vertigo.Branching.select_branching_variable(
    strategy::CompleteRuns, space, node, primal_values::Dict{MOI.VariableIndex,Float64}
)
    Vertigo.ColGen.set_deadline!(space.ws, Inf)
    return Vertigo.Branching.select_branching_variable(
        strategy.rule, space, node, primal_values
    )
end

function Vertigo.Branching.on_node_evaluated(strategy::CompleteRuns, space, node, cg_output)
    return Vertigo.Branching.on_node_evaluated(strategy.rule, space, node, cg_output)
end
