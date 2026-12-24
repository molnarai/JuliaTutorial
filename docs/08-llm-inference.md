---
title: "Large language model inference"
description: "Call local and hosted LLMs from Julia through the OpenAI-compatible API: Ollama, vLLM, OpenAI, OpenRouter. Chat, streaming, structured output, embeddings, tools and retrieval."
weight: 8
---

# 8. Large language model inference

**Notebook:** `notebooks/08-llm-inference.ipynb`

**Goals.** You can call a large language model (LLM) from Julia, whether it
runs on your laptop or in the cloud; you can control sampling, stream tokens,
request structured JSON, compute embeddings, let the model call your Julia
functions, and build a small retrieval-augmented pipeline.

## 8.1 One protocol, many providers

Almost every inference server speaks the **OpenAI-compatible HTTP API**. If
you can call one, you can call all of them by changing the base URL, the API
key and the model name.

| Provider | Runs | Base URL | API key | Example model name |
|----------|------|----------|---------|--------------------|
| **Ollama** | Locally, easy model management | `http://localhost:11434/v1` | none | `gemma3:4b` |
| **vLLM** | Your GPU server, high throughput | `http://localhost:8000/v1` | optional (`--api-key`) | the Hugging Face id it was started with |
| **OpenAI** | Hosted | `https://api.openai.com/v1` | `OPENAI_API_KEY` | see the provider's model list |
| **OpenRouter** | Hosted gateway to many vendors | `https://openrouter.ai/api/v1` | `OPENROUTER_API_KEY` | `vendor/model` |
| llama.cpp server, LM Studio, TGI, ... | Locally | varies | none | varies |

Model names change quickly. Ask the server what it offers with
`GET {base_url}/models` instead of copying names from a tutorial.

```mermaid
flowchart LR
    J[Julia client<br/>HTTP.jl + JSON3.jl] -->|POST /v1/chat/completions| R{base_url}
    R --> O[Ollama<br/>localhost:11434]
    R --> V[vLLM<br/>GPU server:8000]
    R --> A[OpenAI<br/>api.openai.com]
    R --> OR[OpenRouter<br/>openrouter.ai]
    OR --> M1[many model vendors]
```

### Starting a local server

```bash
# Ollama: install from https://ollama.com, then
ollama pull gemma3:4b             # chat
ollama pull llama3.2:3b           # small model trained for tool calling
ollama pull nomic-embed-text      # embeddings
ollama serve                      # usually already running as a service

# vLLM on a GPU machine
pip install vllm
vllm serve Qwen/Qwen2.5-1.5B-Instruct --port 8000
```

### Local or hosted?

| | Local (Ollama, vLLM) | Hosted (OpenAI, OpenRouter) |
|---|----------------------|-----------------------------|
| Data leaves your machine | No | Yes |
| Cost | Hardware and electricity | Per token |
| Model quality | Limited by your memory | Largest models available |
| Reproducibility | You pin the weights | Models are retired over time |
| Throughput | vLLM batches requests on a GPU | Rate limits apply |

## 8.2 What happens during inference

An LLM predicts the next *token* given all previous tokens, then repeats.

```mermaid
flowchart LR
    T[Text prompt] --> TK[Tokenizer]
    TK --> ID[Token ids]
    ID --> TR[Transformer]
    TR --> LG[Logits for the next token]
    LG --> SM[Softmax with temperature]
    SM --> SA[Sample one token]
    SA -->|append and repeat| ID
    SA --> DT[Detokenize] --> OUT[Generated text]
```

The logits $z$ are turned into probabilities with a **temperature** $T$:

$$
P(\text{token}_i) = \frac{\exp(z_i / T)}{\sum_j \exp(z_j / T)}
$$

- $T \to 0$: always the most likely token (deterministic, good for
  extraction and classification).
- $T = 1$: the model's own distribution.
- $T > 1$: flatter, more surprising.

`top_p` (nucleus sampling) keeps only the smallest set of tokens whose
probabilities sum to $p$.

## 8.3 A minimal client

The request is JSON, the response is JSON. A complete client fits on one
screen.

