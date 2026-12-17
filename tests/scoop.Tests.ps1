# Pester tests for the Scoop bucket: bucket/shipwrit-viewer.json and the two scripts the
# scoop-autoupdate workflow runs around Scoop's checkver.ps1 (scripts/Get-ScoopVersion.ps1 and
# scripts/Test-ScoopManifest.ps1). Written for Pester 3.4, like install.Tests.ps1. Nothing here
# touches the network or needs Scoop.
#
#   powershell.exe -NoProfile -Command "Invoke-Pester -Path tests"
#
# Scoop isn't installed where these were written, so its own code never runs here. Where a test
# applies the manifest's checkver or autoupdate fields, it does what Scoop's documentation says
# Scoop does (see Expand-ScoopHashRegex); the real run is checked on the first beta.

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here
$manifestPath = Join-Path $root 'bucket\shipwrit-viewer.json'
$getVersion = Join-Path $root 'scripts\Get-ScoopVersion.ps1'
$testManifest = Join-Path $root 'scripts\Test-ScoopManifest.ps1'
$fixtures = Join-Path $here 'fixtures'
$releasesFixture = Join-Path $fixtures 'releases.json'
$sumsFixture = Join-Path $fixtures 'assets\SHA256SUMS'
$zipName = 'Shipwrit-Viewer-0.2.0-beta.1-win-x64.zip'
$zipHash = 'abababababababababababababababababababababababababababababababab'
$placeholder = '0' * 64

function Get-Manifest { [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json }

function Get-FixtureReleases {
    $parsed = [IO.File]::ReadAllText($releasesFixture) | ConvertFrom-Json
    $list = @()
    foreach ($release in $parsed) { $list += $release }
    return , $list
}

# Writes a release list to a file the way the workflow saves the API's answer, and returns its path.
function Save-Releases {
    param([object[]]$Releases, [string]$Name)
    $path = Join-Path $TestDrive $Name
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject @($Releases) -Depth 10))
    return $path
}

function Save-Manifest {
    param($Manifest, [string]$Name)
    $path = Join-Path $TestDrive $Name
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $Manifest -Depth 10))
    return $path
}

# The manifest as the workflow expects it after updating to 0.2.0-beta.1 from the fixture release.
function New-UpdatedManifest {
    param([string]$Version = '0.2.0-beta.1', [string]$Hash = $zipHash)
    $manifest = Get-Manifest
    $manifest.version = $Version
    $manifest.architecture.'64bit'.url = "https://github.com/shipwrit/releases/releases/download/v$Version/Shipwrit-Viewer-$Version-win-x64.zip"
    $manifest.architecture.'64bit'.hash = $Hash
    return $manifest
}

# A hash regex from the manifest's autoupdate, made concrete for one download URL as Scoop's
# find_hash_in_textfile (lib/autoupdate.ps1) is documented to: templates such as $sha256 become
# capture groups as they are, then the URL variables are put in regex-escaped. Scoop then matches
# the whole SHA256SUMS text with -match and takes group 1. This mirrors Scoop; it doesn't run it.
function Expand-ScoopHashRegex {
    param([string]$Regex, [string]$Url)
    $Regex = $Regex.Replace('$sha256', '([a-fA-F0-9]{64})')
    $basename = $Url.Substring($Url.LastIndexOf('/') + 1)
    $baseurl = $Url.Substring(0, $Url.LastIndexOf('/'))
    return $Regex.Replace('$basename', [regex]::Escape($basename)).Replace('$baseurl', [regex]::Escape($baseurl))
}

function Find-ScoopHash {
    param([string]$Text, [string]$Url)
    $regex = Expand-ScoopHashRegex (Get-Manifest).autoupdate.architecture.'64bit'.hash.regex $Url
    if ($Text -match $regex) { return $Matches[1] }
    return $null
}

function Get-ZipUrl {
    param([string]$Version)
    return (Get-Manifest).autoupdate.architecture.'64bit'.url.Replace('$version', $Version)
}

