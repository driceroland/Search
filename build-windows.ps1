[CmdletBinding()]
param(
    [ValidateSet('win-x64', 'win-arm64')]
    [string] $Runtime = 'win-x64',
    [string] $DotNet = 'dotnet',
    [switch] $FrameworkDependent
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$project = Join-Path $root 'Sources/Search/Search.Windows.csproj'
$version = (Get-Content -Raw -LiteralPath (Join-Path $root 'VERSION')).Trim()
$flavor = if ($FrameworkDependent) { "$Runtime-framework-dependent" } else { $Runtime }
$output = Join-Path $root "build/windows/publish/$version/$flavor"
$zip = Join-Path $root "build/windows/Search-$version-$flavor.zip"
$selfContained = (-not $FrameworkDependent).ToString().ToLowerInvariant()

& $DotNet publish $project -c Release -r $Runtime --self-contained $selfContained -o $output
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $output
Copy-Item -LiteralPath (Join-Path $root 'Sources/Search/public_suffix_list.dat') -Destination $output
Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination $output
$images = New-Item -Path (Join-Path $output '.github') -ItemType Directory -Force
Copy-Item -LiteralPath (Join-Path $root '.github/screenshot-windows.png') -Destination $images.FullName
Copy-Item -LiteralPath (Join-Path $root 'WINDOWS-PARITY.md') -Destination $output
$files = Get-ChildItem -LiteralPath $output | Where-Object {
    # Don't repack platform-specific guides left by an earlier publish.
    $_.Name -notlike 'README.*.md' -and $_.Name -notin @('LICENSE.Markdig', 'Markdig.dll', 'Markdig.pdb')
}
Compress-Archive -LiteralPath $files.FullName -DestinationPath $zip -Force
Write-Output $zip