```julia
using HTTP, JSON3

struct LLMProvider
    base_url::String
    api_key::String
    model::String
end

ollama(model = "gemma3:4b")  = LLMProvider("http://localhost:11434/v1", "ollama", model)
vllm(model; host = "http://localhost:8000") = LLMProvider(host * "/v1", get(ENV, "VLLM_API_KEY", "EMPTY"), model)
openai(model)                = LLMProvider("https://api.openai.com/v1", ENV["OPENAI_API_KEY"], model)
openrouter(model)            = LLMProvider("https://openrouter.ai/api/v1", ENV["OPENROUTER_API_KEY"], model)

headers(p::LLMProvider) = ["Content-Type" => "application/json",
                           "Authorization" => "Bearer " * p.api_key]

function chat(p::LLMProvider, messages; kwargs...)
    body = Dict{Symbol,Any}(:model => p.model, :messages => messages, kwargs...)
    resp = HTTP.post(p.base_url * "/chat/completions", headers(p), JSON3.write(body);
                     readtimeout = 300)
    JSON3.read(resp.body)
end

# convenience: one question, one answer
function ask(p::LLMProvider, prompt; system = nothing, kwargs...)
    messages = Any[]
    system === nothing || push!(messages, Dict("role" => "system", "content" => system))
    push!(messages, Dict("role" => "user", "content" => prompt))
    chat(p, messages; kwargs...).choices[1].message.content
end
```

```julia
llm = ollama("gemma3:4b")
ask(llm, "Explain multiple dispatch in one sentence."; temperature = 0.2, max_tokens = 100)
```

Switching the provider changes one line and nothing else:

```julia
llm = openrouter("meta-llama/llama-3.3-70b-instruct")
llm = vllm("Qwen/Qwen2.5-1.5B-Instruct"; host = "http://gpu-server:8000")
```

> **Keys are secrets.** Read them from `ENV`, never write them into a
> notebook, and do not commit them to Git.

### Messages and roles

A conversation is a list of messages. The server is stateless: you send the
whole history every time.

| Role | Purpose |
|------|---------|
| `system` | Instructions that set behaviour, persona and output format |
| `user` | What the human (or your program) asks |
| `assistant` | Previous model answers (and tool calls) |
| `tool` | The result of a tool call |

```julia
history = Any[
    Dict("role" => "system", "content" => "You are a terse statistics tutor."),
    Dict("role" => "user", "content" => "What is a p-value?"),
]
reply = chat(llm, history).choices[1].message
push!(history, Dict("role" => "assistant", "content" => reply.content))
push!(history, Dict("role" => "user", "content" => "Give a one-line example."))
chat(llm, history).choices[1].message.content
```

### The response and token usage

```julia
r = chat(llm, [Dict("role" => "user", "content" => "Hi")])
r.choices[1].message.content
r.choices[1].finish_reason        # "stop", "length" or "tool_calls"
r.usage.prompt_tokens, r.usage.completion_tokens
```

Hosted providers bill per token. For a price of $c_\text{in}$ and
$c_\text{out}$ per million tokens the cost of a call is

$$
\text{cost} = \frac{n_\text{in}\, c_\text{in} + n_\text{out}\, c_\text{out}}{10^6}
$$

## 8.4 Streaming

With `stream = true` the server sends *server-sent events*: lines that start
with `data: ` and carry a small JSON chunk, ending with `data: [DONE]`.

```julia
function chat_stream(f, p::LLMProvider, messages; kwargs...)
    body = Dict{Symbol,Any}(:model => p.model, :messages => messages, :stream => true, kwargs...)
    HTTP.open("POST", p.base_url * "/chat/completions", headers(p)) do io
        write(io, JSON3.write(body))
        HTTP.closewrite(io)
        HTTP.startread(io)
        buffer = UInt8[]
        while !eof(io)
            append!(buffer, readavailable(io))            # whatever has arrived so far
            while (nl = findfirst(==(UInt8('\n')), buffer)) !== nothing
                line = String(splice!(buffer, 1:nl))      # cut one complete line off the buffer
                startswith(line, "data: ") || continue
                payload = strip(line[7:end])
                payload == "[DONE]" && return
                chunk = JSON3.read(payload)
                isempty(chunk.choices) && continue
                delta = get(chunk.choices[1].delta, :content, nothing)
                delta === nothing || f(delta)
            end
        end
    end
    nothing
end

chat_stream(print, llm, [Dict("role" => "user", "content" => "Write a haiku about matrices.")])
```

## 8.5 Structured output

For data science you usually want data, not prose. Pass a JSON schema in
`response_format` and the server constrains the model to produce matching
JSON.

