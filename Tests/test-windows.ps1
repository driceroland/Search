[CmdletBinding()]
param(
    [string] $DotNet = 'dotnet',
    [switch] $Smoke
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
& $DotNet build (Join-Path $root 'Search.Windows.sln') --nologo
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $DotNet test (Join-Path $PSScriptRoot 'Search.Tests.csproj') --no-build --nologo
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if ($Smoke) {
    # WebView2 appends a profile, origin and IndexedDB filenames subject to MAX_PATH.
    $data = Join-Path $root ('build/windows/smoke/' + [Guid]::NewGuid().ToString('N').Substring(0, 12))
    $app = Join-Path $root 'build/windows/bin/Search.Windows/Debug/net8.0-windows10.0.19041.0/Search.exe'
    $child = Start-Process -FilePath $app -ArgumentList @('--smoke-test', '--data-dir', ('"' + $data + '"')) `
        -WorkingDirectory $root -WindowStyle Hidden -PassThru
    if (-not $child.WaitForExit(450000)) {
        Stop-Process -Id $child.Id
        throw "Search smoke test timed out. Test data is in $data"
    }

    $report = Join-Path $data 'smoke-test.txt'
    if (Test-Path -LiteralPath $report) { Get-Content -LiteralPath $report }
    if ($child.ExitCode -ne 0) { throw "Search smoke test exited with $($child.ExitCode). Test data is in $data" }
}
