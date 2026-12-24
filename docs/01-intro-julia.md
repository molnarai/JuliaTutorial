---
title: "Introduction to Julia"
description: "Syntax, types, functions, multiple dispatch, broadcasting and the package manager."
weight: 1
---

# 1. Introduction to Julia

**Notebook:** `notebooks/01-intro-julia.ipynb`

**Goals.** After this chapter you can read and write idiomatic Julia: variables
and types, collections, control flow, functions, multiple dispatch,
broadcasting, and you can manage packages and environments.

## 1.1 How Julia runs your code

Julia is *just-in-time compiled*. The first time a function is called with a
new combination of argument types, Julia infers the types of everything inside
it and compiles specialised machine code. Later calls reuse that code.

```mermaid
flowchart LR
    S[Source code] --> P[Parse to AST]
    P --> L[Lower and infer types]
    L --> O[LLVM optimisation]
    O --> M[Native machine code]
    M --> C[(Method cache)]
    C -->|next call with same types| R[Run immediately]
    M --> R
```

Two practical consequences:

- The **first call is slow** (compilation), later calls are fast. Measure with
  `@time` twice, or use `@btime` from BenchmarkTools.
- **Put work in functions.** Code inside a function can be specialised; code
  that reads untyped global variables cannot.

## 1.2 Variables and basic types

```julia
x = 42            # Int64
y = 3.14          # Float64
z = 2 + 3im       # Complex{Int64}
r = 3 // 4        # Rational{Int64}
s = "Julia"       # String
c = 'J'           # Char
b = true          # Bool
n = nothing       # the "no value" value
m = missing       # statistical missing value

typeof(x), typeof(y), typeof(r)
```

Unicode names are allowed and common in numerical code. Type `\alpha` and
press Tab to get `α`.

```julia
α = 0.05
σ² = 2.0
2α + σ²          # a number directly before a name means multiplication
```

Strings use double quotes, interpolate with `$`, and concatenate with `*`:

```julia
name = "world"
greeting = "Hello, $(name)! 1 + 1 = $(1 + 1)"
greeting * " 👋"
```

Use `$(...)` whenever the name is followed by a character that could belong
to an identifier: `"$name!"` would look for a variable called `name!`.

### The type hierarchy

Every value has a concrete type, and concrete types are leaves in a tree of
abstract types. Abstract types are what you write in function signatures.

```mermaid
flowchart TD
    Any --> Number
    Any --> AbstractString
    Any --> AbstractArray
    Number --> Real
    Number --> Complex
    Real --> Integer
    Real --> AbstractFloat
    Real --> Rational
    Integer --> Signed
    Integer --> Bool
    Signed --> Int64
    Signed --> Int32
    AbstractFloat --> Float64
    AbstractFloat --> Float32
    AbstractString --> String
```

```julia
Int64 <: Integer <: Real <: Number   # true
supertype(Float64)                   # AbstractFloat
subtypes(Real)
```

## 1.3 Collections

| Collection | Literal | Notes |
|------------|---------|-------|
| `Vector{T}` | `[1, 2, 3]` | Mutable, 1-based, column vector |
| `Matrix{T}` | `[1 2; 3 4]` | Column-major storage |
| `Tuple` | `(1, "a", 2.0)` | Immutable, fixed length |
| `NamedTuple` | `(a = 1, b = "x")` | Immutable record, the row type of tables |
| `Dict{K,V}` | `Dict("a" => 1)` | Hash map |
| `Set{T}` | `Set([1, 2, 2])` | Unique elements |
| `UnitRange` | `1:10` | Lazy, takes no memory |

```julia
v = [10, 20, 30, 40]
v[1]          # 10  -- indexing starts at 1
v[end]        # 40
v[2:3]        # [20, 30]  -- ranges include both ends
push!(v, 50)  # functions ending in ! modify their argument

d = Dict("apples" => 3, "pears" => 5)
d["plums"] = 7
for (k, val) in d
    println(k, " => ", val)
end

nt = (name = "Ada", born = 1815)
nt.name
```

