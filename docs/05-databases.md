---
title: "Querying databases: SQL, SPARQL, Cypher"
description: "Query PostgreSQL with SQL, Apache Jena Fuseki with SPARQL and Neo4j with Cypher, and turn every result into a DataFrame."
weight: 5
---

# 5. Querying databases: SQL, SPARQL, Cypher

**Notebook:** `notebooks/05-databases.ipynb`

**Goals.** You can connect from Julia to a relational database, an RDF triple
store and a property-graph database, send parameterised queries, and receive
results as DataFrames.

## 5.1 Three data models, three query languages

| | Relational | RDF triple store | Property graph |
|---|-----------|------------------|----------------|
| Server | PostgreSQL | Apache Jena Fuseki | Neo4j |
| Language | SQL | SPARQL | Cypher |
| Unit of data | Row in a table | Triple *subject–predicate–object* | Node and relationship with properties |
| Schema | Fixed, declared | Open, ontology optional | Optional labels and types |
| Strength | Aggregation, transactions | Data integration, global identifiers, reasoning | Path queries, traversals |
| Julia access | LibPQ.jl | HTTP.jl (SPARQL protocol) | HTTP.jl (Neo4j HTTP API) |

```mermaid
flowchart LR
    J[Julia session]
    J -->|LibPQ.jl<br/>PostgreSQL wire protocol :5432| PG[(PostgreSQL)]
    J -->|HTTP.jl<br/>SPARQL protocol :3030| FU[(Fuseki)]
    J -->|HTTP.jl<br/>HTTP API :7474| NEO[(Neo4j)]
    PG --> DF[DataFrame]
    FU --> DF
    NEO --> DF
```

The same small data set is used in all three systems: people, the
departments they work in, and who collaborates with whom.

```mermaid
erDiagram
    DEPARTMENT ||--o{ PERSON : employs
    PERSON }o--o{ PERSON : collaborates_with
    DEPARTMENT {
        int id PK
        string name
        string building
    }
    PERSON {
        int id PK
        string name
        int born
        int dept_id FK
    }
```

## 5.2 Starting the servers

The repository contains a `docker-compose.yml` that starts all three servers
with the credentials used below.

```bash
docker compose up -d
docker compose ps
```

| Service | URL | User | Password |
|---------|-----|------|----------|
| PostgreSQL | `localhost:5432`, database `tutorial` | `julia` | `julia-tutorial` |
| Fuseki | `http://localhost:3030`, dataset `tutorial` | `admin` | `julia-tutorial` |
| Neo4j | `http://localhost:7474` | `neo4j` | `julia-tutorial` |

> **Never hard-code real credentials.** Read them from environment variables:
> `get(ENV, "PGPASSWORD", "julia-tutorial")`.

```julia
using LibPQ, HTTP, JSON3, DataFrames, Tables, Base64
```

## 5.3 SQL with PostgreSQL

### Connecting

```julia
conn = LibPQ.Connection(
    "host=localhost port=5432 dbname=tutorial user=julia password=julia-tutorial")
```

### Creating tables and loading data

```julia
execute(conn, """
    CREATE TABLE IF NOT EXISTS department (
        id       integer PRIMARY KEY,
        name     text NOT NULL,
        building text
    );
    CREATE TABLE IF NOT EXISTS person (
        id      integer PRIMARY KEY,
        name    text NOT NULL,
        born    integer,
        dept_id integer REFERENCES department(id)
    );
""")
```

`LibPQ.load!` inserts any Tables.jl source with a prepared statement:

```julia
people = DataFrame(id = 1:3, name = ["Ada", "Alan", "Grace"],
                   born = [1815, 1912, 1906], dept_id = [1, 2, 2])

execute(conn, "BEGIN;")
LibPQ.load!(people, conn,
    "INSERT INTO person (id, name, born, dept_id) VALUES (\$1, \$2, \$3, \$4);")
execute(conn, "COMMIT;")
```

### Querying

The result of `execute` is a Tables.jl source, so pipe it into `DataFrame`:

