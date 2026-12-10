# Run this from the template checkout or pass its full path.
param(
    [Parameter(Position = 0)][string]$Target,
    [switch]$DryRun,
    [switch]$RefreshSkills,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'python.ps1')

$arguments = @()
if ($DryRun) { $arguments += '--dry-run' }
if ($RefreshSkills) { $arguments += '--refresh-skills' }
if ($Help) { $arguments += '--help' }
if ($Target) { $arguments += @('--', $Target) }

Invoke-StudioPython -ScriptPath (Join-Path $PSScriptRoot 'install.py') -ArgumentList $arguments
exit $LASTEXITCODE
