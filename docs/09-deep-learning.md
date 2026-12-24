---
title: "Deep learning and pretrained models"
description: "Neural networks with Flux.jl, automatic differentiation, training loops, and pretrained transformer models from the Hugging Face Hub with Transformers.jl."
weight: 9
---

# 9. Deep learning and pretrained models from Hugging Face

**Notebook:** `notebooks/09-deep-learning.ipynb`

**Goals.** You can define and train a neural network with Flux.jl, you
understand what the training loop does, and you can download pretrained
transformer models from the Hugging Face Hub and use them for embeddings,
classification and transfer learning.

## 9.1 The ecosystem

| Package | Role | Comparable to |
|---------|------|---------------|
| **Flux.jl** | Neural network layers, losses, training | PyTorch |
| **Zygote.jl** / **Enzyme.jl** | Automatic differentiation of plain Julia code | `autograd` |
| **Optimisers.jl** | Optimisation rules (Adam, SGD, ...) | `torch.optim` |
| **Lux.jl** | Alternative with explicit parameters | JAX / Flax |
| **CUDA.jl**, **Metal.jl**, **AMDGPU.jl** | GPU arrays | `torch.cuda`, MPS |
| **Transformers.jl** | Transformer layers and Hugging Face model loading | `transformers` |
| **HuggingFaceApi.jl** | Download any file from the Hub | `huggingface_hub` |
| **MLUtils.jl** | Data loaders, splitting, batching | `torch.utils.data` |

A Flux model is an ordinary Julia struct and its layers are ordinary
functions. There is no separate graph language: the automatic
differentiation works on Julia code itself.

```julia
using Flux, Statistics, Random, LinearAlgebra
```

## 9.2 From a neuron to a network

A dense layer computes an affine map followed by a non-linear activation
$\sigma$:

$$
h = \sigma(W x + b), \qquad W \in \mathbb{R}^{m \times n},\; b \in \mathbb{R}^{m}
$$

A multi-layer perceptron composes such layers:
$f(x) = W_3\, \sigma(W_2\, \sigma(W_1 x + b_1) + b_2) + b_3$.

```julia
layer = Dense(4 => 3, relu)        # 4 inputs, 3 outputs
layer.weight, layer.bias
layer(rand(Float32, 4))

model = Chain(
    Dense(2 => 16, relu),
    Dense(16 => 16, relu),
    Dense(16 => 3),                # raw scores (logits), no activation
)
```

```mermaid
flowchart LR
    X["Input x<br/>2 features"] --> D1["Dense 2 → 16<br/>relu"]
    D1 --> D2["Dense 16 → 16<br/>relu"]
    D2 --> D3["Dense 16 → 3<br/>logits"]
    D3 --> SM[softmax]
    SM --> P["Class probabilities"]
```

**Conventions.** Flux uses `Float32` and puts the **batch in the last
dimension**: a batch of 64 samples with 2 features is a `2 × 64` matrix; a
batch of images is `width × height × channels × batch`.

| Activation | Formula |
|------------|---------|
| `relu` | $\max(0, x)$ |
| `sigmoid` | $1 / (1 + e^{-x})$ |
| `tanh` | $(e^{x} - e^{-x}) / (e^{x} + e^{-x})$ |
| `gelu` | $x\,\Phi(x)$ |
| `softmax` | $e^{z_i} / \sum_j e^{z_j}$ |

## 9.3 Loss functions and gradients

For classification with $K$ classes the cross-entropy loss between the
one-hot label $y$ and the predicted probabilities $\hat{p} = \operatorname{softmax}(z)$ is

$$
\mathcal{L}(\theta) = -\frac{1}{N} \sum_{i=1}^{N} \sum_{k=1}^{K} y_{ik} \log \hat{p}_{ik}
$$

`Flux.logitcrossentropy` computes this directly from the logits, which is
numerically more stable than applying `softmax` first.

Training means following the negative gradient:

$$
\theta_{t+1} = \theta_t - \eta\, \nabla_\theta \mathcal{L}(\theta_t)
$$

Automatic differentiation computes $\nabla_\theta \mathcal{L}$ for any Julia
function:

```julia
f(x) = 3x^2 + 2x
Flux.gradient(f, 2.0)                       # (14.0,)

W = rand(Float32, 2, 3); x = rand(Float32, 3)
Flux.gradient(W -> sum(W * x), W)[1]        # gradient with respect to a matrix
```

