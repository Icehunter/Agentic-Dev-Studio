# PowerShell entry point for the installed studio's Bash helpers.
param([string]$Action)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'python.ps1')

$operationArgs = @($args)
$arguments = switch ($Action) {
    'bash' {
        if ($operationArgs.Count -eq 0) { throw 'Provide a Bash script or pass -c and a Bash command.' }
        @('bash') + $operationArgs
    }
    'status' {
        if ($operationArgs.Count -ne 0) { throw 'status does not take arguments.' }
        'bash', '.claude/statusline.sh', '--project-only'
    }
    'artifact' {
        if ($operationArgs.Count -lt 1 -or $operationArgs.Count -gt 2) {
            throw 'Usage: studio.ps1 artifact <project-relative path> [role]'
        }
        @('bash', '.claude/hooks/validate-agent-artifact.sh', '--path') + $operationArgs
    }
    default {
        throw 'Usage: studio.ps1 bash <arguments> | status | artifact <path> [role]'
    }
}

$studioDirectory = Split-Path -Parent $PSScriptRoot
$runtime = Join-Path $studioDirectory 'hooks/runtime.py'
Push-Location -LiteralPath (Split-Path -Parent $studioDirectory)
try {
    Invoke-StudioPython -ScriptPath $runtime -ArgumentList $arguments
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $code
