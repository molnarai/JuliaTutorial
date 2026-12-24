---
title: "Linear algebra"
description: "Vectors, matrices, factorisations, least squares, eigen- and singular value decompositions, sparse matrices."
weight: 2
---

# 2. Linear algebra

**Notebook:** `notebooks/02-linear-algebra.ipynb`

**Goals.** You can create and manipulate arrays, solve linear systems the
right way, choose a matrix factorisation, compute eigen- and singular value
decompositions, and work with structured and sparse matrices.

Arrays are part of the language, and the standard library `LinearAlgebra`
wraps BLAS and LAPACK, the same libraries that NumPy, R and MATLAB call.

```julia
using LinearAlgebra, SparseArrays, Statistics, Random
```

## 2.1 Creating vectors and matrices

```julia
v = [1.0, 2.0, 3.0]          # Vector{Float64}, a column vector
A = [1.0 2.0; 3.0 4.0]       # spaces separate columns, ; separates rows
B = [1 2
     3 4]                    # line breaks work too

zeros(2, 3)
ones(3)
rand(2, 2)                   # uniform on [0, 1)
randn(2, 2)                  # standard normal
Matrix{Float64}(I, 3, 3)     # identity as a dense matrix
range(0, 1; length = 5)      # lazy linspace
reshape(1:6, 2, 3)
```