```julia
schema = Dict(
    "type" => "object",
    "properties" => Dict(
        "sentiment"  => Dict("type" => "string", "enum" => ["positive", "neutral", "negative"]),
        "confidence" => Dict("type" => "number"),
        "topics"     => Dict("type" => "array", "items" => Dict("type" => "string")),
    ),
    "required" => ["sentiment", "confidence", "topics"],
    "additionalProperties" => false,
)

function extract(p, text; schema, instruction)
    fmt = Dict("type" => "json_schema",
               "json_schema" => Dict("name" => "result", "strict" => true, "schema" => schema))
    raw = ask(p, text; system = instruction, temperature = 0, response_format = fmt)
    JSON3.read(raw)
end

extract(llm, "The new release is fast, but the documentation is thin.";
        schema, instruction = "Classify the review.")
```

Apply it to a whole column and you have an LLM-powered feature extractor:

```julia
using DataFrames
reviews = DataFrame(text = ["Love it!", "Broke after a week.", "It is a toaster."])
out = asyncmap(t -> extract(llm, t; schema, instruction = "Classify the review."),
               reviews.text; ntasks = 4)
reviews.sentiment = [o.sentiment for o in out]
```

`asyncmap` sends several requests concurrently (chapter 6): the work is
waiting on the network, so tasks are the right tool.

Support for JSON schemas differs between servers and models. Always validate
the reply and be ready to retry.

## 8.6 Embeddings and semantic search

An embedding model maps a text to a vector $e \in \mathbb{R}^d$ such that
texts with similar meaning are close together. Similarity is measured by the
cosine of the angle between the vectors:

$$
\operatorname{sim}(a, b) = \frac{a \cdot b}{\lVert a \rVert\, \lVert b \rVert}
$$

```julia
using LinearAlgebra

function embed(p::LLMProvider, texts::Vector{String})
    body = Dict("model" => p.model, "input" => texts)
    resp = HTTP.post(p.base_url * "/embeddings", headers(p), JSON3.write(body))
    data = JSON3.read(resp.body).data
    reduce(hcat, [Float32.(d.embedding) for d in data])    # d × n matrix
end

emb = ollama("nomic-embed-text")
docs = ["Julia uses multiple dispatch.",
        "PostgreSQL is a relational database.",
        "Neo4j stores nodes and relationships.",
        "Flux is a deep learning library."]

E = embed(emb, docs)
E ./= norm.(eachcol(E))'                      # normalise columns to unit length

q = embed(emb, ["Which tool do I use for neural networks?"])
q ./= norm(q)
scores = vec(E' * q)                          # cosine similarities
docs[argmax(scores)]
```

## 8.7 Retrieval-augmented generation (RAG)

An LLM only knows its training data. RAG looks up relevant passages first and
puts them into the prompt.

```mermaid
flowchart TD
    subgraph Indexing["Indexing (once)"]
        D[Documents] --> CH[Split into chunks]
        CH --> EM1[Embedding model]
        EM1 --> VS[(Vector index)]
    end
    subgraph Query["Query (every question)"]
        Q[Question] --> EM2[Embedding model]
        EM2 --> SR[Similarity search]
        VS --> SR
        SR --> CTX[Top-k chunks]
        CTX --> PR[Prompt = instructions + chunks + question]
        Q --> PR
        PR --> LLM[LLM]
        LLM --> ANS[Grounded answer]
    end
```

```julia
function rag_answer(question; k = 2)
    q = embed(emb, [question]); q ./= norm(q)
    top = partialsortperm(vec(E' * q), 1:k; rev = true)
    context = join(("- " * docs[i] for i in top), "\n")
    ask(llm, "Context:\n$context\n\nQuestion: $question";
        system = "Answer using only the context. Say 'I don't know' if it is not there.",
        temperature = 0)
end
```

For thousands of chunks the brute-force matrix product is still fast. Beyond
that, use a vector index (for example the `pgvector` extension of PostgreSQL
from chapter 5).

## 8.8 Tool calling

A model cannot compute or look things up reliably, but it can ask *you* to do
it. You describe your functions with a JSON schema; the model replies with
the name and arguments of the function it wants; your code runs it and sends
the result back.

```mermaid
sequenceDiagram
    participant U as Julia program
    participant M as LLM
    U->>M: messages + tool descriptions
    M-->>U: tool_calls: mean_of(column = "MPG")
    U->>U: run the Julia function
    U->>M: role = tool, content = "20.09"
    M-->>U: "The average fuel economy is 20.1 mpg."
```

