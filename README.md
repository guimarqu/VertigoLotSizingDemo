# Vertigo lot sizing demo

## The problem

A factory makes several items on one machine, over a horizon of a few weeks. Each
item has a known demand in each period, which must be delivered on time. Making
something early costs stock. Making it in small batches costs setups, and each
setup also takes machine time. The machine has a limited time per period, shared by
all the items. The goal is to meet the demand at the lowest setup and stock cost.

Data: demand `d[i,t]`, capacity `C[t]`, unit production time `a[i]`, setup time
`st[i]`, setup cost `f[i]`, holding cost `h[i]`. Variables: production `x[i,t]`,
stock at the end of the period `s[i,t]`, setup `y[i,t]`.

```math
\begin{aligned}
\min\ & \sum_{i,t} f_i\, y_{it} + h_i\, s_{it} \\
\text{s.t. } & s_{i,t-1} + x_{it} - s_{it} = d_{it} && \forall i, t \quad (s_{i0} = 0)\\
& x_{it} \le M_{it}\, y_{it} && \forall i, t \\
& \sum_i a_i\, x_{it} + st_i\, y_{it} \le C_t && \forall t \\
& x, s \ge 0,\quad y \in \{0, 1\}
\end{aligned}
```

with `M[i,t] = min(d[i,t] + … + d[i,T], (C[t] - st[i]) / a[i])`. There is no backlog,
no overtime, no initial stock and no production cost.

## Instances and BKS

- **Instances**: those of Trigeiro, Thomas and McClain (1989), from the
  [test sets of C. Sürie](https://suerie.de/testsets/clspl/). They state no licence, so they are downloaded, not
  copied here.
- **BKS**, set `tr`: Miller, Nemhauser and Savelsbergh (2000),
  [CORE discussion paper 2000/39](https://research.dial.uclouvain.be/bitstreams/ff9424fb-2a44-4ab2-b982-80b3dd5a7a8d/download),
  Table 1.
- **BKS**, set `G`: de Araujo et al. (2015),
  [INFORMS Journal on Computing 27(3)](https://repositorio.unesp.br/bitstream/handle/11449/160923/WOS000363520800001.pdf?sequence=1),
  Table 5a.
- **BKS**, set `F`: the file
  [`ls-trigeiro.solu`](https://github.com/scipopt/gcg/blob/3cfc8ce415/check/testset/ls-trigeiro.solu) of the
  solver GCG.
- No published value was found for the sets `E`, `W` and `X`, for most of `G`, and for F43.

The values are in [`benchmark/bks.csv`](benchmark/bks.csv), each with its source.
