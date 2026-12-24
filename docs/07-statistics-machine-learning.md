---
title: "Statistical analysis and machine learning"
description: "Descriptive statistics, distributions, hypothesis tests, regression with GLM.jl, and supervised and unsupervised learning with MLJ."
weight: 7
---

# 7. Statistical analysis and machine learning

**Notebook:** `notebooks/07-statistics-machine-learning.ipynb`

**Goals.** You can describe data, work with probability distributions, test
hypotheses, fit linear and generalised linear models, and build, evaluate and
tune machine-learning models with MLJ.

## 7.1 The ecosystem

| Task | Package | Comparable to |
|------|---------|---------------|
| Descriptive statistics | Statistics (stdlib), StatsBase.jl | `numpy`, base R |
| Probability distributions | Distributions.jl | `scipy.stats`, `d/p/q/r` functions in R |
| Hypothesis tests | HypothesisTests.jl | `scipy.stats`, `t.test` |
| Regression models | GLM.jl (+ MixedModels.jl) | `statsmodels`, `lm`, `glm`, `lme4` |
| Machine learning | MLJ.jl | `scikit-learn`, `caret`, `tidymodels` |
| Clustering, PCA | Clustering.jl, MultivariateStats.jl | `sklearn.cluster`, `prcomp` |
| Bayesian inference | Turing.jl | PyMC, Stan |

```julia
using Statistics, StatsBase, Distributions, HypothesisTests, GLM
using DataFrames, RDatasets, Random
using Clustering, MultivariateStats
```

## 7.2 Descriptive statistics

```julia
mtcars = dataset("datasets", "mtcars")
x = mtcars.MPG

mean(x), median(x), std(x), var(x)
quantile(x, [0.25, 0.5, 0.75])
summarystats(x)                    # StatsBase
skewness(x), kurtosis(x)
cor(mtcars.MPG, mtcars.WT)
cor(Matrix(mtcars[:, [:MPG, :WT, :HP]]))
countmap(mtcars.Cyl)               # frequency table
```

The sample variance uses the unbiased estimator

$$
s^2 = \frac{1}{n - 1} \sum_{i=1}^{n} (x_i - \bar{x})^2
$$

and Pearson's correlation is
$r_{xy} = \dfrac{\sum_i (x_i - \bar{x})(y_i - \bar{y})}{(n-1)\, s_x s_y}$.

## 7.3 Probability distributions

A distribution is an *object*. The same generic functions work on every
distribution, which replaces R's `dnorm` / `pnorm` / `qnorm` / `rnorm`
families.

```julia
d = Normal(100, 15)

mean(d), std(d)
pdf(d, 115)                  # density
cdf(d, 115)                  # P(X ≤ 115)
quantile(d, 0.975)           # inverse cdf
rand(d, 5)                   # random sample

Binomial(10, 0.3), Poisson(4.2), Exponential(2.0), Beta(2, 5), TDist(10)
truncated(Normal(0, 1); lower = 0)
MixtureModel([Normal(-2, 1), Normal(3, 0.5)], [0.3, 0.7])
```

Maximum-likelihood fitting:

```julia
Random.seed!(1)
sample = rand(Gamma(2.0, 3.0), 1000)
fit(Gamma, sample)           # estimates shape and scale
```

## 7.4 Hypothesis tests

```julia
auto   = mtcars.MPG[mtcars.AM .== 0]
manual = mtcars.MPG[mtcars.AM .== 1]

t = UnequalVarianceTTest(auto, manual)      # Welch's t-test
pvalue(t)
confint(t)                                  # CI for the difference in means
```

Welch's statistic is

$$
t = \frac{\bar{x}_1 - \bar{x}_2}{\sqrt{\dfrac{s_1^2}{n_1} + \dfrac{s_2^2}{n_2}}}
$$

| Question | Test |
|----------|------|
| Mean equals a value | `OneSampleTTest(x, μ0)` |
| Two means, equal / unequal variance | `EqualVarianceTTest`, `UnequalVarianceTTest` |
| Paired measurements | `OneSampleTTest(x, y)` |
| Two groups, no normality assumed | `MannWhitneyUTest(x, y)` |
| Several groups | `OneWayANOVATest(x, y, z)`, `KruskalWallisTest` |
| Independence in a contingency table | `ChisqTest(table)` |
| Normality | `ShapiroWilkTest(x)` |
| Correlation is zero | `CorrelationTest(x, y)` |

### The bootstrap

When no formula is available, resample. A bootstrap confidence interval for
the median takes a few lines:

```julia
function bootstrap(stat, x; B = 5000, rng = Random.default_rng())
    [stat(rand(rng, x, length(x))) for _ in 1:B]
end

boot = bootstrap(median, mtcars.MPG)
quantile(boot, [0.025, 0.975])
```

