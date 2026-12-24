---
title: "Data visualization"
description: "The Makie plotting system, statistical graphics with AlgebraOfGraphics, layouts, themes and export."
weight: 4
---

# 4. Data visualization

**Notebook:** `notebooks/04-data-visualization.ipynb`

**Goals.** You can produce publication-quality figures with Makie, build
statistical graphics from data frames with AlgebraOfGraphics, compose
multi-panel layouts, and export to PNG, SVG and PDF.

## 4.1 The plotting landscape

| Package | Style | Strengths |
|---------|-------|-----------|
| **Makie.jl** (CairoMakie, GLMakie, WGLMakie) | Object-oriented, like Matplotlib | Layouts, performance, interactivity, 3D |
| **AlgebraOfGraphics.jl** | Grammar of graphics on top of Makie | Data-frame driven, like ggplot2 |
| **Plots.jl** + StatsPlots | One API, many back ends | Quick, concise, huge recipe ecosystem |
| **VegaLite.jl**, **PlotlyJS.jl** | Declarative, web based | Interactive HTML output |
| **UnicodePlots.jl** | Text | Plots in a terminal or log file |

This chapter uses **CairoMakie** (vector and raster output, ideal for
notebooks and papers) and **AlgebraOfGraphics**.

```julia
using CairoMakie, AlgebraOfGraphics
using DataFrames, RDatasets, Statistics, Random
```

Makie has three back ends with the same API:

```mermaid
flowchart TD
    M[Makie API] --> C[CairoMakie<br/>static PNG, SVG, PDF]
    M --> G[GLMakie<br/>interactive GPU window, 3D]
    M --> W[WGLMakie<br/>interactive in the browser]
```

## 4.2 Anatomy of a Makie figure

```mermaid
flowchart TD
    F[Figure] --> GL[GridLayout]
    GL --> A1["Axis at fig[1, 1]"]
    GL --> A2["Axis at fig[1, 2]"]
    GL --> CB[Colorbar / Legend]
    A1 --> P1[Plot objects: lines, scatter, ...]
    A2 --> P2[Plot objects: heatmap, ...]
```

- A **Figure** is the canvas.
- An **Axis** lives in a grid cell `fig[row, col]`.
- **Plot objects** are added to an axis with functions ending in `!`.

```julia
x = range(0, 2π; length = 200)

fig = Figure(size = (700, 400))
ax  = Axis(fig[1, 1]; title = "Trigonometric functions", xlabel = "x", ylabel = "f(x)")
lines!(ax, x, sin.(x); label = "sin", linewidth = 2)
lines!(ax, x, cos.(x); label = "cos", linestyle = :dash)
scatter!(ax, x[1:20:end], sin.(x[1:20:end]); markersize = 10)
axislegend(ax; position = :lb)
fig
```

For quick plots the non-mutating form creates figure and axis for you:

```julia
lines(x, sin.(x); axis = (; xlabel = "x", title = "quick plot"))
```

## 4.3 The basic chart types

| Function | Chart |
|----------|-------|
| `lines`, `scatter`, `scatterlines` | Line and point plots |
| `barplot`, `hist`, `density` | Bars and distributions |
| `boxplot`, `violin`, `rainclouds` | Distribution by group |
| `heatmap`, `contour`, `contourf` | Functions of two variables |
| `errorbars`, `band` | Uncertainty |
| `surface`, `meshscatter` | 3D (best with GLMakie) |

```julia
Random.seed!(42)
sample = randn(1000)

fig = Figure(size = (900, 300))
hist(fig[1, 1], sample; bins = 30, axis = (; title = "Histogram"))
CairoMakie.density(fig[1, 2], sample; axis = (; title = "Kernel density"))
boxplot(fig[1, 3], repeat(1:3; inner = 100), randn(300); axis = (; title = "Box plot"))
fig
```

Both Makie and AlgebraOfGraphics export a function called `density`, so the
call is qualified with the module name. The variable is called `sample`
because `data` is the AlgebraOfGraphics function used below.

A heat map of a function $f(x, y) = \sin(x)\cos(y)$:

```julia
xs = range(-π, π; length = 100)
ys = range(-π, π; length = 100)
zs = [sin(x) * cos(y) for x in xs, y in ys]

fig, ax, hm = heatmap(xs, ys, zs; colormap = :viridis)
Colorbar(fig[1, 2], hm; label = "f(x, y)")
fig
```

## 4.4 Layouts

Grid positions can be nested and can span rows or columns.

```julia
fig = Figure(size = (900, 600))
ax_main  = Axis(fig[1, 1:2]; title = "Spanning two columns")
ax_left  = Axis(fig[2, 1];   title = "Bottom left")
ax_right = Axis(fig[2, 2];   title = "Bottom right")

lines!(ax_main, cumsum(randn(500)))
scatter!(ax_left, randn(100), randn(100))
barplot!(ax_right, 1:5, [3, 7, 2, 5, 4])

linkyaxes!(ax_left, ax_right)
Label(fig[0, :], "A composed figure"; fontsize = 20, font = :bold)
fig
```

## 4.5 Statistical graphics with AlgebraOfGraphics

AlgebraOfGraphics (AoG) describes a plot as an *algebraic expression* built
from three kinds of layers:

$$
\text{plot} = \underbrace{\texttt{data(df)}}_{\text{what}} \;*\;
\underbrace{\texttt{mapping(...)}}_{\text{which columns}} \;*\;
\underbrace{\texttt{visual(...)}}_{\text{how}}
$$

- `*` **combines** properties into one layer,
- `+` **overlays** layers.

```julia
iris = dataset("datasets", "iris")

plt = data(iris) *
      mapping(:SepalLength, :SepalWidth; color = :Species) *
      visual(Scatter)
draw(plt)
```

Add a linear fit per group by overlaying a statistical transformation:

```julia
layers = visual(Scatter; alpha = 0.6) + AlgebraOfGraphics.linear()
plt = data(iris) * mapping(:PetalLength, :PetalWidth; color = :Species) * layers
draw(plt; axis = (; title = "Petal size by species"))
```

Faceting (small multiples) is another mapping:

```julia
plt = data(iris) *
      mapping(:SepalLength; layout = :Species, color = :Species) *
      AlgebraOfGraphics.histogram(bins = 15)
draw(plt)
```

| ggplot2 | AlgebraOfGraphics |
|---------|-------------------|
| `ggplot(df, aes(x, y, color = g))` | `data(df) * mapping(:x, :y; color = :g)` |
| `geom_point()` | `visual(Scatter)` |
| `geom_smooth(method = "lm")` | `linear()` |
| `geom_histogram()` | `histogram()` |
| `facet_wrap(~g)` | `mapping(layout = :g)` |
| `facet_grid(r ~ c)` | `mapping(row = :r, col = :c)` |
| `+` (add layer) | `+` (add layer), `*` (combine) |

Long format is the natural input, so reshape with `stack` (chapter 3) first:

```julia
long = stack(iris, Not(:Species); variable_name = :measure, value_name = :cm)
plt  = data(long) * mapping(:Species, :cm; color = :Species, layout = :measure) * visual(BoxPlot)
draw(plt; facet = (; linkyaxes = :none))
```

## 4.6 Themes and colours

```julia
set_theme!(theme_minimal())               # also theme_light, theme_dark, theme_ggplot2
update_theme!(fontsize = 14, Axis = (; xgridvisible = false))

with_theme(theme_dark()) do
    lines(cumsum(randn(300)))
end

set_theme!()                              # reset to the defaults
```

Guidelines for colour:

- Use a **sequential** map (`:viridis`, `:magma`) for ordered data.
- Use a **diverging** map (`:balance`, `:RdBu`) when there is a meaningful
  midpoint.
- Use a **categorical** palette (`Makie.wong_colors()`, colour-blind safe) for
  groups, and keep the number of groups small.

## 4.7 Saving figures

```julia
save("figure.png", fig; px_per_unit = 2)   # raster, 2× resolution
save("figure.svg", fig)                    # vector
save("figure.pdf", fig)                    # vector, for LaTeX
```

In a notebook, choose the inline format once:

```julia
CairoMakie.activate!(type = "svg")         # or "png"
```

## 4.8 Animation and interactivity

Makie plots are driven by `Observable`s: change the value and every dependent
plot updates. `record` turns this into an animation.

```julia
phase = Observable(0.0)
ys = @lift sin.(x .+ $phase)

fig, ax, _ = lines(x, ys)
record(fig, "wave.gif", range(0, 2π; length = 60)) do p
    phase[] = p
end
```

For interactive zooming and 3D rotation use `GLMakie` (desktop) or `WGLMakie`
(browser, works in JupyterLab) instead of `CairoMakie`; the plotting code stays
the same.

## 4.9 The same plot in Plots.jl

If you prefer a terse, Matplotlib-pyplot-like interface:

```julia
using Plots
plot(x, [sin.(x) cos.(x)]; label = ["sin" "cos"], xlabel = "x", title = "Plots.jl")
```

Plots.jl is not part of this tutorial's environment; add it with
`Pkg.add("Plots")` if you want to try it.

## Exercises

1. Plot the density $f(x) = \frac{1}{\sigma\sqrt{2\pi}} e^{-\frac{(x-\mu)^2}{2\sigma^2}}$
   for $\mu = 0$ and $\sigma \in \{0.5, 1, 2\}$ in one axis with a legend.
2. Create a 2 × 2 figure for the `mtcars` data set: a scatter plot of `MPG`
   against `HP`, a histogram of `MPG`, a box plot of `MPG` by `Cyl`, and a bar
   chart of the number of cars per `Cyl`.
3. Use AlgebraOfGraphics to draw `MPG` against `WT` coloured by `Cyl`
   (as a categorical variable) with one regression line per group.
4. Draw a heat map of the correlation matrix of the numeric `iris` columns
   with a diverging colour map and the values printed in the cells.
5. Animate a random walk of 200 steps and save it as a GIF.

## Further reading

- [Makie documentation](https://docs.makie.org/stable/)
- [AlgebraOfGraphics documentation](https://aog.makie.org/stable/)
- [Beautiful Makie gallery](https://beautiful.makie.org/)
- [Plots.jl documentation](https://docs.juliaplots.org/stable/)

Previous: [Data structures and DataFrames](03-data-structures-dataframes.md) · Next: [Querying databases](05-databases.md)