## 9.4 The training loop

```mermaid
flowchart TD
    A[Take a mini-batch x, y] --> B["Forward pass: ŷ = model(x)"]
    B --> C["Loss: L(ŷ, y)"]
    C --> D[Backward pass: gradients by AD]
    D --> E[Optimiser updates the parameters]
    E --> F{More batches?}
    F -->|yes| A
    F -->|no| G[End of epoch: evaluate on validation data]
    G --> H{More epochs?}
    H -->|yes| A
    H -->|no| I[Save the model]
```

A complete example on a synthetic three-class spiral data set:

```julia
function spirals(n; classes = 3, noise = 0.2f0, rng = Random.default_rng())
    X = zeros(Float32, 2, n * classes); y = zeros(Int, n * classes)
    for c in 1:classes, i in 1:n
        r = Float32(i / n)
        t = Float32(4 * (c - 1) + 4r) + noise * randn(rng, Float32)
        X[:, (c - 1) * n + i] = [r * sin(t), r * cos(t)]
        y[(c - 1) * n + i] = c
    end
    X, y
end

X, y = spirals(200; rng = Xoshiro(1))
Y = Flux.onehotbatch(y, 1:3)                         # 3 × 600 one-hot matrix
loader = Flux.DataLoader((X, Y); batchsize = 64, shuffle = true)

model = Chain(Dense(2 => 32, relu), Dense(32 => 32, relu), Dense(32 => 3))
opt_state = Flux.setup(Adam(0.003), model)

for epoch in 1:300
    for (xb, yb) in loader
        loss, grads = Flux.withgradient(m -> Flux.logitcrossentropy(m(xb), yb), model)
        Flux.update!(opt_state, model, grads[1])
    end
end

accuracy(m, X, y) = mean(Flux.onecold(m(X), 1:3) .== y)
accuracy(model, X, y)
```

The three lines inside the inner loop are the whole of deep learning
training: compute the loss and its gradient, then update.

### Regularisation and good habits

- Choose the **learning rate** with care: with `Adam(0.01)` this example
  sometimes ends on a spike of the loss; `Adam(0.003)` converges smoothly.
- Hold out a **validation set** and stop when its loss stops improving
  (early stopping).
- Add `Dropout(0.2)` layers or weight decay (`OptimiserChain(WeightDecay(1f-4), Adam())`).
- Switch modes with `Flux.trainmode!(model)` and `Flux.testmode!(model)`
  when the model contains dropout or batch normalisation.
- Fix the random seed and record the hyper-parameters.

### Saving and loading

```julia
using Serialization
serialize("model_state.jls", Flux.state(model))      # weights only
Flux.loadmodel!(model, deserialize("model_state.jls"))
```

For long-term storage use JLD2.jl or BSON.jl instead of `Serialization`,
whose format may change between Julia versions.

### GPUs

```julia
using CUDA            # NVIDIA; use Metal for Apple silicon, AMDGPU for AMD
model = model |> gpu
xb    = xb |> gpu     # move every batch as well
```

The training loop itself does not change.

## 9.5 Other layer types

| Layer | Use |
|-------|-----|
| `Conv((3, 3), 3 => 16, relu)`, `MaxPool((2, 2))` | Images |
| `Embedding(vocab => dim)` | Tokens and categorical inputs |
| `LSTM(in => out)`, `GRU` | Sequences |
| `MultiHeadAttention(dim; nheads)` | Transformers |
| `BatchNorm`, `LayerNorm`, `Dropout` | Normalisation and regularisation |
| `SkipConnection(layer, +)` | Residual connections |

A small convolutional network for 28 × 28 grayscale images:

```julia
cnn = Chain(
    Conv((3, 3), 1 => 8, relu; pad = 1), MaxPool((2, 2)),
    Conv((3, 3), 8 => 16, relu; pad = 1), MaxPool((2, 2)),
    Flux.flatten,
    Dense(16 * 7 * 7 => 10),
)
cnn(rand(Float32, 28, 28, 1, 5)) |> size      # (10, 5)
```

## 9.6 Pretrained models from the Hugging Face Hub

