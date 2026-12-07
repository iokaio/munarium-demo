#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
cd "$(dirname "$0")"
action=${1:-test}
project=${2:-demo-b-lens}
case "$project" in demo-b-?*) ;; *) echo 'Use a demo-b- project name' >&2; exit 2 ;; esac
case "$project" in *[!a-z0-9-]*) exit 2 ;; esac
case "$(docker context inspect --format '{{.Endpoints.docker.Host}}')" in
  unix://*|npipe://*) ;;
  *) echo 'Select a local Docker context' >&2; exit 2 ;;
esac
test "$(docker info --format '{{.OSType}}')" = linux

compose() {
  docker compose --parallel 1 --env-file ../../.env.local.sample -p "$project" -f compose.yaml "$@"
}
compose config --quiet
case "$action" in
  down) compose down; exit ;;
  clean)
    compose down --volumes
    for language in python dotnet rust; do
      image="$project-$language"
      if docker image inspect "$image" >/dev/null 2>&1; then docker image rm "$image"; fi
    done
    exit ;;
  up|test) ;;
  *) echo 'Use up, test, down or clean' >&2; exit 2 ;;
esac
test "${DEMO_PROFILE:-default}" = default
sh ../../tools/demo_preflight.sh lens-semantic-search default
if [ "$action" = up ]; then compose up -d server; exit; fi

run="$(date -u +%Y%m%dT%H%M%SZ)-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
report="../../artifacts/lens-semantic-search/test/$run"
mkdir -p "$report"
echo "Reports: artifacts/lens-semantic-search/test/$run"
git rev-parse HEAD > "$report/demo-revision.txt"

finish() {
  status=$?
  trap - 0
  compose logs --no-color server lens postgres > "$report/stack.log" 2>&1 || :
  if ! compose down; then status=1; fi
  exit "$status"
}
trap finish 0
compose build python dotnet rust
compose run --rm --no-deps -T --entrypoint sh python -ec 'ruff check . && ruff format --check . && mypy --strict . && pytest -q'
compose run --rm --no-deps -T --entrypoint sh dotnet -ec 'trap "dotnet build-server shutdown" EXIT; dotnet format tests/LensDemo.Tests.csproj --verify-no-changes --no-restore && dotnet test tests/LensDemo.Tests.csproj -c Release --no-build --no-restore -nodeReuse:false -p:UseSharedCompilation=false'
compose run --rm --no-deps -T --entrypoint sh rust -ec 'cargo fmt --check && cargo clippy --offline --locked --all-targets -- -D warnings && cargo test --offline --locked'
compose up -d server
case "$(uname -s)" in MINGW*|MSYS*) export MSYS_NO_PATHCONV=1 ;; esac
for language in python dotnet rust; do
  echo "$language"
  if ! compose run --rm --no-deps -T "$language" > "$report/$language.json" 2> "$report/$language.log"; then
    cat "$report/$language.log" >&2
    exit 1
  fi
  cat "$report/$language.log" >&2
  collection=$(sed -n 's/^Collection \(support-[a-f0-9]*\).*/\1/p' "$report/$language.log")
  for attempt in 1 2 3 4 5 6 7 8 9 10; do
    compose exec -T postgres psql -X -At -U lens_demo -d lens_demo -v ON_ERROR_STOP=1 \
      -v "collection=$collection" -f /shadow.sql > "$report/$language-shadow.tsv"
    if [ "$(grep -c '^semantic_index|compared|' "$report/$language-shadow.tsv")" -eq 2 ] &&
       [ "$(grep -c '^rerank|compared|' "$report/$language-shadow.tsv")" -eq 2 ]; then break; fi
    if [ "$attempt" -eq 10 ]; then
      cat "$report/$language-shadow.tsv" >&2
      echo 'Missing successful shadow comparisons' >&2
      exit 1
    fi
    sleep 1
  done
  compose run --rm --no-deps -T "score-$language" < "$report/$language.json" > "$report/$language-table.txt"
  cat "$report/$language-table.txt"
done
cmp "$report/python-table.txt" "$report/dotnet-table.txt"
cmp "$report/python-table.txt" "$report/rust-table.txt"