## 7.5 Regression with GLM.jl

Models are specified with R-style formulas.

```julia
ols = lm(@formula(MPG ~ WT + HP), mtcars)
```

The model is $y = X\beta + \varepsilon$ with
$\varepsilon \sim \mathcal{N}(0, \sigma^2 I)$ and the estimate
$\hat{\beta} = (X^\top X)^{-1} X^\top y$ from chapter 2.

```julia
coeftable(ols)
r2(ols), adjr2(ols)
confint(ols)
residuals(ols)
predict(ols, DataFrame(WT = [2.5, 3.0], HP = [100, 150]))

# interactions and categorical predictors
lm(@formula(MPG ~ WT * HP), mtcars)
mtcars.CylC = string.(mtcars.Cyl)
lm(@formula(MPG ~ WT + CylC), mtcars)       # dummy coding is automatic
```

**Logistic regression** models a binary outcome through the logit link:

$$
\log \frac{P(y = 1 \mid x)}{1 - P(y = 1 \mid x)} = \beta_0 + \beta_1 x_1 + \dots + \beta_p x_p
$$

```julia
logit = glm(@formula(AM ~ WT + HP), mtcars, Binomial(), LogitLink())
exp.(coef(logit))            # odds ratios
```

Other families: `Poisson()` for counts, `Gamma()` for positive skewed
responses.

## 7.6 Machine learning with MLJ

MLJ is a common interface to about 200 models from many packages, with
resampling, tuning and pipelines.

```mermaid
flowchart LR
    D[Data X, y] --> S[Split: train / test]
    S --> M[Model + hyper-parameters]
    M --> MA["machine(model, X, y)"]
    MA -->|fit!| F[Fitted machine]
    F -->|predict| P[Predictions]
    P --> E[Evaluate with measures]
    E -->|tune hyper-parameters| M
```

### Data and scientific types

MLJ distinguishes how data is *stored* (the machine type, for example
`Int64`) from how it should be *interpreted* (the scientific type, for
example `Count`, `Continuous` or `Multiclass`). Models declare which
scientific types they accept.

```julia
using MLJ

iris = dataset("datasets", "iris")
MLJ.schema(iris)

y, X = unpack(iris, ==(:Species); rng = 123)    # target, features, shuffled
train, test = partition(eachindex(y), 0.7; rng = 123)

# fix a wrongly interpreted column
# X = coerce(X, :some_int_column => Continuous)
```

### Model, machine, fit, predict

```julia
models(matching(X, y))                         # every model that fits this data

Tree = @load DecisionTreeClassifier pkg = DecisionTree verbosity = 0
tree = Tree(max_depth = 3)

mach = machine(tree, X, y)
fit!(mach; rows = train)

ŷ = MLJ.predict(mach; rows = test)             # probabilistic predictions
predict_mode(mach; rows = test)                # class labels

accuracy(mode.(ŷ), y[test])
log_loss(ŷ, y[test])
confusion_matrix(mode.(ŷ), y[test])
```

> **Name clashes.** GLM and MLJ both export functions named `predict` and
> `schema`. When two loaded packages export the same name, Julia asks you to
> say which one you mean: `MLJ.predict(mach)`, `GLM.predict(ols)`.

Most classifiers in MLJ are **probabilistic**: `predict` returns a
distribution over classes for each row. This makes proper scoring rules such
as the log loss
$-\frac{1}{n}\sum_i \log \hat{p}_i(y_i)$ available for every model.

### Cross-validation

```julia
evaluate(tree, X, y;
    resampling = CV(nfolds = 5, shuffle = true, rng = 1),
    measure = [accuracy, log_loss])
```

```mermaid
flowchart TD
    D[Full data] --> F1[Fold 1: test<br/>folds 2-5: train]
    D --> F2[Fold 2: test<br/>others: train]
    D --> F3[...]
    D --> F5[Fold 5: test<br/>others: train]
    F1 --> A[Average the measure<br/>over the folds]
    F2 --> A
    F3 --> A
    F5 --> A
```

### Pipelines

Pre-processing steps and the final model are composed with `|>`. The
pipeline is itself a model, so the pre-processing is fitted on the training
folds only and data leakage is avoided.

```julia
Logistic = @load LogisticClassifier pkg = MLJLinearModels verbosity = 0
pipe = Standardizer() |> Logistic()

evaluate(pipe, X, y; resampling = CV(nfolds = 5, shuffle = true, rng = 1), measure = accuracy)
```

### Hyper-parameter tuning

Wrapping a model in `TunedModel` gives a new model that tunes itself when it
is fitted.

```julia
r = range(tree, :max_depth; lower = 1, upper = 8)

tuned = TunedModel(model = tree, range = r, tuning = Grid(),
                   resampling = CV(nfolds = 5, shuffle = true, rng = 1),
                   measure = accuracy)

mach = machine(tuned, X, y)
fit!(mach; rows = train, verbosity = 0)
fitted_params(mach).best_model
report(mach).best_history_entry
```

