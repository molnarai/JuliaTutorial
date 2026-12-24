---
title: "Julia for Data Scientists"
description: "A hands-on tutorial that takes data scientists from first steps in Julia to databases, parallel computing, machine learning, LLMs and deep learning."
weight: 0
---

# Julia for Data Scientists

This tutorial is written for people who already do data science in Python or R
and want to become productive in Julia. Every chapter has a companion Jupyter
notebook in the `notebooks` folder with runnable demos and exercises.

## Chapters

| # | Chapter | Notebook |
|---|---------|----------|
| 1 | [Introduction to Julia](01-intro-julia.md) | `01-intro-julia.ipynb` |
| 2 | [Linear algebra](02-linear-algebra.md) | `02-linear-algebra.ipynb` |
| 3 | [Data structures, DataFrames and tables](03-data-structures-dataframes.md) | `03-data-structures-dataframes.ipynb` |
| 4 | [Data visualization](04-data-visualization.md) | `04-data-visualization.ipynb` |
| 5 | [Querying databases: SQL, SPARQL, Cypher](05-databases.md) | `05-databases.ipynb` |
| 6 | [Parallel processing](06-parallel-processing.md) | `06-parallel-processing.ipynb` |
| 7 | [Statistics and machine learning](07-statistics-machine-learning.md) | `07-statistics-machine-learning.ipynb` |
| 8 | [Large language model inference](08-llm-inference.md) | `08-llm-inference.ipynb` |
| 9 | [Deep learning and pretrained models](09-deep-learning.md) | `09-deep-learning.ipynb` |

## How the chapters build on each other

```mermaid
flowchart TD
    A[1 Intro to Julia] --> B[2 Linear algebra]
    A --> C[3 Data structures and DataFrames]
    C --> D[4 Visualization]
    C --> E[5 Databases]
    A --> F[6 Parallel processing]
    B --> G[7 Statistics and ML]
    C --> G
    D --> G
    A --> H[8 LLM inference]
    G --> I[9 Deep learning]
    B --> I
    H --> I
```

## Why Julia for data science?

Julia was designed to solve the *two-language problem*: prototyping in a slow,
convenient language and rewriting the hot loops in a fast, inconvenient one.
Julia code is compiled to native machine code just before it runs, so a plain
`for` loop is as fast as vectorised code, and often as fast as C.

| You know | In Julia you will recognise | What is different |
|----------|-----------------------------|-------------------|
| Python / NumPy | Dynamic typing, REPL, notebooks, list comprehensions | 1-based indexing, arrays are built in, loops are fast |
| R / tidyverse | Data frames, pipes, missing values, statistics as a first-class concern | Functions dispatch on *all* argument types, not only the first |
| MATLAB | Matrix syntax, `A \ b`, `.*` broadcasting | Free, general-purpose language with a package manager |
| SQL | Split-apply-combine, joins | Queries are ordinary function calls on tables |

## Setup

1. Install Julia (1.10 or newer) with [juliaup](https://github.com/JuliaLang/juliaup):

   ```bash
   curl -fsSL https://install.julialang.org | sh
   ```

2. Install JupyterLab (any Python environment works):

   ```bash
   pip install jupyterlab
   ```

3. From the root of this repository, install the packages pinned in
   `Project.toml` and register the Julia kernel:

   ```bash
   julia --project=. -e 'using Pkg; Pkg.instantiate(); using IJulia; IJulia.installkernel("Julia")'
   ```

4. Start JupyterLab and open the `notebooks` folder:

   ```bash
   jupyter lab
   ```

5. Chapter 5 needs three database servers. Start them with Docker:

   ```bash
   docker compose up -d
   ```

Every notebook begins by activating the project environment, so all chapters
use the same package versions.

## Conventions

- Code that you can type at the `julia>` prompt is shown in `julia` blocks.
- Mathematics is written in LaTeX: inline as $a^2 + b^2 = c^2$ and as display
  formulas such as

$$
\hat{\beta} = (X^\top X)^{-1} X^\top y
$$

- Diagrams are written in Mermaid.
- Each chapter ends with exercises. The notebook has a stub cell for each of
  the first few and worked solutions at the end.