Training a large model from scratch is rarely necessary. The
[Hugging Face Hub](https://huggingface.co/models) hosts hundreds of thousands
of pretrained models. **Transformers.jl** downloads the configuration, the
tokenizer and the weights and builds a native Flux model from them.

```mermaid
flowchart LR
    HUB[(Hugging Face Hub<br/>config.json<br/>tokenizer.json<br/>weights)] -->|"hgf&quot;model-name&quot;"| CACHE[Local cache]
    CACHE --> TK[Text encoder / tokenizer]
    CACHE --> MD[Flux model with pretrained weights]
    TXT[Text] --> TK
    TK --> IDS[Token ids + attention mask]
    IDS --> MD
    MD --> HS[Hidden states]
    HS --> HEAD{Head}
    HEAD --> EMB[Pooling: sentence embedding]
    HEAD --> CLS[Classifier: label scores]
    HEAD --> LM[Language-model head: next token]
```

```julia
using Transformers, Transformers.TextEncoders, Transformers.HuggingFace
```

The string macro `hgf"<repository>:<item>"` loads one item of a model
repository. Items are `tokenizer`, `config`, `model` (the bare transformer)
or a task head such as `ForSequenceClassification`.

### The self-attention mechanism in one formula

Each transformer layer lets every token look at every other token:

$$
\operatorname{Attention}(Q, K, V) = \operatorname{softmax}\!\left(\frac{Q K^\top}{\sqrt{d_k}}\right) V
$$

where the queries $Q$, keys $K$ and values $V$ are linear projections of the
token representations and $d_k$ is their dimension.

### Sentence embeddings

`sentence-transformers/all-MiniLM-L6-v2` is a small (about 90 MB) BERT-style
model that maps a sentence to a 384-dimensional vector.

```julia
encoder = hgf"sentence-transformers/all-MiniLM-L6-v2:tokenizer"
bert    = hgf"sentence-transformers/all-MiniLM-L6-v2:model"

sentences = ["Julia is fast.",
             "The Julia language has high performance.",
             "I like pizza."]

input  = encode(encoder, sentences)     # token one-hots, attention mask
output = bert(input)
size(output.hidden_state)               # (384, tokens, sentences)
```

The model returns one vector per **token**. A sentence embedding is the mean
over the real (non-padding) tokens of each sentence:

$$
e = \frac{\sum_{t=1}^{T} m_t\, h_t}{\sum_{t=1}^{T} m_t}, \qquad
m_t = \begin{cases} 1 & \text{token } t \text{ is real} \\ 0 & \text{padding} \end{cases}
$$

```julia
function sentence_embeddings(encoder, model, sentences)
    input = encode(encoder, sentences)
    h = model(input).hidden_state                       # d × T × B
    T = size(h, 2)
    lens = input.attention_mask.len                     # true length of each sentence
    mask = reshape(Float32.((1:T) .<= lens'), 1, T, :)  # 1 × T × B
    e = dropdims(sum(h .* mask; dims = 2) ./ sum(mask; dims = 2); dims = 2)
    e ./ norm.(eachcol(e))'                             # unit length columns
end

E = sentence_embeddings(encoder, bert, sentences)
E' * E          # cosine similarity matrix
```

The first two sentences come out far more similar to each other than to the
third. These embeddings can replace the embedding API of
[chapter 8](08-llm-inference.md), running entirely inside your Julia process.

### Text classification with a fine-tuned model

Loading a model with a task head gives you a ready-made classifier.

```julia
repo = "cardiffnlp/twitter-roberta-base-sentiment-latest"     # about 500 MB

tokenizer  = load_tokenizer("FacebookAI/roberta-base")
classifier = load_model(repo, :ForSequenceClassification)
labels     = load_config(repo).id2label                       # 0 => "negative", ...

texts  = ["I love this!", "This is terrible.", "The meeting is at noon."]
logits = classifier(encode(tokenizer, texts)).logit
probs  = softmax(logits; dims = 1)

[labels[i - 1] for i in Flux.onecold(probs)]
```

Two practical details hide in this example:

- `load_tokenizer`, `load_model` and `load_config` are the functions behind
  the `hgf"..."` macro.
- This repository ships only a Python tokenizer, which Transformers.jl cannot
  read. The model was fine-tuned from `roberta-base`, which uses the same
  vocabulary, so we take the tokenizer from there. The **model card** on the
  Hub tells you the base model.

### What Transformers.jl supports

Transformers.jl implements a selection of architectures natively, among them
BERT, RoBERTa, DistilBERT (base model), GPT-2, T5, BART, CLIP, Llama and Phi.
Inspect the available task heads with:

```julia
HuggingFace.get_model_type(:bert)
```

### Downloading other files

HuggingFaceApi.jl fetches any file from the Hub into a local cache: data
sets, configuration files, ONNX exports.

```julia
using HuggingFaceApi, JSON3
path = hf_hub_download("sentence-transformers/all-MiniLM-L6-v2", "config.json")
JSON3.read(read(path, String)).hidden_size
```

Gated or private repositories need an access token in the environment
variable `HUGGINGFACE_HUB_TOKEN`.

## 9.7 Transfer learning

The cheapest way to adapt a pretrained model to your own task is to keep it
**frozen**, use it as a feature extractor, and train a small head on top.

```mermaid
flowchart LR
    T[Your labelled texts] --> ENC["Pretrained encoder<br/>(frozen)"]
    ENC --> EMB[Embeddings 384-d]
    EMB --> HEAD["Small Flux head<br/>(trained)"]
    HEAD --> LAB[Your labels]
```

```julia
texts  = ["The striker scored twice.", "Simmer the sauce for ten minutes.", "..."]
labels = [1, 2, 1]                                   # 1 = sport, 2 = cooking

features = sentence_embeddings(encoder, bert, texts)        # 384 × N, computed once
targets  = Flux.onehotbatch(labels, 1:2)

head = Chain(Dense(384 => 32, relu), Dense(32 => 2))
opt_state = Flux.setup(Adam(0.001), head)

for epoch in 1:100
    loss, grads = Flux.withgradient(m -> Flux.logitcrossentropy(m(features), targets), head)
    Flux.update!(opt_state, head, grads[1])
end

predict_topic(text) = Flux.onecold(head(sentence_embeddings(encoder, bert, [text])))[1]
```

Because the encoder runs only once per text, this trains in seconds on a
laptop CPU, and a few dozen labelled examples are often enough.

**Full fine-tuning** updates the encoder weights as well. The code is the
same training loop with `Chain(bert, pooling, head)` as the model and a small
learning rate (about $10^{-5}$), but it needs a GPU to be practical.

## 9.8 Other routes to pretrained models

| Route | When to use |
|-------|-------------|
| **Transformers.jl** | The architecture is supported; you want a native Flux model you can differentiate and modify |
| **An inference server** ([chapter 8](08-llm-inference.md)) | Large generative models; Ollama and vLLM both pull weights from the Hub |
| **ONNXRunTime.jl** | The model has an ONNX export; fast inference only |
| **PythonCall.jl** + Python `transformers` | Everything else; full access to the Python ecosystem from Julia |
| **Metalhead.jl** | Pretrained vision models (ResNet, ViT, ...) |

```julia
# PythonCall route (needs: Pkg.add(["PythonCall", "CondaPkg"]); CondaPkg.add("transformers"))
using PythonCall
tf = pyimport("transformers")
pipe = tf.pipeline("sentiment-analysis")
pipe("Julia and Python work well together.")
```

## Exercises

1. Train the spiral classifier with 4, 16 and 64 hidden units. Plot the
   training loss per epoch and the decision regions (chapter 4).
2. Split the spiral data into training and validation sets and implement
   early stopping.
3. Fit a regression network to $y = \sin(3x) + \varepsilon$ with
   `Flux.mse` and compare it with a polynomial least-squares fit (chapter 2).
4. Embed twenty sentences of your choice with MiniLM, reduce them to two
   dimensions with PCA and plot them with their text as labels.
5. Use the sentiment classifier on a column of a DataFrame and compare its
   labels with those of the LLM-based classifier from chapter 8. Where do
   they disagree?
6. Extend the transfer-learning example to three topics and evaluate it with
   5-fold cross-validation.

## Further reading

- [Flux.jl documentation](https://fluxml.ai/Flux.jl/stable/)
- [Transformers.jl documentation](https://chengchingwen.github.io/Transformers.jl/stable/)
- [Hugging Face Hub documentation](https://huggingface.co/docs/hub/index)
- Goodfellow, Bengio, Courville, *Deep Learning* (free online)
- Vaswani et al., *Attention Is All You Need* (2017)

Previous: [LLM inference](08-llm-inference.md) · Back to the [overview](_index.md)
