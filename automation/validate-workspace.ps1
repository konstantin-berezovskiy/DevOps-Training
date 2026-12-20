[CmdletBinding()]
param(
    [Parameter()]
    [string] $RootPath = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$requiredPaths = @(
    'courseware',
    'presentations',
    'labs',
    'infrastructure',
    'automation',
    'instructor',
    'assets',
    'DevOps-Training.code-workspace',
    '.azure/project-plan.md'
)

$missingPaths = foreach ($path in $requiredPaths) {
    if (-not (Test-Path (Join-Path $RootPath $path))) {
        $path
    }
}

if ($missingPaths) {
    throw "Missing required workspace paths: $($missingPaths -join ', ')"
}

$workspacePath = Join-Path $RootPath 'DevOps-Training.code-workspace'
$workspace = Get-Content -Raw $workspacePath | ConvertFrom-Json
if ($workspace.folders.Count -lt 7) {
    throw 'The workspace must contain all seven content roots.'
}

Write-Host "Workspace validation passed: $RootPath" -ForegroundColor Green