```julia
df = execute(conn, "SELECT * FROM person ORDER BY born") |> DataFrame
```

**Always pass values as parameters**, never by string interpolation. This
prevents SQL injection and lets the server cache the plan.

```julia
# good: placeholders $1, $2, ... and a vector of values
execute(conn, "SELECT name FROM person WHERE born > \$1", [1900]) |> DataFrame

# bad: "SELECT name FROM person WHERE born > $year"
```

Joins and aggregation run in the database:

```julia
sql = """
    SELECT d.name AS department, count(*) AS n, round(avg(p.born)) AS mean_born
    FROM person p JOIN department d ON d.id = p.dept_id
    GROUP BY d.name
    ORDER BY n DESC
"""
execute(conn, sql) |> DataFrame
```

A SQL `NULL` arrives as `missing`. Close the connection when you are done:

```julia
close(conn)
```

### Other relational databases

The same pattern works elsewhere through the common **DBInterface.jl** API
(`DBInterface.connect`, `DBInterface.execute`): SQLite.jl, MySQL.jl,
DuckDB.jl and ODBC.jl.

## 5.4 SPARQL with Apache Jena Fuseki

### The RDF model

RDF stores facts as triples. Subjects and predicates are IRIs, objects are
IRIs or literals.

```mermaid
flowchart LR
    ada["ex:ada"] -->|rdf:type| P["ex:Person"]
    ada -->|ex:name| n1["'Ada'"]
    ada -->|ex:born| y1["1815"]
    ada -->|ex:worksIn| math["ex:math"]
    ada -->|ex:collaboratesWith| alan["ex:alan"]
    math -->|ex:name| n2["'Mathematics'"]
```

The same graph in Turtle syntax:

```turtle
@prefix ex: <http://example.org/> .

ex:ada a ex:Person ;
    ex:name "Ada" ;
    ex:born 1815 ;
    ex:worksIn ex:math ;
    ex:collaboratesWith ex:alan .
```

### The SPARQL protocol

A SPARQL endpoint is a plain HTTP service. No driver is needed.

```mermaid
sequenceDiagram
    participant J as Julia (HTTP.jl)
    participant F as Fuseki
    J->>F: POST /tutorial/sparql<br/>Content-Type: application/sparql-query<br/>Accept: application/sparql-results+json<br/>body: SELECT ...
    F-->>J: 200 OK, JSON with head.vars and results.bindings
    J->>J: JSON3.read, build DataFrame
```

| Endpoint | Purpose | `Content-Type` of the request body |
|----------|---------|--------------|
| `/tutorial/sparql` | Read queries (`SELECT`, `ASK`, `CONSTRUCT`) | `application/sparql-query` |
| `/tutorial/update` | `INSERT`, `DELETE`, `CLEAR` | `application/sparql-update` |
| `/tutorial/data` | Upload or download whole graphs | `text/turtle`, `application/n-triples`, ... |

### A small SPARQL client

```julia
const FUSEKI = "http://localhost:3030/tutorial"

function sparql_select(query; endpoint = FUSEKI * "/sparql")
    resp = HTTP.post(endpoint,
        ["Content-Type" => "application/sparql-query",
         "Accept" => "application/sparql-results+json"], query)
    json = JSON3.read(resp.body)
    vars = Symbol.(json.head.vars)
    rows = map(json.results.bindings) do b
        NamedTuple{Tuple(vars)}(Tuple(haskey(b, v) ? sparql_value(b[v]) : missing for v in vars))
    end
    isempty(rows) ? DataFrame([v => Any[] for v in vars]...) : DataFrame(rows)
end

# convert a typed RDF literal to a Julia value
function sparql_value(term)
    dt = get(term, :datatype, "")
    v  = term.value
    endswith(dt, "#integer") ? parse(Int, v) :
    endswith(dt, "#decimal") || endswith(dt, "#double") ? parse(Float64, v) :
    endswith(dt, "#boolean") ? v == "true" : String(v)
end
```

