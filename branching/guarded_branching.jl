# Workaround for wrong `OPTIMAL` and `INFEASIBLE` statuses of Vertigo, which can drop
# a feasible node (Vertigo.jl#221 and #227).

"""
    GuardedBranching(rule) <: AbstractBranchingStrategy

Branch as `rule` does, without dropping a feasible node. There are two causes:

- The time runs out inside a column generation, which can then call the node
  infeasible, or give a wrong bound. So column generation loses its deadline once
  the root has ended in time, and the time limit only stops the search between two
  nodes: a run ends late by one node and its probes. If the root has not ended in
  time, `is_root_complete` stays false and the run proves nothing.
- Strong branching calls a node infeasible from the columns generated so far. The
  node is branched on its most fractional setup instead. If it really is infeasible,
  column generation proves it on its children.
"""
struct GuardedBranching{R} <: Vertigo.Branching.AbstractBranchingStrategy
    rule::R
    is_root_complete::Base.RefValue{Bool}
end

GuardedBranching(rule) = GuardedBranching(rule, Ref(false))

# Vertigo calls it after the column generation of a node, before it branches.
function Vertigo.Branching.on_node_evaluated(guard::GuardedBranching, space, node, cg_output)
    if space.nodes_explored == 1 && time() < space.deadline
        guard.is_root_complete[] = true
        Vertigo.ColGen.set_deadline!(space.ws, Inf)
    end
    return Vertigo.Branching.on_node_evaluated(guard.rule, space, node, cg_output)
end

function Vertigo.Branching.select_branching_variable(
    guard::GuardedBranching, space, node, primal_values::Dict{MOI.VariableIndex,Float64}
)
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
