<!-- SPDX-License-Identifier: Apache-2.0 -->
# Run time-slice evidence in Python or Rust

Both walkthroughs capture two historical snapshots of the fictional Juniper
Workshop, resolve their sealed rows, and check that enrolling Lens preserves
the evidence. A passing run prints the ten lines in the [shared
contract](../../../src/time-slice-evidence/CONTRACT.md). Diagnostics go to
stderr, and any failed check exits nonzero.

## Run locally

Use a local Docker engine with Linux containers, Docker Compose, and host
Python 3.12 or later. The wrappers run the repository capacity preflight,
build the application image, run the language gates, and start a fresh stack
for each walkthrough with the default fictional fixture profile.

| Walkthrough | PowerShell from the repository root | POSIX from the repository root |
| --- | --- | --- |
| Python | `./src/time-slice-evidence/python/local.ps1 -Action test -Project demo-d-python -Port 18400` | `sh src/time-slice-evidence/python/local.sh test demo-d-python 18400` |
| Rust | `./src/time-slice-evidence/rust/local.ps1 -Action test -Project demo-d-rust -Port 18405` | `sh src/time-slice-evidence/rust/local.sh test demo-d-rust 18405` |

Use a fresh `demo-d-` project for every run. Choose a base port from 18400
through 18495. The stack uses five consecutive loopback ports. Its project
credentials and writable copy of the policy folder live below
`.local/time-slice-evidence/<project>/`. The wrapper compares stdout to
the contract and saves it under `artifacts/time-slice-evidence/<project>/`.

Run the same command with `stop` in place of `test` to remove that
project's containers, network, and volumes. The local fixture copy and
reports remain available for inspection.

## Runtime and test scope

The shared Compose file pins Server, Matrix, and CPU Lens to the 1.5.2
image indexes. Python uses PyPI packages `munarium-client==1.5.2` and
`munarium-matrix==1.5.2`. Rust uses the crates.io Server client
`munarium-client = 1.5.2` and the REST client crate from Matrix revision
`8e6d43dd9e409c3ff4b3762d51c3b94499278fdb`, the commit tagged
`matrix-clients-v1.5.2`.

Both applications submit Matrix operations and read Server results through
their respective SDKs. A shared fixture loader changes only the disposable
PostgreSQL and DynamoDB inputs between captures. Matrix reads PostgreSQL
with the fixture's read-only role and reads policies from its read-only
mount. The real stack exercises CPU embeddings and reranking without a
hosted provider or chat completion.

The hash search recovers the evidence IDs and their logical result hashes
from the dated documents. The Lens search returns ranked excerpts. Each
excerpt's source hash must match the corresponding verified document before
the app checks that document's sealed rows again.

## Recorded validation

On 2026-12-06, the PowerShell test actions passed in `demo-d-python-06` and
`demo-d-rust-06` on Windows Docker Desktop with Linux/AMD64 containers.
Both captured stdout files matched all ten contract lines and had identical
SHA-256 `ca79a6131b5b50740e6fc3814b2fae0de52dc1cbc314d0d2526355e76b7869f3`.
The Python run passed Ruff formatting and lint, mypy, and two pytest tests.
The Rust run passed `cargo fmt --check`, Clippy with warnings as errors, and
one Rust unit test. The POSIX wrappers passed shell syntax checks.