Julia stores matrices **column by column** (like R, Fortran and MATLAB; unlike
NumPy's default). Loop over the first index in the innermost loop.

```julia
M = reshape(1:6, 2, 3)
M[2, 3]        # row 2, column 3
M[:, 1]        # first column (a copy)
@view M[:, 1]  # first column (no copy)
M[end, :]      # last row
size(M), length(M), ndims(M)
```

## 2.2 Arithmetic: matrix versus element-wise

| Operation | Meaning | Mathematics |
|-----------|---------|-------------|
| `A * B` | Matrix product | $AB$ |
| `A .* B` | Element-wise product | $A \circ B$ |
| `A'` | Conjugate transpose (adjoint) | $A^{*}$ |
| `transpose(A)` | Transpose | $A^\top$ |
| `A \ b` | Solve $Ax = b$ | $A^{-1}b$ |
| `A / B` | Solve $xB = A$ | $AB^{-1}$ |
| `dot(u, v)` or `u ⋅ v` | Inner product | $u^\top v$ |
| `cross(u, v)` or `u × v` | Cross product | $u \times v$ |
| `kron(A, B)` | Kronecker product | $A \otimes B$ |
| `norm(v)`, `norm(v, 1)` | Vector norms | $\lVert v \rVert_2$, $\lVert v \rVert_1$ |
| `opnorm(A)` | Operator norm | $\lVert A \rVert_2$ |
| `det(A)`, `tr(A)`, `rank(A)` | Determinant, trace, rank | |
| `inv(A)` | Inverse (rarely needed) | $A^{-1}$ |

```julia
u = [1.0, 2.0, 3.0]
w = [4.0, 5.0, 6.0]
u ⋅ w              # 32.0
u * w'             # 3×3 outer product
norm(u)
```

## 2.3 Solving linear systems

To solve $Ax = b$, write `A \ b`. Do **not** compute `inv(A) * b`: it is slower
and less accurate.

```julia
A = [4.0 -2.0 1.0; -2.0 4.0 -2.0; 1.0 -2.0 4.0]
b = [11.0, -16.0, 17.0]
x = A \ b
A * x ≈ b          # true; ≈ is isapprox
```

The backslash operator inspects the matrix and chooses an algorithm:

```mermaid
flowchart TD
    S["A \ b"] --> Q{Is A square?}
    Q -->|no| QR[QR factorisation: least squares]
    Q -->|yes| T{Triangular or diagonal?}
    T -->|yes| SUB[Direct substitution]
    T -->|no| H{Symmetric / Hermitian?}
    H -->|yes, positive definite| CH[Cholesky]
    H -->|yes, indefinite| BK[Bunch-Kaufman]
    H -->|no| LU[LU with partial pivoting]
```

How trustworthy is the solution? The *condition number*
$\kappa(A) = \lVert A \rVert \, \lVert A^{-1} \rVert$ bounds how much relative
errors in $b$ are amplified:

$$
\frac{\lVert \delta x \rVert}{\lVert x \rVert} \le \kappa(A)\, \frac{\lVert \delta b \rVert}{\lVert b \rVert}
$$

```julia
cond(A)
```

## 2.4 Factorisations

If you solve with the same matrix several times, factorise once and reuse the
factorisation object.

| Factorisation | Function | Form | Use for |
|---------------|----------|------|---------|
| LU | `lu(A)` | $PA = LU$ | General square systems |
| Cholesky | `cholesky(A)` | $A = LL^\top$ | Symmetric positive definite (covariance matrices) |
| QR | `qr(A)` | $A = QR$ | Least squares, orthogonalisation |
| Eigen | `eigen(A)` | $A = V \Lambda V^{-1}$ | Spectral analysis, PCA |
| SVD | `svd(A)` | $A = U \Sigma V^\top$ | Low-rank approximation, pseudo-inverse |

```julia
F = lu(A)
F.L, F.U, F.p
x1 = F \ b                 # reuses the factorisation
x2 = F \ [1.0, 0.0, 0.0]

C = cholesky(Symmetric(A))
C.L * C.L' ≈ A
```

## 2.5 Least squares

Given a tall matrix $X \in \mathbb{R}^{n \times p}$ and observations $y$, the
least-squares problem is

$$
\hat{\beta} = \arg\min_{\beta} \lVert X\beta - y \rVert_2^2
$$

The solution satisfies the normal equations $X^\top X \hat{\beta} = X^\top y$,
but forming $X^\top X$ squares the condition number. `X \ y` uses QR instead.

```julia
Random.seed!(1)
n = 200
x = range(0, 10; length = n)
y = 2.0 .+ 0.5 .* x .+ 0.3 .* randn(n)

X = [ones(n) x]            # design matrix with intercept column
β = X \ y                  # ≈ [2.0, 0.5]

residuals = y - X * β
σ² = sum(abs2, residuals) / (n - 2)
```

Ridge regression adds a penalty, $\hat{\beta}_\lambda = (X^\top X + \lambda I)^{-1} X^\top y$:

```julia
λ = 0.1
β_ridge = (X'X + λ * I) \ (X'y)
```

`I` is the *uniform scaling* object: an identity matrix of whatever size is
needed, without storing anything.

## 2.6 Eigenvalues and eigenvectors

For a square matrix, $A v = \lambda v$.

```julia
S = Symmetric([2.0 1.0; 1.0 3.0])
E = eigen(S)
E.values
E.vectors
S * E.vectors ≈ E.vectors * Diagonal(E.values)
```

Wrapping a matrix in `Symmetric` or `Hermitian` tells Julia to use the faster
symmetric solver and guarantees real eigenvalues.

**Power iteration** finds the dominant eigenvector, the idea behind PageRank:

$$
v_{k+1} = \frac{A v_k}{\lVert A v_k \rVert}
$$

```julia
function power_iteration(A; iters = 100)
    v = normalize(rand(size(A, 1)))
    for _ in 1:iters
        v = normalize(A * v)
    end
    λ = v' * A * v          # Rayleigh quotient
    λ, v
end
```

## 2.7 Singular value decomposition and PCA

Every matrix has an SVD $A = U \Sigma V^\top$ with singular values
$\sigma_1 \ge \sigma_2 \ge \dots \ge 0$. Keeping the $k$ largest gives the best
rank-$k$ approximation (Eckart–Young):

$$
A_k = \sum_{i=1}^{k} \sigma_i u_i v_i^\top, \qquad
\lVert A - A_k \rVert_F^2 = \sum_{i > k} \sigma_i^2
$$

```julia
A = randn(100, 20) * randn(20, 50)     # a rank-20 matrix
F = svd(A)
k = 5
A5 = F.U[:, 1:k] * Diagonal(F.S[1:k]) * F.Vt[1:k, :]
norm(A - A5) / norm(A)
```

**PCA** is the SVD of the centred data matrix. With observations in rows:

```julia
X  = randn(500, 3) * [3.0 0 0; 1.0 1.0 0; 0 0 0.1]
Xc = X .- mean(X; dims = 1)
F  = svd(Xc)
explained = F.S .^ 2 ./ sum(F.S .^ 2)   # variance ratio per component
scores    = Xc * F.V[:, 1:2]            # project on the first two components
```

```mermaid
flowchart LR
    X[Data matrix X] --> C[Centre columns]
    C --> SVD[SVD: U Σ Vᵀ]
    SVD --> V[Columns of V: principal directions]
    SVD --> S[σ² / n-1: explained variance]
    V --> P[Scores = Xc V]
```

## 2.8 Structured and sparse matrices

Special matrix types store only what is needed and select fast algorithms by
dispatch.

```julia
D = Diagonal([1.0, 2.0, 3.0])
T = Tridiagonal(ones(4), fill(-2.0, 5), ones(4))
U = UpperTriangular(rand(3, 3))
D \ [1.0, 1.0, 1.0]        # O(n) instead of O(n³)
```

Sparse matrices live in `SparseArrays` and use compressed sparse column (CSC)
storage.

```julia
n = 100_000
L = spdiagm(-1 => ones(n - 1), 0 => fill(-2.0, n), 1 => ones(n - 1))
nnz(L) / length(L)         # fill ratio
rhs = ones(n)
u = L \ rhs                # sparse direct solver

G = sprand(1000, 1000, 0.01)     # random sparse matrix, 1 % non-zeros
rows, cols, vals = findnz(G)
```

## 2.9 Performance notes

```julia
using BenchmarkTools
A = rand(500, 500); B = rand(500, 500); C = similar(A)

@btime $A * $B;            # allocates the result
@btime mul!($C, $A, $B);   # in place, no allocation

BLAS.get_num_threads()     # BLAS has its own thread pool
BLAS.set_num_threads(4)
```

## Exercises

1. Build the $n \times n$ Hilbert matrix $H_{ij} = 1/(i + j - 1)$ with a
   comprehension. Plot or tabulate `cond(H)` for $n = 2, \dots, 12$. Solve
   $Hx = b$ with a known $x$ and observe the error.
2. Implement Gram–Schmidt orthogonalisation and compare the result with
   `qr(A).Q`.
3. Fit a cubic polynomial to noisy data using a Vandermonde design matrix and
   `\`.
4. Implement PageRank with power iteration for a small directed graph given as
   an adjacency matrix.
5. Load any grayscale image as a matrix (or generate a smooth test matrix) and
   compute the relative error of its rank-$k$ approximation for
   $k = 1, 5, 20, 50$.

## Further reading

- [LinearAlgebra standard library](https://docs.julialang.org/en/v1/stdlib/LinearAlgebra/)
- [SparseArrays](https://docs.julialang.org/en/v1/stdlib/SparseArrays/)
- Trefethen and Bau, *Numerical Linear Algebra*

Previous: [Introduction to Julia](01-intro-julia.md) · Next: [Data structures and DataFrames](03-data-structures-dataframes.md)
