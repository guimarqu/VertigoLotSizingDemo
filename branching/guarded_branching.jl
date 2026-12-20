# Workaround for wrong `OPTIMAL` and `INFEASIBLE` statuses of Vertigo, which can drop
# a feasible node (Vertigo.jl#221, and ISSUES_DRAFT.md, 4).

"""
    GuardedBranching(rule) <: AbstractBranchingStrategy

Branch as `rule` does, without dropping a feasible node. There are two causes:

- The time runs out inside a column generation, which can then call the node
  infeasible. So every column generation after the root runs to its end, and the
  time limit only stops the search between two nodes: a run ends late by one node
  and its probes. The root keeps the limit, as no branching comes before it.
- Strong branching calls a node infeasible from the columns generated so far. The
  node is branched on its most fractional setup instead. If it really is infeasible,
  column generation proves it on its children.
"""
struct GuardedBranching{R} <: Vertigo.Branching.AbstractBranchingStrategy
    rule::R
end

function Vertigo.Branching.select_branching_variable(
    guard::GuardedBranching, space, node, primal_values::Dict{MOI.VariableIndex,Float64}
)
    Vertigo.ColGen.set_deadline!(space.ws, Inf)
    result = Vertigo.Branching.select_branching_variable(
        guard.rule, space, node, primal_values
    )
    if result.status == Vertigo.Branching.node_infeasible
        return Vertigo.Branching.select_branching_variable(
            Vertigo.Branching.MostFractionalBranching(), space, node, primal_values
        )
    end
    return result
end

function Vertigo.Branching.on_node_evaluated(guard::GuardedBranching, space, node, cg_output)
    return Vertigo.Branching.on_node_evaluated(guard.rule, space, node, cg_output)
end