Describe 'bucket/shipwrit-viewer.json as a file' {
    It 'is ASCII with no byte order mark and LF line endings' {
        $bytes = [IO.File]::ReadAllBytes($manifestPath)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should Be 0
        @($bytes | Where-Object { $_ -eq 13 }).Count | Should Be 0
    }

    It 'parses as JSON' {
        { Get-Manifest } | Should Not Throw
    }

    It 'has the fields Scoop needs' {
        $manifest = Get-Manifest
        foreach ($field in 'version', 'description', 'homepage', 'license', 'architecture', 'shortcuts', 'checkver', 'autoupdate') {
            $manifest.PSObject.Properties[$field] | Should Not BeNullOrEmpty
        }
        $manifest.architecture.'64bit'.url | Should Not BeNullOrEmpty
        $manifest.architecture.'64bit'.hash | Should Match '^[0-9a-fA-F]{64}$'
    }

    It 'names the license as Proprietary with the beta terms'' URL' {
        $license = (Get-Manifest).license
        $license.identifier | Should BeExactly 'Proprietary'
        $license.url | Should BeExactly 'https://github.com/shipwrit/releases/blob/main/TERMS.md'
    }

    It 'says in its notes that using the Viewer means accepting the beta terms, with their URL' {
        $line = @((Get-Manifest).notes | Where-Object { $_ -like '*beta terms*' })
        $line.Count | Should Be 1
        $line[0] | Should Match 'accepting the Shipwrit Viewer beta terms'
        $line[0] | Should Match ([regex]::Escape('https://github.com/shipwrit/releases/blob/main/TERMS.md'))
    }

    It 'points url at its own version, as autoupdate writes it' {
        $manifest = Get-Manifest
        $manifest.version | Should Match '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$'
        $manifest.architecture.'64bit'.url | Should BeExactly (Get-ZipUrl $manifest.version)
    }

    It 'makes a Start menu shortcut to Shipwrit Viewer.exe at the zip root, with no extract_dir, bin or persist' {
        $manifest = Get-Manifest
        $shortcuts = @($manifest.shortcuts)
        $shortcuts.Count | Should Be 1
        $shortcuts[0][0] | Should BeExactly 'Shipwrit Viewer.exe'
        $shortcuts[0][1] | Should BeExactly 'Shipwrit Viewer'
        $manifest.PSObject.Properties['extract_dir'] | Should BeNullOrEmpty
        $manifest.architecture.'64bit'.PSObject.Properties['extract_dir'] | Should BeNullOrEmpty
        $manifest.PSObject.Properties['bin'] | Should BeNullOrEmpty
        $manifest.PSObject.Properties['persist'] | Should BeNullOrEmpty
    }
}

Describe 'the manifest autoupdate urls' {
    It 'builds the zip url the GitHub release gives' {
        $beta = (Get-FixtureReleases) | Where-Object { $_.tag_name -eq 'v0.2.0-beta.1' }
        $asset = $beta.assets | Where-Object { $_.name -eq $zipName }
        Get-ZipUrl '0.2.0-beta.1' | Should BeExactly $asset.browser_download_url
    }

    It 'reads the hash from the same release''s SHA256SUMS' {
        $beta = (Get-FixtureReleases) | Where-Object { $_.tag_name -eq 'v0.2.0-beta.1' }
        $asset = $beta.assets | Where-Object { $_.name -eq 'SHA256SUMS' }
        $zipUrl = Get-ZipUrl '0.2.0-beta.1'
        $hashUrl = (Get-Manifest).autoupdate.architecture.'64bit'.hash.url.Replace('$baseurl', $zipUrl.Substring(0, $zipUrl.LastIndexOf('/')))
        $hashUrl | Should BeExactly $asset.browser_download_url
    }
}

