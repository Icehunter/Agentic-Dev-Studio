function Invoke-StudioPython {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [AllowEmptyCollection()][AllowEmptyString()][string[]]$ArgumentList = @()
    )

    $PSNativeCommandUseErrorActionPreference = $false
    $candidates = if ($env:OS -eq 'Windows_NT') { 'py.exe', 'python.exe' } else { 'python3', 'python' }
    foreach ($candidate in $candidates) {
        $application = Get-Command -Name $candidate -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (-not $application) { continue }
        $prefix = @()
        if ($candidate -eq 'py.exe') { $prefix = @('-3') }
        & $application.Source @prefix -c 'import sys; raise SystemExit(sys.version_info < (3, 10))' 2>$null
        if ($LASTEXITCODE -ne 0) { continue }

        # Legacy Windows PowerShell rewrites native quotes and drops empty
        # arguments. Pass the entire vector as one ASCII argument instead.
        $json = ConvertTo-Json -InputObject @($ArgumentList) -Compress
        $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))
        $encoding = $null
        try {
            if ($env:OS -eq 'Windows_NT') {
                $encoding = [Console]::OutputEncoding
                [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
            }
            & $application.Source @prefix -X utf8 $ScriptPath --encoded-argv $encoded
        } finally {
            if ($null -ne $encoding) { [Console]::OutputEncoding = $encoding }
        }
        return
    }
    throw 'Studio requires Python 3.10 or newer. Put py.exe or python.exe on PATH on Windows.'
}