The JSON result format has one *binding* per row; a variable that is unbound
(for example in an `OPTIONAL` clause) is simply absent, which the client maps
to `missing`.

### Loading and querying

```julia
turtle = """
@prefix ex: <http://example.org/> .
ex:ada a ex:Person ; ex:name "Ada" ; ex:born 1815 ; ex:worksIn ex:math .
ex:math a ex:Department ; ex:name "Mathematics" .
"""
# reading is anonymous; writing needs the admin account (HTTP basic authentication)
auth = "Basic " * base64encode("admin:julia-tutorial")
HTTP.post(FUSEKI * "/data", ["Content-Type" => "text/turtle", "Authorization" => auth], turtle)

sparql_select("""
    PREFIX ex: <http://example.org/>
    SELECT ?name ?born ?dept WHERE {
        ?p a ex:Person ; ex:name ?name ; ex:born ?born .
        OPTIONAL { ?p ex:worksIn/ex:name ?dept }
    }
    ORDER BY ?born
""")
```

Aggregation and property paths:

```sparql
PREFIX ex: <http://example.org/>

# people per department
SELECT ?dept (COUNT(?p) AS ?n) WHERE {
    ?p ex:worksIn/ex:name ?dept .
} GROUP BY ?dept

# everyone reachable from Ada through one or more collaborations
SELECT DISTINCT ?name WHERE {
    ex:ada ex:collaboratesWith+ ?other .
    ?other ex:name ?name .
}
```

The same client works against any public endpoint, for example Wikidata
(`https://query.wikidata.org/sparql`) or DBpedia.

## 5.5 Cypher with Neo4j

### The property-graph model

Nodes have *labels* and properties; relationships have a *type*, a direction
and properties.

```mermaid
flowchart LR
    ada(["Person<br/>name: Ada<br/>born: 1815"]) -->|WORKS_IN| math(["Department<br/>name: Mathematics"])
    alan(["Person<br/>name: Alan<br/>born: 1912"]) -->|WORKS_IN| cs(["Department<br/>name: Computer Science"])
    ada -->|"COLLABORATES_WITH<br/>since: 1936"| alan
```

Cypher describes graph patterns with ASCII art: `(node)-[:RELATIONSHIP]->(node)`.

```cypher
MATCH (p:Person)-[:WORKS_IN]->(d:Department {name: 'Computer Science'})
WHERE p.born > 1900
RETURN p.name AS name, p.born AS born
ORDER BY born
```

### A small Cypher client

Neo4j exposes a transactional HTTP endpoint that accepts JSON. A request holds
a list of statements with parameters.

```julia
const NEO4J = "http://localhost:7474/db/neo4j/tx/commit"
const NEO4J_AUTH = "Basic " * base64encode("neo4j:julia-tutorial")

function cypher(statement; params = Dict{String,Any}(), endpoint = NEO4J)
    body = JSON3.write(Dict("statements" =>
        [Dict("statement" => statement, "parameters" => params)]))
    resp = HTTP.post(endpoint,
        ["Content-Type" => "application/json", "Accept" => "application/json",
         "Authorization" => NEO4J_AUTH], body)
    json = JSON3.read(resp.body)
    isempty(json.errors) || error(json.errors[1].message)
    result = json.results[1]
    cols = Symbol.(result.columns)
    rows = [NamedTuple{Tuple(cols)}(Tuple(something(x, missing) for x in r.row))
            for r in result.data]
    isempty(rows) ? DataFrame([c => Any[] for c in cols]...) : DataFrame(rows)
end
```

### Creating and querying a graph

`MERGE` creates a node or relationship only if it does not exist yet, which
makes loading idempotent. `UNWIND` turns a list parameter into rows, so a
whole table is loaded in one round trip.

