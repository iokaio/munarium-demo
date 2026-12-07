# SPDX-License-Identifier: Apache-2.0
[CmdletBinding()]
param(
    [ValidateSet('up','test','down','clean')][string]$Action = 'test',
    [ValidatePattern('^demo-b-[a-z0-9-]+$')][string]$Project = 'demo-b-lens'
)
$ErrorActionPreference = 'Stop'
if ((& docker context inspect --format '{{.Endpoints.docker.Host}}') -notmatch '^(npipe|unix)://' -or $LASTEXITCODE -ne 0) {
    throw 'Select a local Docker context'
}
if ((& docker info --format '{{.OSType}}') -ne 'linux' -or $LASTEXITCODE -ne 0) {
    throw 'Use Linux containers'
}
Push-Location $PSScriptRoot
$compose = @('compose', '--parallel', '1', '--env-file', '../../.env.local.sample', '-p', $Project, '-f', 'compose.yaml')
try {
    & docker @compose config --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Invalid Compose configuration' }
    $languages = @('python', 'dotnet', 'rust')
    if ($Action -eq 'down' -or $Action -eq 'clean') {
        if ($Action -eq 'clean') {
            & docker @compose down --volumes
        }
        else {
            & docker @compose down
        }
        if ($LASTEXITCODE -ne 0) { throw 'Compose shutdown failed' }
        if ($Action -eq 'clean') {
            foreach ($language in $languages) {
                $image = "$Project-$language"
                $present = & docker image ls --quiet --filter "reference=${image}:latest"
                if ($LASTEXITCODE -ne 0) { throw "Could not check runner image $image" }
                if ($present) {
                    & docker image rm $image
                    if ($LASTEXITCODE -ne 0) { throw "Could not remove runner image $image" }
                }
            }
        }
        return
    }

    if ($env:DEMO_PROFILE -and $env:DEMO_PROFILE -ne 'default') { throw 'Use the default fixture profile' }
    & ../../tools/demo_preflight.ps1 -Demo lens-semantic-search -FixtureProfile default
    if ($Action -eq 'up') {
        & docker @compose up -d server
        if ($LASTEXITCODE -ne 0) { throw 'Compose startup failed' }
        return
    }

    $run = [guid]::NewGuid().ToString('N')
    $report = "../../artifacts/lens-semantic-search/test/$run"
    New-Item -ItemType Directory -Force $report | Out-Null
    Write-Output "Reports: artifacts/lens-semantic-search/test/$run"
    & git rev-parse HEAD | Set-Content "$report/demo-revision.txt"
    try {
        & docker @compose build @languages
        if ($LASTEXITCODE -ne 0) { throw 'Runner build failed' }
        $gates = @{
            python = 'ruff check . && ruff format --check . && mypy --strict . && pytest -q'
            dotnet = 'trap "dotnet build-server shutdown" EXIT; dotnet format tests/LensDemo.Tests.csproj --verify-no-changes --no-restore && dotnet test tests/LensDemo.Tests.csproj -c Release --no-build --no-restore -nodeReuse:false -p:UseSharedCompilation=false'
            rust = 'cargo fmt --check && cargo clippy --offline --locked --all-targets -- -D warnings && cargo test --offline --locked'
        }
        foreach ($language in $languages) {
            & docker @compose run --rm --no-deps -T --entrypoint sh $language -ec $gates[$language]
            if ($LASTEXITCODE -ne 0) { throw "$language checks failed" }
        }
        & docker @compose up -d server
        if ($LASTEXITCODE -ne 0) { throw 'Compose startup failed' }
        foreach ($language in $languages) {
            Write-Output $language
            & docker @compose run --rm --no-deps -T $language > "$report/$language.json" 2> "$report/$language.log"
            $exitCode = $LASTEXITCODE
            $runLog = Get-Content "$report/$language.log"
            $runLog | Write-Output
            if ($exitCode -ne 0) { throw "$language workflow failed" }
            $collection = ($runLog | Select-String '^Collection (support-[a-f0-9]{12})$').Matches.Groups[1].Value
            if (-not $collection) { throw "Missing collection name for $language" }
            $compared = $false
            for ($attempt = 0; $attempt -lt 10; $attempt++) {
                $shadow = & docker @compose exec -T postgres psql -X -At -U lens_demo -d lens_demo -v ON_ERROR_STOP=1 -v "collection=$collection" -f /shadow.sql
                if ($LASTEXITCODE -ne 0) { throw 'Could not read shadow comparisons' }
                $shadow | Set-Content "$report/$language-shadow.tsv"
                if (@($shadow -match '^semantic_index\|compared\|').Count -eq 2 -and @($shadow -match '^rerank\|compared\|').Count -eq 2) {
                    $compared = $true
                    break
                }
                Start-Sleep -Seconds 1
            }
            if (-not $compared) { throw "Missing successful shadow comparisons for $language" }
            Get-Content -Raw "$report/$language.json" | & docker @compose run --rm --no-deps -T "score-$language" > "$report/$language-table.txt"
            if ($LASTEXITCODE -ne 0) { throw "$language scoring failed" }
            Get-Content "$report/$language-table.txt"
        }
        $expected = Get-Content -Raw "$report/python-table.txt"
        foreach ($language in @('dotnet', 'rust')) {
            if ((Get-Content -Raw "$report/$language-table.txt") -cne $expected) { throw "$language ranking table differs" }
        }
    }
    finally {
        & docker @compose logs --no-color server lens postgres > "$report/stack.log" 2>&1
        & docker @compose down
        if ($LASTEXITCODE -ne 0) { throw 'Compose shutdown failed' }
    }
}
finally {
    Pop-Location
}
