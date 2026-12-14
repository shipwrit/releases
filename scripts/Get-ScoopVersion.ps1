# Prints the version bucket/shipwrit-viewer.json should be at, given the release list of
# shipwrit/releases as the GitHub API returns it (GET /repos/shipwrit/releases/releases), saved to
# a file. It is the release install.ps1 installs by default: the highest semver among the
# non-draft releases tagged v<version>, betas included (Select-ShipwritRelease, channel beta).
# Prints nothing when there is no such release yet. Throws when that release lacks the portable
# zip or SHA256SUMS, since the manifest's url and hash need both.
#
#   .\scripts\Get-ScoopVersion.ps1 -Path releases.json
#
# The workflow passes this version to Scoop's checkver.ps1 rather than trusting the manifest's own
# checkver, which takes the newest-created release (see .github/workflows/scoop-autoupdate.yml).
# Runs on Windows PowerShell 5.1 and PowerShell 7.
param(
    [Parameter(Mandatory = $true)][string]$Path
)
$ErrorActionPreference = 'Stop'

# install.ps1's functions, without running its last line, which would start a real install.
$installScript = Join-Path (Split-Path -Parent $PSScriptRoot) 'install.ps1'
$parseErrors = $null
$installAst = [System.Management.Automation.Language.Parser]::ParseFile($installScript, [ref]$null, [ref]$parseErrors)
if (@($parseErrors).Count -gt 0) { throw "install.ps1 doesn't parse: $($parseErrors[0].Message)" }
foreach ($statement in $installAst.EndBlock.Statements) {
    if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}

# 5.1 emits a top-level JSON array as one object; assign first, then enumerate.
$parsed = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
$releases = @()
foreach ($release in $parsed) { $releases += $release }

$release = Select-ShipwritRelease -Releases $releases -Channel 'beta'
if ($null -eq $release) { return }
$version = ([string]$release.tag_name).Substring(1)

$zipName = "Shipwrit-Viewer-$version-win-x64.zip"
$names = @()
foreach ($asset in @($release.assets)) { if ($null -ne $asset) { $names += [string]$asset.name } }
if ($names -cnotcontains $zipName) { throw "Release $($release.tag_name) has no $zipName, so the Scoop manifest can't point at it." }
if ($names -cnotcontains 'SHA256SUMS') { throw "Release $($release.tag_name) has no SHA256SUMS, so the Scoop manifest's hash can't be checked." }

Write-Output $version
