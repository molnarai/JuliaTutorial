---
title: "Data structures, DataFrames and tables"
description: "Built-in collections, missing values, the Tables.jl interface, DataFrames.jl, split-apply-combine, joins, reshaping and file formats."
weight: 3
---

# 3. Data structures, DataFrames and tables

**Notebook:** `notebooks/03-data-structures-dataframes.ipynb`

**Goals.** You can choose the right container, handle missing data, read and
write CSV, Arrow and JSON files, and do the full data-wrangling cycle with
DataFrames.jl: select, filter, transform, group, join and reshape.

```julia
using DataFrames, CSV, Arrow, JSON3, Tables
using CategoricalArrays, DataFramesMeta, Statistics, Dates
```

## 3.1 Choosing a container

```mermaid
flowchart TD
    Q{What do you store?} -->|ordered values of one type| V[Vector]
    Q -->|fixed small record| NT[NamedTuple or struct]
    Q -->|key to value lookup| D[Dict]
    Q -->|membership tests| S[Set]
    Q -->|rows and columns| T{Size and source}
    T -->|fits in memory| DF[DataFrame]
    T -->|columnar file on disk| AR[Arrow.Table]
    T -->|lives in a database| DB[Query result, see chapter 5]
```

```julia
# NamedTuple: a lightweight row
row = (id = 1, name = "Ada", score = 9.5)
row.name

# Dict with typed keys and values
stock = Dict{String,Int}("apples" => 3)
get(stock, "pears", 0)             # default if the key is absent
stock["pears"] = get(stock, "pears", 0) + 2
haskey(stock, "apples")

# Set
seen = Set(["a", "b"])
"a" in seen
union(seen, ["c"])

# Vector of NamedTuples is already a table
people = [(name = "Ada", born = 1815), (name = "Alan", born = 1912)]
```

## 3.2 Missing values

`missing` propagates through computations, like `NA` in R. A column that may
contain missing values has the element type `Union{Missing, T}`.

```julia
x = [1.0, missing, 3.0]
sum(x)                       # missing
sum(skipmissing(x))          # 4.0
coalesce.(x, 0.0)            # replace missing by 0.0
ismissing.(x)
```

Three-valued logic applies: `missing > 1` is `missing`, and
`true | missing` is `true`.

## 3.3 The Tables.jl interface

Julia has many table types (DataFrame, Arrow table, CSV file, database
cursor). They all implement one small interface, **Tables.jl**, so any source
can feed any sink.

```mermaid
flowchart LR
    subgraph Sources
        CSVf[CSV.File]
        ARf[Arrow.Table]
        DBq[Database query]
        NTv[Vector of NamedTuples]
    end
    subgraph Sinks
        DFs[DataFrame]
        CSVw[CSV.write]
        ARw[Arrow.write]
        DBl[Database load]
    end
    CSVf --> T((Tables.jl))
    ARf --> T
    DBq --> T
    NTv --> T
    T --> DFs
    T --> CSVw
    T --> ARw
    T --> DBl
```

```julia
df = DataFrame(people)             # NamedTuples -> DataFrame
Tables.columntable(df)             # DataFrame -> NamedTuple of vectors
Tables.rowtable(df)                # DataFrame -> Vector of NamedTuples
```

## 3.4 Creating and inspecting a DataFrame

```julia
df = DataFrame(
    id     = 1:6,
    name   = ["Ada", "Alan", "Grace", "Edsger", "Barbara", "Donald"],
    dept   = ["math", "cs", "cs", "cs", "cs", "math"],
    salary = [5200.0, 6100.0, missing, 5800.0, 6400.0, 5500.0],
    start  = Date.([2019, 2020, 2018, 2021, 2017, 2022], 1, 1),
)

first(df, 3)
size(df)
names(df)
describe(df)
```

### Column access

| Syntax | Returns | Copy? |
|--------|---------|-------|
| `df.salary` or `df[!, :salary]` | The column vector itself | No |
| `df[:, :salary]` | A copy of the column | Yes |
| `df[2, :name]` | One cell | |
| `df[1:2, [:name, :dept]]` | A new DataFrame | Yes |
| `@view df[1:2, :]` | A view (SubDataFrame) | No |

Column names are `Symbol`s (`:salary`) or strings (`"salary"`).

## 3.5 The verbs

DataFrames.jl has five central functions. They all accept the same
*source => function => target* mini-language.

| Function | Purpose | dplyr | pandas |
|----------|---------|-------|--------|
| `select` | Choose or compute columns, drop the rest | `select`, `transmute` | `df[[...]]` |
| `transform` | Add columns, keep the rest | `mutate` | `assign` |
| `subset` | Keep rows | `filter` | `query` |
| `combine` | Aggregate | `summarise` | `agg` |
| `sort` | Order rows | `arrange` | `sort_values` |

Add `!` (for example `transform!`) to modify the DataFrame in place.

```julia
select(df, :name, :salary)
select(df, Not(:id))
select(df, :name, :salary => (s -> s ./ 1000) => :salary_k)

# ByRow applies a function to each row instead of to whole columns
transform(df, :start => ByRow(year) => :start_year)

subset(df, :dept => ByRow(==("cs")), :salary => ByRow(>(6000)); skipmissing = true)

sort(df, [:dept, order(:salary, rev = true)])

combine(df, :salary => (s -> mean(skipmissing(s))) => :mean_salary, nrow => :n)
```

The pattern is

$$
\text{source columns} \;\Rightarrow\; \text{function} \;\Rightarrow\; \text{target column name}
$$