Choose the measure with care. A single tree often predicts probabilities of
exactly 0 or 1, and the log loss punishes one confident mistake very hard, so
accuracy is the better tuning criterion here.

### The bias–variance trade-off

For squared error the expected prediction error of a model $\hat{f}$ at a
point $x$ decomposes as

$$
\mathbb{E}\big[(y - \hat{f}(x))^2\big] =
\underbrace{\big(\mathbb{E}[\hat{f}(x)] - f(x)\big)^2}_{\text{bias}^2} +
\underbrace{\mathbb{V}[\hat{f}(x)]}_{\text{variance}} +
\underbrace{\sigma^2}_{\text{noise}}
$$

A shallow tree has high bias, a deep tree has high variance. Cross-validation
estimates where the sum is smallest.

### A model zoo

| Model | Load with | Package |
|-------|-----------|---------|
| Decision tree, random forest | `@load RandomForestClassifier pkg = DecisionTree` | MLJDecisionTreeInterface |
| Linear, ridge, lasso, logistic | `@load LogisticClassifier pkg = MLJLinearModels` | MLJLinearModels |
| Gradient boosting | `@load XGBoostClassifier pkg = XGBoost`, `EvoTreeClassifier` | MLJXGBoostInterface, EvoTrees |
| k-nearest neighbours | `@load KNNClassifier pkg = NearestNeighborModels` | NearestNeighborModels |
| Support vector machines | `@load SVC pkg = LIBSVM` | MLJLIBSVMInterface |
| Neural networks | `@load NeuralNetworkClassifier pkg = MLJFlux` | MLJFlux |
| Anything in scikit-learn | `@load ... pkg = MLJScikitLearnInterface` | MLJScikitLearnInterface |

## 7.7 Unsupervised learning

### k-means

k-means minimises the within-cluster sum of squares

$$
\min_{C_1, \dots, C_k} \sum_{j=1}^{k} \sum_{x_i \in C_j} \lVert x_i - \mu_j \rVert^2
$$

```julia
features = Matrix(iris[:, 1:4])'       # Clustering.jl expects observations in COLUMNS
Random.seed!(1)
km = kmeans(features, 3)
km.assignments
km.centers
counts(km)

# compare clusters to the known species
countmap(collect(zip(iris.Species, km.assignments)))
```

### Principal component analysis

```julia
pca = fit(PCA, features; maxoutdim = 2)
scores = MultivariateStats.transform(pca, features)     # 2 × 150 matrix
principalvars(pca) ./ tvar(pca)                         # explained variance ratio
```

Compare with the SVD-based derivation in [chapter 2](02-linear-algebra.md).

## 7.8 Where to go from here

- **Bayesian modelling:** Turing.jl lets you write a generative model in
  plain Julia and sample from the posterior with NUTS.
- **Time series:** StateSpaceModels.jl, TSFrames.jl.
- **Mixed-effects models:** MixedModels.jl (by the author of `lme4`).
- **Survival analysis:** Survival.jl.
- **Deep learning:** [chapter 9](09-deep-learning.md).

## Exercises

1. Simulate the central limit theorem: draw 10 000 means of samples of size
   $n \in \{2, 10, 50\}$ from an `Exponential(1)` distribution and compare
   their histograms to the normal density with variance $1/n$.
2. Test whether 4- and 8-cylinder cars in `mtcars` differ in `MPG` with a
   t-test and a Mann–Whitney test. Report the confidence interval.
3. Fit `MPG ~ WT + HP + CylC` and interpret each coefficient. Does adding
   the interaction `WT & HP` improve the adjusted $R^2$?
4. Compare a decision tree, a random forest and a logistic regression on
   the `iris` data with 10-fold cross-validation. Which has the lowest log
   loss?
5. Tune `n_trees` and `max_depth` of a random forest with a grid search and
   plot the cross-validated loss as a heat map.
6. Run k-means for $k = 1, \dots, 8$ and plot the total cost (`km.totalcost`)
   against $k$ (the elbow plot).

## Further reading

- [Distributions.jl](https://juliastats.org/Distributions.jl/stable/), [HypothesisTests.jl](https://juliastats.org/HypothesisTests.jl/stable/), [GLM.jl](https://juliastats.org/GLM.jl/stable/)
- [MLJ documentation](https://juliaai.github.io/MLJ.jl/stable/) and [Data Science Tutorials](https://juliaai.github.io/DataScienceTutorials.jl/)
- James, Witten, Hastie, Tibshirani, *An Introduction to Statistical Learning*

Previous: [Parallel processing](06-parallel-processing.md) · Next: [LLM inference](08-llm-inference.md)
