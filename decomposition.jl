# How the model of `model.jl` splits by item, for the branch-and-price of Vertigo.

using Vertigo

# One subproblem per item: a column is the production plan of one item over the
# horizon, and each item has exactly one plan. Only the capacity links the items.
# `setup` is a row of the model above, not the `setup()` annotation of Vertigo.
function decompose(model)
    decomposition, _ = @dantzig_wolfe model begin
        x[i, _] => subproblem(i)
        s[i, _] => subproblem(i)
        y[i, _] => subproblem(i)
        balance[i, _] => subproblem(i)
        setup[i, _] => subproblem(i)
        capa[_] => master()
    end
    return decomposition
end