Describe 'the manifest autoupdate hash regex' {
    It 'takes the zip''s hash from the release''s two-space SHA256SUMS' {
        Find-ScoopHash ([IO.File]::ReadAllText($sumsFixture)) (Get-ZipUrl '0.2.0-beta.1') | Should BeExactly $zipHash
    }

    It 'takes the installer''s hash for the installer''s name, so it keys on the file name' {
        $url = (Get-ZipUrl '0.2.0-beta.1') -replace '\.zip$', '.exe'
        Find-ScoopHash ([IO.File]::ReadAllText($sumsFixture)) $url | Should BeExactly '67e5699da395f962b93a5f8291ac915e0f3d6538c90030d4d7929d239b45e69d'
    }

    It 'reads CRLF lines too' {
        $text = [IO.File]::ReadAllText($sumsFixture).Replace("`n", "`r`n")
        Find-ScoopHash $text (Get-ZipUrl '0.2.0-beta.1') | Should BeExactly $zipHash
    }

    It 'skips lines for other files whose names contain or resemble the zip''s' {
        # The bundle, a name with another character where a dot is, a path, and beta.11 come first.
        $text = [IO.File]::ReadAllText((Join-Path $fixtures 'scoop\SHA256SUMS-decoys'))
        Find-ScoopHash $text (Get-ZipUrl '0.2.0-beta.1') | Should BeExactly ('4' * 64)
    }

    It 'matches nothing in a one-space line (Scoop then falls back to its own search)' {
        $text = [IO.File]::ReadAllText((Join-Path $fixtures 'scoop\SHA256SUMS-one-space'))
        Find-ScoopHash $text (Get-ZipUrl '0.2.0-beta.1') | Should BeNullOrEmpty
    }
}

Describe 'the manifest checkver' {
    It 'reads the release list, not releases/latest, so betas count' {
        $checkver = (Get-Manifest).checkver
        $checkver.url | Should BeExactly 'https://api.github.com/repos/shipwrit/releases/releases?per_page=100'
        $checkver.jsonpath | Should BeExactly '$[?(@.draft == false)].tag_name'
    }

    It 'gets the version out of beta and stable tags' {
        $regex = (Get-Manifest).checkver.regex
        ('v0.2.0-beta.1' -match $regex) | Should Be $true
        $Matches[1] | Should BeExactly '0.2.0-beta.1'
        ('v1.0.0' -match $regex) | Should Be $true
        $Matches[1] | Should BeExactly '1.0.0'
    }

    It 'takes the newest-created non-draft release on its own, which is why the workflow passes a version' {
        # The jsonpath keeps the non-draft tags in the API's order (newest created first) and the
        # regex takes the first. In the fixture that is 0.1.1, created after 0.2.0-beta.1.
        $tags = @((Get-FixtureReleases) | Where-Object { $_.draft -eq $false } | ForEach-Object { $_.tag_name })
        ($tags[0] -match (Get-Manifest).checkver.regex) | Should Be $true
        $Matches[1] | Should BeExactly '0.1.1'
        & $getVersion -Path $releasesFixture | Should BeExactly '0.2.0-beta.1'
    }
}

