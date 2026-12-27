# Julia for Data Scientists

A hands-on tutorial in nine chapters. Each chapter is a Markdown document in
`docs/` with a matching Jupyter notebook in `notebooks/`.

| # | Topic | Document | Notebook |
|---|-------|----------|----------|
| 1 | Introduction to Julia | [docs/01-intro-julia.md](docs/01-intro-julia.md) | [01](notebooks/01-intro-julia.ipynb) |
| 2 | Linear algebra | [docs/02-linear-algebra.md](docs/02-linear-algebra.md) | [02](notebooks/02-linear-algebra.ipynb) |
| 3 | Data structures, DataFrames, tables | [docs/03-data-structures-dataframes.md](docs/03-data-structures-dataframes.md) | [03](notebooks/03-data-structures-dataframes.ipynb) |
| 4 | Data visualization | [docs/04-data-visualization.md](docs/04-data-visualization.md) | [04](notebooks/04-data-visualization.ipynb) |
| 5 | Databases: SQL (PostgreSQL), SPARQL (Fuseki), Cypher (Neo4j) | [docs/05-databases.md](docs/05-databases.md) | [05](notebooks/05-databases.ipynb) |
| 6 | Parallel processing: shared and distributed memory | [docs/06-parallel-processing.md](docs/06-parallel-processing.md) | [06](notebooks/06-parallel-processing.ipynb) |
| 7 | Statistics and machine learning | [docs/07-statistics-machine-learning.md](docs/07-statistics-machine-learning.md) | [07](notebooks/07-statistics-machine-learning.ipynb) |
| 8 | LLM inference: Ollama, vLLM, OpenAI, OpenRouter | [docs/08-llm-inference.md](docs/08-llm-inference.md) | [08](notebooks/08-llm-inference.ipynb) |
| 9 | Deep learning, pretrained Hugging Face models | [docs/09-deep-learning.md](docs/09-deep-learning.md) | [09](notebooks/09-deep-learning.ipynb) |

## Layout

```
docs/                 Markdown chapters (LaTeX formulas, Mermaid diagrams)
notebooks/            JupyterLab notebooks for the Julia kernel: demos, exercises, solutions
Project.toml          Julia packages used by all notebooks
Manifest.toml         exact package versions (reproducible environment)
docker-compose.yml    PostgreSQL, Fuseki and Neo4j for chapter 5
tools/                converters: docs -> Hugo site, docs -> DokuWiki pages
```

## Running the notebooks

Requirements: Julia 1.10 or newer (developed with 1.11) and JupyterLab.

```bash
# install the packages and register the Julia kernel (once)
julia --project=. -e 'using Pkg; Pkg.instantiate(); using IJulia; IJulia.installkernel("Julia")'

# for chapter 6, start Jupyter with several Julia threads
JULIA_NUM_THREADS=8 jupyter lab notebooks
```

`Manifest.toml` pins the versions resolved with Julia 1.11. With another Julia
version, delete it before running `Pkg.instantiate()`.

Every notebook activates the project environment in its first cell. The
notebooks are stored without outputs. If
JupyterLab asks for a kernel, choose the Julia kernel you installed.

Extra services, only for the chapters that need them:

| Chapter | Needs | How |
|---------|-------|-----|
| 5 | PostgreSQL, Fuseki, Neo4j | `docker compose up -d` (stop and delete data with `docker compose down -v`) |
| 8 | An Ollama server with three small models | `ollama pull gemma3:4b`, `ollama pull llama3.2:3b`, `ollama pull nomic-embed-text` |
| 9 | Internet access on first run | Two models (about 90 MB and 500 MB) are downloaded from the Hugging Face Hub |

The database password in `docker-compose.yml` is a throw-away value for local
use; the ports are bound to `127.0.0.1` only.

## Publishing the documents

The files in `docs/` are plain GitHub-flavoured Markdown with four
conventions, so that they convert cleanly:

- YAML front matter with `title`, `description` and `weight` (chapter order),
- formulas as `$...$` (inline) and `$$...$$` (display),
- diagrams as fenced `mermaid` code blocks,
- links between chapters as relative links to the `.md` file.

No Hugo shortcodes and no raw HTML are used.

### A) Hugo site

```bash
tools/build-hugo.sh             # writes build/hugo/
tools/build-hugo.sh serve       # live preview at http://localhost:1313
tools/build-hugo.sh --baseURL https://example.org/julia/
```

On every push to `main` that touches `docs/` or `tools/hugo/`, the GitHub
Actions workflow `.github/workflows/hugo.yaml` builds the same site and deploys
it to GitHub Pages at https://julia-tutorial.molnar.ai (a CNAME record in the
Route53 zone `molnar.ai` pointing to `molnarai.github.io`).

`tools/hugo/` holds only the settings of the site. It mounts `docs/` as its
content folder; layouts, styles, formulas, diagrams, `.md` links and the links
to the notebooks come from the shared theme
[molnar-hugo-theme](https://github.com/molnarai/molnar-hugo-theme).
`tools/hugo/go.mod` pins the theme's version. The first build downloads it,
which needs [Go](https://go.dev). To take the newest version:

```bash
cd tools/hugo && hugo mod get -u github.com/molnarai/molnar-hugo-theme && hugo mod tidy
```

### B) DokuWiki pages

**ARC wiki.** `tools/publish-dokuwiki.sh` converts `docs/` with
`~/bin/dokuwiki-converter` into
`~/AnalyticsResearchCluster/dokuwiki-arc-content/pages/tutorials/julia/`
(`_index.md` becomes `start.txt`). It rewrites chapter links to
`tutorials:julia:` page IDs and links the notebooks to GitHub. The wiki has no
Mermaid plugin, so `tools/dokuwiki-mermaid.py` renders every diagram to a PNG in
`media/tutorials/julia/` with mermaid-cli (`mmdc`, or `npx
@mermaid-js/mermaid-cli`, which needs Node.js and downloads a headless browser
on first use). Image names contain a hash of the diagram, so only changed
diagrams are rendered again. With `--commit` the script also commits and pushes
the pages and images to the wiki content repository.

The pre-push hook `tools/git-hooks/pre-push` runs it with `--commit` whenever
`main` is pushed to `origin`, using `docs/` as pushed. Enable it once per clone
with `git config core.hooksPath tools/git-hooks`; skip it for one push with
`SKIP_DOKUWIKI=1 git push`. A failed publish prints a warning and does not
stop the push.

**Generic DokuWiki (pandoc).**

```bash
tools/md2dokuwiki.sh            # writes build/dokuwiki/julia/*.txt
tools/md2dokuwiki.sh courses:julia     # another namespace
```

Copy the generated folder into `<dokuwiki>/data/pages/`. `_index.md` becomes
the namespace start page. Install two DokuWiki plugins: **mathjax** for the
formulas and **mermaid** for the diagrams. The conversion uses pandoc with the
Lua filter `tools/dokuwiki.lua`.

