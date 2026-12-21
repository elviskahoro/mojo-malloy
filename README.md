# malloy-mojo

Malloy SDK and compile service, both in Mojo (pinned to Mojo 1.3).

## Why

The PyPI `malloy` package bundles a 2024 compiler and has not been updated since early 2025. We need the current Malloy compiler (`@malloydata/malloy`) without Node on any host that runs Malloy.

## Design

We own the whole stack except the compiler itself. No `malloy-cli`, no `malloy-service` fork.

- **Compiler**: the unmodified `@malloydata/malloy` npm package (current), pinned by version. Updating Malloy means bumping that version.
- **Host** (`host/`, a few dozen lines of TypeScript, ours): loads the compiler, answers the compiler's schema lookups from connections we define, compiles a model plus a query to SQL and replies. Built in CI into one self-contained binary with the compiler inside (Node is a build-time dependency only; hosts need no Node). It is long-lived and event driven: it reads a request from stdin and writes the reply to stdout, with no polling.
- **Service** (`service/`, Mojo): starts the host once, restarts it if it exits, and serves compile requests.
- **SDK** (`src/malloy/`, Mojo): `Runtime`, model loading, `get_sql`, and a `Connection` trait.
- **Python access**: decided in the roadmap issues.

Why not `malloy-cli`: stub-table and connection handling, caching and process lifetime are the parts we need control of, and the CLI's config model is not ours.

## Build

```
uv sync
uv run mojo build -I src service/main.mojo -o build/malloy-mojo-service
```

### Host binary

Built with `cd host && npm run package` (esbuild bundle + `@yao-pkg/pkg`, node24, linux x86_64).
Measured: about 80 MB; a cold `compile` of `duckdb.table('information_schema.columns')` takes about 0.6 s
including process start. It needs no Node on `PATH`.

### Releases

Pushing a `vX.Y.Z` tag (matching `pypkg/pyproject.toml`) runs `.rwx/release.yml`:
it builds the host binary, the Mojo service and the wheel, smoke-tests each with
no Node on `PATH`, and publishes them as release assets —
`malloy-host-linux-x86_64`, `malloy-mojo-service-linux-x86_64` and the wheel —
each with a `.sha256` file, plus `BUILD-INFO.txt` recording the binary sizes and
the cold-compile latency measured on that run. PR and CLI runs of the same file
build and smoke-test only; nothing is published without a tag.

Roadmap: see the GitHub issues.