Describe 'Get-ScoopVersion.ps1' {
    It 'takes the highest semver: a beta above a stable created later, with drafts left out' {
        # The fixture's drafts v0.4.0 and v0.3.0-beta.1 are higher still; the workflow's token
        # sees drafts, so they must be skipped.
        & $getVersion -Path $releasesFixture | Should BeExactly '0.2.0-beta.1'
    }

    It 'takes a stable release above the betas' {
        $releases = Get-FixtureReleases
        $stable = ($releases | Where-Object { $_.tag_name -eq 'v0.2.0-beta.1' } | ConvertTo-Json -Depth 10 | ConvertFrom-Json)
        $stable.tag_name = 'v0.2.0'
        $stable.prerelease = $false
        foreach ($asset in $stable.assets) { $asset.name = $asset.name.Replace('0.2.0-beta.1', '0.2.0') }
        $releases.Count | Should Be 5
        $path = Save-Releases -Releases (@($stable) + $releases) -Name 'stable.json'
        & $getVersion -Path $path | Should BeExactly '0.2.0'
    }

    It 'prints nothing when there are only drafts' {
        $drafts = @((Get-FixtureReleases) | Where-Object { $_.draft -eq $true })
        $drafts.Count | Should Be 2
        $path = Save-Releases -Releases $drafts -Name 'drafts.json'
        & $getVersion -Path $path | Should BeNullOrEmpty
    }

    It 'prints nothing when there are no releases' {
        $path = Join-Path $TestDrive 'empty.json'
        [IO.File]::WriteAllText($path, '[]')
        & $getVersion -Path $path | Should BeNullOrEmpty
    }

    It 'stops when the release has no portable zip' {
        $releases = Get-FixtureReleases
        $beta = $releases | Where-Object { $_.tag_name -eq 'v0.2.0-beta.1' }
        $beta.assets = @($beta.assets | Where-Object { $_.name -ne $zipName })
        $path = Save-Releases -Releases $releases -Name 'no-zip.json'
        { & $getVersion -Path $path } | Should Throw 'has no Shipwrit-Viewer-0.2.0-beta.1-win-x64.zip'
    }

    It 'stops when the release has no SHA256SUMS' {
        $releases = Get-FixtureReleases
        $beta = $releases | Where-Object { $_.tag_name -eq 'v0.2.0-beta.1' }
        $beta.assets = @($beta.assets | Where-Object { $_.name -ne 'SHA256SUMS' })
        $path = Save-Releases -Releases $releases -Name 'no-sums.json'
        { & $getVersion -Path $path } | Should Throw 'has no SHA256SUMS'
    }
}

Describe 'Test-ScoopManifest.ps1' {
    # The manifest before its first update: the expected first beta with the placeholder hash.
    $initial = Save-Manifest (New-UpdatedManifest -Hash $placeholder) 'initial.json'

    It 'passes the first update from the placeholder' {
        $path = Save-Manifest (New-UpdatedManifest) 'updated.json'
        & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $initial | Should Match 'Manifest checked: 0\.2\.0-beta\.1'
    }

    It 'passes a run that changed nothing' {
        $path = Save-Manifest (New-UpdatedManifest) 'same.json'
        & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $path | Should Match 'Manifest checked'
    }

    It 'stops when the version isn''t the one picked' {
        $path = Save-Manifest (New-UpdatedManifest) 'updated.json'
        { & $testManifest -Path $path -Version '0.2.0-beta.2' -SumsPath $sumsFixture -PreviousPath $initial } | Should Throw "version is '0.2.0-beta.1'"
    }

    It 'stops when the url isn''t the version''s zip' {
        $manifest = New-UpdatedManifest
        $manifest.architecture.'64bit'.url = $manifest.architecture.'64bit'.url.Replace('.zip', '.exe')
        $path = Save-Manifest $manifest 'bad-url.json'
        { & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $initial } | Should Throw '64-bit url'
    }

    It 'stops when the hash is still the placeholder' {
        $path = Save-Manifest (New-UpdatedManifest -Hash $placeholder) 'placeholder.json'
        { & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $initial } | Should Throw 'still the placeholder'
    }

    It 'stops when the hash isn''t the zip''s line in SHA256SUMS' {
        $path = Save-Manifest (New-UpdatedManifest -Hash '67e5699da395f962b93a5f8291ac915e0f3d6538c90030d4d7929d239b45e69d') 'exe-hash.json'
        { & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $initial } | Should Throw 'but SHA256SUMS lists'
    }

    It 'stops when a published version''s hash changes' {
        $old = Save-Manifest (New-UpdatedManifest -Hash ('c' * 64)) 'old.json'
        $path = Save-Manifest (New-UpdatedManifest) 'new.json'
        { & $testManifest -Path $path -Version '0.2.0-beta.1' -SumsPath $sumsFixture -PreviousPath $old } | Should Throw 'never replaced'
    }
}