and the function receives **whole columns** unless it is wrapped in `ByRow`.

## 3.6 Split-apply-combine

```julia
gdf = groupby(df, :dept)

combine(gdf,
    nrow => :n,
    :salary => (s -> mean(skipmissing(s))) => :mean_salary,
    :start  => minimum => :first_start,
)

# transform on a grouped frame = window function
transform(gdf, :salary => (s -> s .- mean(skipmissing(s))) => :salary_centered)
```

```mermaid
flowchart LR
    DF[DataFrame] -->|groupby| G1[group cs]
    DF -->|groupby| G2[group math]
    G1 -->|apply| R1[summary cs]
    G2 -->|apply| R2[summary math]
    R1 -->|combine| OUT[Result]
    R2 -->|combine| OUT
```

## 3.7 Readable pipelines with DataFramesMeta

DataFramesMeta.jl provides macros that let you write column names directly,
and `@chain` threads the result through the steps like `%>%` in R.

```julia
@chain df begin
    @rsubset(!ismissing(:salary))
    @rtransform(:tenure = 2025 - year(:start))
    groupby(:dept)
    @combine(:n = length(:salary), :mean_salary = mean(:salary), :mean_tenure = mean(:tenure))
    @orderby(-:mean_salary)
end
```

Macros starting with `@r` work row by row (`@rsubset`, `@rtransform`); the
others work on whole columns.

## 3.8 Joins

```julia
depts = DataFrame(dept = ["cs", "math", "physics"],
                  building = ["Turing Hall", "Noether Hall", "Curie Hall"])

innerjoin(df, depts; on = :dept)
leftjoin(df, depts; on = :dept)
outerjoin(df, depts; on = :dept)
antijoin(depts, df; on = :dept)      # departments without people
```

| Join | Keeps |
|------|-------|
| `innerjoin` | Rows with a match in both tables |
| `leftjoin` / `rightjoin` | All rows of the left / right table |
| `outerjoin` | All rows of both tables |
| `semijoin` | Left rows that have a match (no columns added) |
| `antijoin` | Left rows that have **no** match |
| `crossjoin` | Cartesian product |

Use `on = :a => :b` when the key columns have different names.

## 3.9 Reshaping

```julia
wide = DataFrame(city = ["Atlanta", "Boston"], y2023 = [10.5, 8.1], y2024 = [11.0, 8.4])

long = stack(wide, Not(:city); variable_name = :year, value_name = :value)
unstack(long, :city, :year, :value)
```

```mermaid
flowchart LR
    W["wide: one row per city,<br/>one column per year"] -->|stack| L["long: one row per<br/>city-year pair"]
    L -->|unstack| W
```

## 3.10 Missing data and categorical data in tables

```julia
dropmissing(df, :salary)
transform(df, :salary => (s -> coalesce.(s, mean(skipmissing(s)))) => :salary)

df.dept = categorical(df.dept)       # like factor in R
levels(df.dept)
levels!(df.dept, ["math", "cs"])     # set the order
```

## 3.11 Reading and writing files

```julia
CSV.write("people.csv", df)
df2 = CSV.read("people.csv", DataFrame; missingstring = ["", "NA"], dateformat = "yyyy-mm-dd")

Arrow.write("people.arrow", df)                 # columnar, typed, zero-copy on read
df3 = DataFrame(Arrow.Table("people.arrow"))

json = JSON3.write(Tables.rowtable(df))         # array of objects
df4  = DataFrame(JSON3.read(json))
```

| Format | Package | When to use |
|--------|---------|-------------|
| CSV | CSV.jl | Exchange with humans and spreadsheets |
| Arrow / Feather | Arrow.jl | Fast exchange with Python, R, Spark; memory mapping |
| Parquet | Parquet2.jl | Data lakes, columnar compression |
| JSON | JSON3.jl | Web APIs |
| Excel | XLSX.jl | When you must |

For larger-than-memory data and SQL on files, DuckDB.jl works well together
with DataFrames.

## 3.12 Performance notes

- A DataFrame is not type-stable by design: the compiler does not know the
  column types. Pass **columns** to a function (a *function barrier*) for
  tight loops: `mykernel(df.x, df.y)`.
- `df[!, :col]` avoids a copy, `df[:, :col]` makes one.
- Many `combine` reductions (`sum`, `mean`, `minimum`, `length`, ...) on
  grouped frames use optimised fast paths, and grouping is multi-threaded.

## Exercises

1. Load the `iris` data set (`RDatasets.dataset("datasets", "iris")`) and
   compute the mean and standard deviation of every numeric column per
   species.
2. Add a column `PetalRatio = PetalLength / PetalWidth` and find the five
   flowers with the largest ratio.
3. Reshape the result of exercise 1 into long format with columns
   `Species`, `variable`, `statistic`, `value`.
4. Create a second table that maps species to a made-up `Habitat` and join
   it to the data. What happens with `leftjoin` if one species is absent?
5. Write the data to CSV and Arrow, read both back and compare the column
   types with `eltype.(eachcol(df))`.

## Further reading

- [DataFrames.jl documentation](https://dataframes.juliadata.org/stable/)
- [DataFramesMeta.jl](https://juliadata.org/DataFramesMeta.jl/stable/)
- [Tables.jl](https://tables.juliadata.org/stable/)
- Bogumił Kamiński, *Julia for Data Analysis* (Manning)

Previous: [Linear algebra](02-linear-algebra.md) · Next: [Data visualization](04-data-visualization.md)