```julia
people = [Dict("name" => "Ada", "born" => 1815, "dept" => "Mathematics"),
          Dict("name" => "Alan", "born" => 1912, "dept" => "Computer Science")]

cypher("""
    UNWIND \$rows AS row
    MERGE (p:Person {name: row.name}) SET p.born = row.born
    MERGE (d:Department {name: row.dept})
    MERGE (p)-[:WORKS_IN]->(d)
"""; params = Dict("rows" => people))

cypher("MATCH (p:Person) WHERE p.born > \$year RETURN p.name AS name, p.born AS born";
       params = Dict("year" => 1900))
```

Where Cypher shines is path queries:

```cypher
// collaborators of collaborators, up to three hops
MATCH (a:Person {name: 'Ada'})-[:COLLABORATES_WITH*1..3]-(b:Person)
WHERE a <> b
RETURN DISTINCT b.name AS name

// shortest collaboration chain between two people
MATCH path = shortestPath(
    (a:Person {name: 'Ada'})-[:COLLABORATES_WITH*]-(b:Person {name: 'Donald'}))
RETURN [n IN nodes(path) | n.name] AS chain, length(path) AS hops
```

## 5.6 The same question in three languages

*How many people work in each department?*

```sql
SELECT d.name AS department, count(*) AS n
FROM person p JOIN department d ON d.id = p.dept_id
GROUP BY d.name;
```

```sparql
PREFIX ex: <http://example.org/>
SELECT ?department (COUNT(?p) AS ?n) WHERE {
    ?p ex:worksIn ?d . ?d ex:name ?department .
} GROUP BY ?department
```

```cypher
MATCH (p:Person)-[:WORKS_IN]->(d:Department)
RETURN d.name AS department, count(p) AS n
```

| Concept | SQL | SPARQL | Cypher |
|---------|-----|--------|--------|
| Pattern | `FROM ... JOIN ... ON` | Triple patterns in `WHERE { }` | `MATCH (a)-[r]->(b)` |
| Filter | `WHERE` | `FILTER` | `WHERE` |
| Optional match | `LEFT JOIN` | `OPTIONAL { }` | `OPTIONAL MATCH` |
| Aggregate | `GROUP BY` | `GROUP BY` | Implicit by non-aggregated `RETURN` columns |
| Transitive closure | `WITH RECURSIVE` | Property path `p+` | Variable length `-[:R*]-` |
| Parameter | `$1` | (client side) | `$name` |

## 5.7 Good practice

- Keep credentials in environment variables or a secrets manager.
- Use parameters for every value that comes from outside.
- Let the database filter and aggregate; fetch only what you need.
- Close connections (`close(conn)`), or use the `do` block form so that it
  happens even when an error is thrown.
- Wrap multi-statement changes in a transaction.

## Exercises

1. In PostgreSQL, add a table `collaboration(a, b, since)` and write a query
   that lists, for every person, the number of collaborators.
2. Write the SQL `WITH RECURSIVE` query that finds everyone reachable from
   Ada through collaborations, and compare it with the SPARQL property path
   and the Cypher variable-length pattern.
3. Extend `sparql_select` so that it also handles `ASK` queries (the JSON
   result has a `boolean` field instead of `results`).
4. Query the public Wikidata endpoint for the ten most populous cities and
   return a DataFrame. Remember to set a `User-Agent` header.
5. In Neo4j, compute each person's *degree* (number of collaboration
   relationships) and plot it as a bar chart (chapter 4).

## Further reading

- [LibPQ.jl](https://github.com/iamed2/LibPQ.jl) and [DBInterface.jl](https://github.com/JuliaDatabases/DBInterface.jl)
- [SPARQL 1.1 Query Language](https://www.w3.org/TR/sparql11-query/) and [SPARQL 1.1 Protocol](https://www.w3.org/TR/sparql11-protocol/)
- [Apache Jena Fuseki](https://jena.apache.org/documentation/fuseki2/)
- [Neo4j Cypher manual](https://neo4j.com/docs/cypher-manual/current/) and [HTTP API](https://neo4j.com/docs/http-api/current/)

Previous: [Data visualization](04-data-visualization.md) · Next: [Parallel processing](06-parallel-processing.md)
