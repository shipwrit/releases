# Checks bucket/shipwrit-viewer.json after Scoop's checkver.ps1 has updated it, so the workflow
# never commits a manifest Scoop got wrong:
#   - version is the one Get-ScoopVersion.ps1 picked;
#   - the 64-bit url is that version's portable zip on shipwrit/releases;
#   - the hash is the zip's line in the release's SHA256SUMS (read here, not by Scoop), and not the
#     placeholder of 64 zeros;
#   - when the version didn't change, the hash didn't either (a published zip is never replaced),
#     unless the old hash was the placeholder.
#
#   .\scripts\Test-ScoopManifest.ps1 -Path bucket\shipwrit-viewer.json -Version 0.2.0-beta.1 `
#       -SumsPath SHA256SUMS -PreviousPath before.json
#
# Throws on the first failed check. Runs on Windows PowerShell 5.1 and PowerShell 7.
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$SumsPath,
    [Parameter(Mandatory = $true)][string]$PreviousPath
)
$ErrorActionPreference = 'Stop'

# install.ps1's functions (Get-ShipwritListedHash), without running its last line.
$installScript = Join-Path (Split-Path -Parent $PSScriptRoot) 'install.ps1'
$parseErrors = $null
$installAst = [System.Management.Automation.Language.Parser]::ParseFile($installScript, [ref]$null, [ref]$parseErrors)
if (@($parseErrors).Count -gt 0) { throw "install.ps1 doesn't parse: $($parseErrors[0].Message)" }
foreach ($statement in $installAst.EndBlock.Statements) {
    if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}

$placeholder = '0' * 64
$manifest = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
$previous = [IO.File]::ReadAllText($PreviousPath) | ConvertFrom-Json

$zipName = "Shipwrit-Viewer-$Version-win-x64.zip"
$expectedUrl = "https://github.com/shipwrit/releases/releases/download/v$Version/$zipName"

if ([string]$manifest.version -cne $Version) {
    throw "The manifest's version is '$($manifest.version)', not $Version."
}
$url = [string]$manifest.architecture.'64bit'.url
if ($url -cne $expectedUrl) {
    throw "The manifest's 64-bit url is '$url', not $expectedUrl."
}
$hash = [string]$manifest.architecture.'64bit'.hash
if ($hash -notmatch '^[0-9a-fA-F]{64}$') { throw "The manifest's 64-bit hash '$hash' isn't a SHA-256." }
if ($hash -eq $placeholder) { throw "The manifest's 64-bit hash is still the placeholder." }
$listed = Get-ShipwritListedHash -SumsPath $SumsPath -Name $zipName
if ($hash -ine $listed) {
    throw "The manifest's 64-bit hash is $hash, but SHA256SUMS lists $listed for $zipName."
}

$previousHash = [string]$previous.architecture.'64bit'.hash
if ([string]$previous.version -ceq $Version -and $previousHash -ne $placeholder -and $previousHash -ine $hash) {
    throw "$zipName had hash $previousHash and now has $hash. A published zip is never replaced; check the release before updating the manifest."
}

Write-Output "Manifest checked: $Version, $url, sha256 $($hash.ToLowerInvariant())."