Comprehensions and generators work as in Python:

```julia
squares = [i^2 for i in 1:10 if iseven(i)]
total   = sum(i^2 for i in 1:1_000_000)     # generator: no temporary array
lookup  = Dict(w => length(w) for w in ["alpha", "beta", "gamma"])
```

## 1.4 Control flow

```julia
function classify(x)
    if x < 0
        "negative"
    elseif x == 0
        "zero"
    else
        "positive"
    end                 # the value of the last expression is returned
end

for i in 1:3
    println("i = ", i)
end

k = 0
while k < 3
    k += 1
end

sign_label = x >= 0 ? "non-negative" : "negative"   # ternary
x > 0 && println("positive")                        # short-circuit as one-line if
```

Errors are handled with `try` / `catch` / `finally`:

```julia
try
    sqrt(-1.0)
catch err
    err isa DomainError ? println("not a real number") : rethrow()
end
```

## 1.5 Functions

```julia
# long form
function area(r)
    return π * r^2
end

# short form
area(r) = π * r^2

# anonymous function
sq = x -> x^2

# positional defaults, keyword arguments after the semicolon
function describe(x, digits = 2; prefix = "value")
    "$prefix = $(round(x; digits))"
end

describe(π)
describe(π, 4; prefix = "pi")
```

Functions are first-class values. `map`, `filter`, `reduce` and the `do` block
syntax are used everywhere:

```julia
map(x -> 2x, [1, 2, 3])
filter(isodd, 1:10)

# do-block: the block becomes the FIRST argument of the function
map([1, 2, 3]) do x
    y = x^2
    y + 1
end
```

Chain functions with the pipe operator `|>` or compose them with `∘`:

```julia
1:10 |> collect |> sum
(sqrt ∘ abs)(-16)
```

## 1.6 Broadcasting: the dot

Any function can be applied element-wise by adding a dot. This replaces
NumPy's universal functions and R's implicit vectorisation with one explicit
rule.

```julia
x = [1.0, 2.0, 3.0]
sin.(x)
x .^ 2 .+ 1
f(a, b) = a + 2b
f.(x, 10)                 # scalars are expanded
@. sin(x)^2 + cos(x)^2    # @. puts a dot on every call in the expression
```

The whole dotted expression is *fused* into a single loop without temporary
arrays. For $y_i = \sin^2 x_i + \cos^2 x_i$ Julia compiles exactly the loop you
would write by hand.

## 1.7 Your own types

```julia
struct Point                 # immutable by default
    x::Float64
    y::Float64
end

mutable struct Counter
    n::Int
end

# parametric type: works for any numeric type T
struct Interval{T<:Real}
    lo::T
    hi::T
end

p = Point(1, 2)
p.x
width(i::Interval) = i.hi - i.lo
width(Interval(0.5, 2.0))
```

## 1.8 Multiple dispatch

A function in Julia is a *name*; its *methods* are the implementations for
specific argument types. When you call a function Julia picks the most specific
method for the runtime types of **all** arguments. This is the central
organising idea of the language and replaces classes.

```julia
abstract type Shape end
struct Circle <: Shape
    r::Float64
end
struct Rect <: Shape
    w::Float64
    h::Float64
end

area(s::Circle) = π * s.r^2
area(s::Rect)   = s.w * s.h

# dispatch on two arguments at once
overlap(a::Circle, b::Circle) = "circle-circle test"
overlap(a::Rect,   b::Rect)   = "box-box test"
overlap(a::Shape,  b::Shape)  = "generic fallback"

shapes = [Circle(1.0), Rect(2.0, 3.0)]
sum(area, shapes)
overlap(shapes[1], shapes[2])     # "generic fallback"
```

```mermaid
flowchart TD
    call["overlap(a, b)"] --> q1{types of a and b}
    q1 -->|Circle, Circle| m1[circle-circle method]
    q1 -->|Rect, Rect| m2[box-box method]
    q1 -->|anything else| m3[generic fallback]
```

