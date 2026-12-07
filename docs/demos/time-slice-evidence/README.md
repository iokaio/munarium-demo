<!-- SPDX-License-Identifier: Apache-2.0 -->
# Time-slice evidence

## Business case

Juniper Workshop needs to explain how many ceramics came through each station
at the end of a month. A supervisor can search the dated figures alongside
current handling and dispatch policies, then follow each section's citation
to the rows that produced it. A later correction cannot silently rewrite a
published month.

## Run locally

Install Python 3.12, the .NET 10 SDK and Docker Compose with a local Linux
container engine. Run from the repository root with a fresh project name.
The test builds and tests the .NET app, starts the stack, runs the business
workflow, and compares stdout to the [shared contract](../../../src/time-slice-evidence/CONTRACT.md).

```powershell
./src/time-slice-evidence/local.ps1 -Action test -Project demo-c-workshop -BasePort 18300
./src/time-slice-evidence/local.ps1 -Action clean -Project demo-c-workshop
```

```sh
sh src/time-slice-evidence/local.sh test demo-c-workshop-posix 18300
sh src/time-slice-evidence/local.sh clean demo-c-workshop-posix
```

Use `up` to start only the seven services and `down` to remove the containers
while retaining PostgreSQL state. DynamoDB Local runs in memory. Use `clean`
to remove the project's PostgreSQL volumes too. Choose a fresh project for
another test. Credentials and the mutable folder are retained in the ignored
project directory under `.local/time-slice-evidence/`. The test saves stdout
under `artifacts/time-slice-evidence/<project>/dotnet.txt`.

## What the test establishes

- Matrix sees two original policies, a changed handling policy, a new dispatch
  policy and a deleted file. Apply and acknowledge the deletion explicitly.
- PostgreSQL yields two dated documents. Each contains independently sealed
  station and order sections. DynamoDB Local yields two dated documents from
  a reviewed PartiQL contract.
- An undeclared history and an unbounded join both return
  `query_document_history_required`. A backdated event changes the proposed
  September result and the rerun returns `query_document_slice_changed`.
- Server retrieves all four slice documents with local hash and Lens CPU
  search. The app checks source paths and hashes, resolves all six sealed
  sections and verifies the effective execution stages for Lens search.

A section is a separate read, even when two sections use the same date. The
date binds the reviewed statement and the evidence identifies the captured
result. There is no shared transaction across the sections or the two sources.
The .NET app uses the published `Ioka.Munarium.Client` and
`Ioka.Munarium.Matrix.Client` packages, both pinned to 1.5.2. It uses Server
REST for the evidence and semantic-build operations outside that Server
package's named API.

Model weights and inference are local to the CPU Lens container. Cosmos
emulator qualification is optional and has not run for this demo. The workflow
uses the single fictional fixture in the contract.

## Pinned stack

| Component | Version | Image index SHA-256 |
| --- | --- | --- |
| Munarium Server | 1.5.2 | `c5317d55023832ef09816f7aa5fd5ed3ddbac007fc3f268be86cf7fbdcb37f89` |
| Munarium Matrix | 1.5.2 | `ca2ef662b4070eb619fe64497c90eda0d90baf23c86339f252eabc071b0cc4b0` |
| Munarium Lens CPU | 1.5.2 | `976e32d7831070398719bf503df9162db145e490284eea9eac7640ceca3971e3` |
| pgvector PostgreSQL | 16 | `ccc6e83d6e35e931dc7c5def2022729d5a6c370318d099181995567ff1fb4d6b` |
| DynamoDB Local | 3.1.0 | `7ef4a2c45b58c2901e70a4f28e0953a422c2c631baaaf5e2c15e0805740c7752` |
