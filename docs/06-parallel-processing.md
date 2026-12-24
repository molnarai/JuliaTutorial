---
title: "Parallel processing"
description: "Multi-threading with shared memory, multi-processing with distributed memory, SharedArrays, and how to choose between them."
weight: 6
---

# 6. Parallel processing with shared and distributed memory

**Notebook:** `notebooks/06-parallel-processing.ipynb`

**Goals.** You can speed up computations with threads (shared memory) and
with worker processes (distributed memory), you recognise and avoid data
races, and you can estimate what speed-up to expect.

## 6.1 Four kinds of parallelism

| Kind | Julia tool | Memory | Typical use |
|------|-----------|--------|-------------|
| Asynchronous tasks | `@async`, `Channel` | Shared, one core | Waiting on I/O: web requests, databases |
| Multi-threading | `Threads.@threads`, `Threads.@spawn`, OhMyThreads.jl | **Shared** | CPU-bound loops on one machine |
| Multi-processing | Distributed.jl: `pmap`, `@distributed` | **Distributed** | Several machines, clusters, isolation |
| GPU | CUDA.jl, Metal.jl, AMDGPU.jl | Device | Dense array arithmetic, deep learning |

```mermaid
flowchart TB
    subgraph SM["Shared memory: one process, many threads"]
        direction LR
        T1[Thread 1] --- H[(One heap:<br/>all threads see the same arrays)]
        T2[Thread 2] --- H
        T3[Thread 3] --- H
    end
    subgraph DM["Distributed memory: many processes"]
        direction LR
        P1["Process 1 (driver)<br/>own heap"] <-->|messages:<br/>serialised data| P2["Worker 2<br/>own heap"]
        P1 <-->|messages| P3["Worker 3<br/>own heap"]
    end
```

- With **threads**, data is shared for free, but you must prevent two threads
  from writing the same memory.
- With **processes**, nothing is shared, so there are no data races, but
  every argument and result is copied between processes.

## 6.2 How much faster can it get?

If a fraction $p$ of the run time can be parallelised and you use $n$ workers,
**Amdahl's law** gives the speed-up

$$
S(n) = \frac{1}{(1 - p) + \dfrac{p}{n}}, \qquad \lim_{n \to \infty} S(n) = \frac{1}{1 - p}
$$

With $p = 0.9$ the speed-up can never exceed 10, no matter how many cores you
add. The *parallel efficiency* is $E(n) = S(n) / n$.

**Gustafson's law** is the optimistic counterpart for problems that grow with
the machine: $S(n) = (1 - p) + p\,n$.

## 6.3 Multi-threading (shared memory)

### Starting Julia with threads

The number of threads is fixed when Julia starts.

```bash
julia --threads=auto          # or -t 8
export JULIA_NUM_THREADS=8    # picked up by the Jupyter kernel as well
```

For Jupyter, install a kernel with threads enabled:

```julia
using IJulia
IJulia.installkernel("Julia (8 threads)"; env = Dict("JULIA_NUM_THREADS" => "8"))
```

```julia
using Base.Threads: @threads, nthreads, Atomic, atomic_add!
nthreads()
```

The examples write `Threads.@spawn` in full, because the `Distributed`
package used later in this chapter exports a different macro with the same
name.

### Parallel loops

```julia
function par_map_sqrt(v)
    out = similar(v)
    @threads for i in eachindex(v)
        out[i] = sqrt(v[i])        # every iteration writes its own slot: safe
    end
    out
end
```

### Data races

A *data race* happens when two threads access the same memory and at least
one of them writes. The result is silently wrong.

```julia
# WRONG: all threads update the same variable
function racy_sum(v)
    s = 0.0
    @threads for i in eachindex(v)
        s += v[i]
    end
    s
end
```

```mermaid
sequenceDiagram
    participant A as Thread A
    participant S as shared s
    participant B as Thread B
    A->>S: read s (10)
    B->>S: read s (10)
    A->>S: write 10 + 3 = 13
    B->>S: write 10 + 5 = 15
    Note over S: the update of thread A is lost
```

Three correct alternatives:

```julia
# 1. Split into chunks, one task and one local accumulator per chunk
function chunked_sum(v; ntasks = nthreads())
    chunks = Iterators.partition(eachindex(v), cld(length(v), ntasks))
    tasks = map(chunks) do idx
        Threads.@spawn sum(@view v[idx])
    end
    sum(fetch, tasks)
end

# 2. An atomic variable (fine for counters, slow for heavy use)
function atomic_count(v)
    n = Atomic{Int}(0)
    @threads for x in v
        x > 0.5 && atomic_add!(n, 1)
    end
    n[]
end

# 3. A lock around the critical section
function locked_collect(v)
    out = Float64[]
    lk = ReentrantLock()
    @threads for x in v
        x > 0.99 && lock(() -> push!(out, x), lk)
    end
    out
end
```

> Do not index per-thread buffers with `threadid()`. Tasks can migrate
> between threads, so this pattern is not safe. Use chunking (alternative 1)
> or OhMyThreads' task-local storage.

### OhMyThreads.jl: high-level threading

OhMyThreads.jl provides threaded versions of the functional tools you already
know, with safe defaults.

```julia
using OhMyThreads

tmap(sqrt, 1:10)                         # threaded map
tmapreduce(x -> x^2, +, 1:1_000_000)     # threaded map-reduce
tforeach(1:4) do i
    # side effects per element
end
```

### Tasks with `Threads.@spawn`

`Threads.@spawn` creates a task that the scheduler can run on any thread, and
`fetch` waits for its result. This composes: tasks may spawn tasks.

```julia
function pfib(n)
    n < 25 && return fib(n)              # sequential cut-off
    t = Threads.@spawn pfib(n - 2)
    pfib(n - 1) + fetch(t)
end
fib(n) = n < 2 ? n : fib(n - 1) + fib(n - 2)
```

### Threads and BLAS

Linear algebra calls are already multi-threaded inside BLAS. When you thread
the outer loop yourself, set `BLAS.set_num_threads(1)` to avoid
oversubscription.

## 6.4 Asynchronous tasks for I/O

When the work is *waiting* (HTTP, databases, disk), tasks help even on one
core.

```julia
results = asyncmap(urls; ntasks = 8) do url
    HTTP.get(url).status
end

@sync for url in urls
    @async HTTP.get(url)
end
```

## 6.5 Multi-processing (distributed memory)

### Workers

```julia
using Distributed
addprocs(4)                # four local worker processes
nworkers(), workers()
```

Start with workers from the shell using `julia -p 4`, or on other machines:

```julia
addprocs([("user@node1", 8), ("user@node2", 8)])    # via SSH
```

On an HPC cluster, `SlurmClusterManager.jl` turns the nodes of a Slurm
allocation into workers.

### Code and data must exist on every worker

Each worker is a fresh Julia process. Use `@everywhere` to load packages and
define functions on all of them.

```julia
@everywhere using Statistics
@everywhere function simulate(n)
    x = randn(n)
    mean(x), std(x)
end
```

```mermaid
sequenceDiagram
    participant D as Driver (process 1)
    participant W2 as Worker 2
    participant W3 as Worker 3
    D->>W2: @everywhere: define simulate
    D->>W3: @everywhere: define simulate
    D->>W2: pmap item 1 (serialised)
    D->>W3: pmap item 2 (serialised)
    W2-->>D: result 1
    D->>W2: pmap item 3
    W3-->>D: result 2
    W2-->>D: result 3
```

### `pmap` and `@distributed`

| Tool | Scheduling | Best for |
|------|-----------|----------|
| `pmap(f, xs)` | Dynamic, one item at a time (or `batch_size`) | Few expensive items of varying cost |
| `@distributed (op) for ...` | Static, equal chunks | Many cheap iterations with a reduction |

```julia
results = pmap(simulate, fill(10^6, 16))

# Monte Carlo estimate of π with a (+) reduction
n = 10^8
hits = @distributed (+) for _ in 1:n
    Int(rand()^2 + rand()^2 <= 1)
end
4 * hits / n
```

The Monte Carlo estimator is $\hat{\pi} = 4 \cdot \frac{\text{hits}}{n}$ with
standard error $\sqrt{\pi(4 - \pi)/n}$.