Because methods are defined outside types, you can extend functions from other
packages for your own types, and other packages' types work with your
functions. This is why Julia packages compose so well.

```julia
import Base: +, show
+(a::Point, b::Point) = Point(a.x + b.x, a.y + b.y)
show(io::IO, p::Point) = print(io, "⟨", p.x, ", ", p.y, "⟩")
Point(1, 2) + Point(3, 4)
```

## 1.9 Performance in five rules

1. Put code in functions; avoid non-`const` globals.
2. Write *type-stable* functions: the return type should depend only on the
   argument types, not on their values. Check with `@code_warntype f(x)`.
3. Preallocate and mutate (`mul!`, `push!`, `.=`) in hot loops.
4. Use views (`@view A[:, 1]`) instead of slices when you do not need a copy.
5. Measure with `@btime` before optimising.

```julia
using BenchmarkTools

function sumsq(v)
    s = zero(eltype(v))
    for x in v
        s += x^2
    end
    s
end

v = rand(10^6)
@btime sumsq($v)            # the $ interpolates the global into the benchmark
@btime sum(abs2, $v)
```

## 1.10 Packages and environments

Julia ships with its package manager, `Pkg`. An *environment* is a folder with
two files:

- `Project.toml` lists the direct dependencies,
- `Manifest.toml` records the exact version of every package, which makes the
  environment reproducible.

```julia
using Pkg
Pkg.activate(".")          # use the environment in the current folder
Pkg.add("DataFrames")      # add a dependency
Pkg.status()
Pkg.instantiate()          # install everything recorded in Manifest.toml
```

In the REPL press `]` to enter package mode (`pkg> add DataFrames`), `?` for
help mode and `;` for shell mode.

`using Foo` brings the exported names of `Foo` into scope; `import Foo` only
brings the module name, so you write `Foo.bar`.

## 1.11 Coming from Python or R

| Task | Python | R | Julia |
|------|--------|---|-------|
| First index | `a[0]` | `a[1]` | `a[1]` |
| Last element | `a[-1]` | `tail(a, 1)` | `a[end]` |
| Range | `range(1, 11)` | `1:10` | `1:10` |
| Element-wise call | `np.sin(a)` | `sin(a)` | `sin.(a)` |
| Matrix product | `A @ B` | `A %*% B` | `A * B` |
| Power | `a ** 2` | `a ^ 2` | `a ^ 2` |
| Not equal | `!=` | `!=` | `!=` or `≠` |
| Logical and / or | `and`, `or` | `&&`, `\|\|` | `&&`, `\|\|` |
| Missing value | `None`, `np.nan` | `NA` | `missing` |
| Anonymous function | `lambda x: x + 1` | `\(x) x + 1` | `x -> x + 1` |
| String formatting | `f"{x}"` | `paste0(x)` | `"$x"` |
| Block end | indentation | `}` | `end` |

## Exercises

1. Write `fizzbuzz(n)` that returns a vector of strings for `1:n`.
2. Implement `mymean(v)` with a loop and compare its speed to
   `Statistics.mean` using `@btime`.
3. Define a type `Temperature{T}` with a field `kelvin` and two functions
   `celsius(t)` and `fahrenheit(t)`. Add a `show` method that prints
   `293.15 K`.
4. Add a `Triangle <: Shape` with three side lengths and an `area` method that
   uses Heron's formula
   $A = \sqrt{s(s-a)(s-b)(s-c)}$ with $s = \tfrac{1}{2}(a+b+c)$.
5. Use a comprehension to build the $10 \times 10$ multiplication table as a
   `Matrix{Int}`.

## Further reading

- [The Julia manual](https://docs.julialang.org/en/v1/)
- [Noteworthy differences from other languages](https://docs.julialang.org/en/v1/manual/noteworthy-differences/)
- [Performance tips](https://docs.julialang.org/en/v1/manual/performance-tips/)

Next: [Linear algebra](02-linear-algebra.md)