```julia
tools = [Dict("type" => "function", "function" => Dict(
    "name" => "mean_of",
    "description" => "Mean of a numeric column of the mtcars data set",
    "parameters" => Dict("type" => "object",
        "properties" => Dict("column" => Dict("type" => "string")),
        "required" => ["column"])))]

registry = Dict{String,Function}(
    "mean_of" => args -> string(mean(mtcars[!, String(args.column)])))

function run_with_tools(p, prompt; tools, registry, max_rounds = 5)
    messages = Any[Dict("role" => "user", "content" => prompt)]
    for _ in 1:max_rounds
        msg = chat(p, messages; tools, temperature = 0).choices[1].message
        calls = get(msg, :tool_calls, nothing)
        (calls === nothing || isempty(calls)) && return msg.content
        push!(messages, msg)                  # the assistant turn that contains the calls
        for c in calls
            result = registry[c.function.name](JSON3.read(c.function.arguments))
            push!(messages, Dict("role" => "tool", "tool_call_id" => c.id, "content" => result))
        end
    end
    error("too many tool rounds")
end

run_with_tools(ollama("llama3.2:3b"), "What is the average horsepower (HP) in mtcars?"; tools, registry)
```

Tool calling needs a model that was trained for it; check the model card. A
model without that training replies with text that merely looks like a call,
and `tool_calls` stays empty.
Treat tool arguments as untrusted input: validate them before use.

## 8.9 The native Ollama API

Besides the OpenAI-compatible routes, Ollama has its own API with model
management.

| Route | Purpose |
|-------|---------|
| `GET /api/tags` | List installed models |
| `POST /api/pull` | Download a model |
| `POST /api/chat` | Chat (`options` holds `temperature`, `num_ctx`, ...) |
| `POST /api/embed` | Embeddings |
| `GET /api/ps` | Models currently loaded in memory |

```julia
tags = JSON3.read(HTTP.get("http://localhost:11434/api/tags").body)
[m.name for m in tags.models]
```

## 8.10 PromptingTools.jl

When you want more than a thin client, **PromptingTools.jl** wraps the same
providers with templates, typed extraction (`aiextract`), retries and a RAG
toolkit.

```julia
using PromptingTools
const PT = PromptingTools

# tell PromptingTools that this model name is served by Ollama
PT.register_model!(; name = "gemma3:4b", schema = PT.OllamaSchema())

msg = aigenerate("What is the capital of France?"; model = "gemma3:4b")
msg.content, msg.tokens, msg.elapsed

# templates: {{placeholders}} are filled from keyword arguments
aigenerate("Translate to {{language}}: {{text}}"; language = "German", text = "Good morning",
           model = "gemma3:4b")

# hosted providers: set the key in ENV and use a registered model or schema
# aigenerate("Hello"; model = "gpt4om")                      # OpenAI alias
# aigenerate(PT.OpenRouterOpenAISchema(), "Hello"; model = "vendor/model")
```

## 8.11 Good practice

- **Evaluate.** Build a small labelled test set and measure accuracy, just as
  for any other model (chapter 7).
- **Pin** the model name and version, the temperature and the prompt; log
  them with every result.
- **Cache** responses on disk during development to save time and money.
- **Set timeouts and retry** with exponential back-off; hosted APIs return
  HTTP 429 when you exceed the rate limit.
- **Do not send confidential data** to a hosted provider without permission.
  Use a local model instead.
- **Never execute** model output (code, SQL, shell commands) without review
  or a sandbox.

## Exercises

1. List the models of your Ollama server and time the same prompt on two of
   them. Compute tokens per second from `usage` and the elapsed time.
2. Ask the same question at temperatures 0, 0.7 and 1.5, five times each.
   How many distinct answers do you get?
3. Use structured output to extract `name`, `year` and `field` from ten
   one-sentence biographies into a DataFrame.
4. Embed the section headings of this tutorial and write
   `search(query; k = 3)`. Visualise the embeddings in two dimensions with
   PCA (chapters 2 and 4).
5. Add a second tool `correlation(a, b)` to the tool-calling example and ask
   a question that needs both tools.
6. Extend `rag_answer` so that it returns the sources it used, and test it
   with a question whose answer is *not* in the documents.

## Further reading

- [OpenAI API reference](https://platform.openai.com/docs/api-reference/chat)
- [Ollama API](https://github.com/ollama/ollama/blob/main/docs/api.md)
- [vLLM OpenAI-compatible server](https://docs.vllm.ai/en/latest/serving/openai_compatible_server.html)
- [OpenRouter documentation](https://openrouter.ai/docs)
- [PromptingTools.jl](https://svilupp.github.io/PromptingTools.jl/stable/)

Previous: [Statistics and machine learning](07-statistics-machine-learning.md) · Next: [Deep learning](09-deep-learning.md)