### Remote calls and futures

`pmap` is built from lower-level primitives:

```julia
f = remotecall(sum, 2, 1:100)      # run on worker 2, returns a Future at once
fetch(f)                           # wait for the value
remotecall_fetch(myid, 3)          # 3
@spawnat :any myid()               # let Julia pick the worker
```

### The cost of moving data

Every argument is serialised and sent. Closures capture variables, so a large
array referenced in the function body travels with **every** task. Prefer to
create or load data on the worker, send small descriptions (file names,
parameters, index ranges), and return small results.

## 6.6 SharedArrays: shared memory between processes

A `SharedArray` is backed by memory that all processes **on the same machine**
map into their address space. Workers can write results without copying.

```julia
@everywhere using SharedArrays

S = SharedArray{Float64}(10_000)
@sync @distributed for i in eachindex(S)
    S[i] = sqrt(i)                 # every worker writes into the same memory
end
sum(S)
```

```mermaid
flowchart LR
    P1[Driver] --> SEG[(Shared memory segment)]
    P2[Worker 2] --> SEG
    P3[Worker 3] --> SEG
    P4[Worker 4] --> SEG
```

The same rule as with threads applies: workers must write to disjoint parts.
For truly distributed arrays over several machines see
`DistributedArrays.jl` and `Dagger.jl`.

## 6.7 Which tool when?

```mermaid
flowchart TD
    Q1{Is the task mostly waiting<br/>on network or disk?} -->|yes| ASYNC["@async / asyncmap"]
    Q1 -->|no| Q2{Does it fit on one machine?}
    Q2 -->|yes| Q3{Dense array maths<br/>on large arrays?}
    Q3 -->|yes| GPU[GPU or threaded BLAS]
    Q3 -->|no| THR["Threads: @threads, tmap"]
    Q2 -->|no| DIST[Distributed: pmap, cluster manager]
    THR -.->|need isolation, or<br/>non thread-safe libraries| DIST
```

| | Threads | Processes |
|---|---------|-----------|
| Start-up cost | None | Seconds per worker, packages load again |
| Data sharing | Free | Serialise and copy (or SharedArray) |
| Risk | Data races | Communication overhead |
| Scale | One machine | Many machines |
| Garbage collection | Shared, can become a bottleneck | Independent per process |

## 6.8 Measuring

```julia
using BenchmarkTools
v = rand(10^7)
t1 = @belapsed sum(sqrt, $v)
tn = @belapsed tmapreduce(sqrt, +, $v)
speedup    = t1 / tn
efficiency = speedup / nthreads()
```

Always check that the parallel result equals the sequential one, and measure
with realistic problem sizes: for small inputs the overhead dominates.

## Exercises

1. Estimate $\pi$ by Monte Carlo with (a) a sequential loop, (b) `@threads`
   with chunking, and (c) `@distributed`. Report speed-up and efficiency.
2. Run `racy_sum` ten times on `ones(10^6)` and record the results. Explain
   them, then fix the function in two different ways.
3. Parallelise a bootstrap: draw 2000 resamples of a vector and compute the
   mean of each one with `tmap`. Make the result reproducible by giving each
   task its own seeded random number generator.
4. Fill a `SharedArray` with the Mandelbrot escape times of a 2000 × 2000
   grid using `@distributed`, and draw it as a heat map (chapter 4).
5. Measure `pmap` on 20 000 cheap tasks with `batch_size = 1` and
   `batch_size = 50`. Explain the difference.
6. Fit Amdahl's law to your measurements from exercise 1 and estimate the
   parallel fraction $p$.

## Further reading

- [Multi-threading in the Julia manual](https://docs.julialang.org/en/v1/manual/multi-threading/)
- [Distributed computing in the Julia manual](https://docs.julialang.org/en/v1/manual/distributed-computing/)
- [OhMyThreads.jl](https://juliafolds2.github.io/OhMyThreads.jl/stable/)
- [Dagger.jl](https://juliaparallel.org/Dagger.jl/stable/)

Previous: [Querying databases](05-databases.md) · Next: [Statistics and machine learning](07-statistics-machine-learning.md)
