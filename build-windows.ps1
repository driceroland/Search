[CmdletBinding()]
param(
    [ValidateSet('win-x64', 'win-arm64')]
    [string] $Runtime = 'win-x64',
    [string] $DotNet = 'dotnet',
    # Compatibility with existing build commands. All packages now use installed runtimes.
    [switch] $FrameworkDependent
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$project = Join-Path $root 'Sources/Search/Search.Windows.csproj'
$version = (Get-Content -Raw -LiteralPath (Join-Path $root 'VERSION')).Trim()
# Keep the lightweight publish separate from old self-contained outputs.
$output = Join-Path $root "build/windows/publish/$version/$Runtime-desktop"
$zip = Join-Path $root "build/windows/Search-$version-$Runtime.zip"

& $DotNet publish $project -c Release -r $Runtime --self-contained false -p:DebugType=None -o $output
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $output
Copy-Item -LiteralPath (Join-Path $root 'Sources/Search/public_suffix_list.dat') -Destination $output
Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination $output
$images = New-Item -Path (Join-Path $output '.github') -ItemType Directory -Force
Copy-Item -LiteralPath (Join-Path $root '.github/screenshot.png') -Destination $images.FullName
Copy-Item -LiteralPath (Join-Path $root 'WINDOWS-PARITY.md') -Destination $output
# SDK XML documentation is for development. Both WebView2 bindings and
# the architecture-specific loader are used to start the installed runtime.
$files = Get-ChildItem -LiteralPath $output | Where-Object { $_.Extension -ne '.xml' }
Compress-Archive -LiteralPath $files.FullName -DestinationPath $zip -Force

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
try {
    $paths = $archive.Entries.FullName -replace '\\', '/'
    foreach ($required in 'Search.exe', 'Search.dll', 'Search.Core.dll', 'WebView2Loader.dll',
                         'Search.runtimeconfig.json', 'README.md', '.github/screenshot.png') {
        if ($paths -notcontains $required) { throw "Missing $required in $zip" }
    }
    $bundled = $paths -match '(^|/)(coreclr\.dll|hostfxr\.dll|msedgewebview2\.exe|.*\.(ttf|otf))$'
    if ($bundled) { throw "Unexpected runtime or font in $zip ($bundled)" }
} finally {
    $archive.Dispose()
}
$bytes = (Get-Item -LiteralPath $zip).Length
Write-Host ("{0:N2} MB compressed" -f ($bytes / 1000000))
Write-Output $zip
