# Pester tests for install.ps1, written for Pester 3.4 (the version Windows ships), so they run
# with no module install: `Should Be` syntax, mocks declared at Describe level, Assert-MockCalled.
# Nothing here touches the network or runs a real installer: the API call, the downloads,
# Start-Process and Write-Host are mocked, and downloads are copies of tests/fixtures/assets.
#
#   powershell.exe -NoProfile -Command "Invoke-Pester -Path tests"

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$installScript = Join-Path (Split-Path -Parent $here) 'install.ps1'
$fixtures = Join-Path $here 'fixtures'
$installerName = 'Shipwrit-Viewer-0.2.0-beta.1-win-x64.exe'

# Define install.ps1's functions without running its last line, which would start a real install.
$parseErrors = $null
$installAst = [System.Management.Automation.Language.Parser]::ParseFile($installScript, [ref]$null, [ref]$parseErrors)
foreach ($statement in $installAst.EndBlock.Statements) {
    if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}

# Fresh release objects from the fixture (the tests change them), as the API would return them.
function Get-FixtureReleases {
    $parsed = Get-Content -Raw -LiteralPath (Join-Path $fixtures 'releases.json') | ConvertFrom-Json
    $list = @()
    foreach ($release in $parsed) { $list += $release }
    return , $list
}

function Get-FixtureRelease {
    param([object[]]$Releases, [string]$Tag)
    foreach ($release in $Releases) { if ($release.tag_name -eq $Tag) { return $release } }
}

function Get-FixtureAsset {
    param($Release, [string]$Name)
    foreach ($asset in $Release.assets) { if ($asset.name -eq $Name) { return $asset } }
}

Describe 'install.ps1 as a file' {
    It 'parses with no errors under this PowerShell' {
        @($parseErrors).Count | Should Be 0
    }

    It 'is ASCII with no byte order mark, so 5.1 and irm | iex read it alike' {
        $bytes = [IO.File]::ReadAllBytes($installScript)
        $nonAscii = @($bytes | Where-Object { $_ -gt 127 })
        $nonAscii.Count | Should Be 0
    }

    It 'ends by calling Install-ShipwritViewer with no arguments' {
        $last = $installAst.EndBlock.Statements[$installAst.EndBlock.Statements.Count - 1]
        $last.Extent.Text | Should BeExactly 'Install-ShipwritViewer'
    }

    It 'has no top-level param block' {
        $installAst.ParamBlock | Should BeNullOrEmpty
    }
}

Describe 'Compare-ShipwritVersion' {
    It 'orders by semver precedence' {
        Compare-ShipwritVersion '0.2.0-beta.1' '0.1.1' | Should Be 1
        Compare-ShipwritVersion '0.2.0' '0.2.0-beta.1' | Should Be 1
        Compare-ShipwritVersion '0.2.0-beta.2' '0.2.0-beta.10' | Should Be -1
        Compare-ShipwritVersion '0.2.0-alpha' '0.2.0-beta' | Should Be -1
        Compare-ShipwritVersion '0.2.0-beta' '0.2.0-beta.1' | Should Be -1
        Compare-ShipwritVersion '0.2.0-1' '0.2.0-beta' | Should Be -1
        Compare-ShipwritVersion '1.10.0' '1.9.0' | Should Be 1
        Compare-ShipwritVersion '1.0.0+build.1' '1.0.0' | Should Be 0
    }

    It 'rejects text that is not a version' {
        { Compare-ShipwritVersion '1.0' '1.0.0' } | Should Throw "isn't a semver version"
        ConvertTo-ShipwritVersion '01.0.0' | Should BeNullOrEmpty
    }
}

Describe 'Select-ShipwritRelease' {
    It 'beta: picks the highest version, a pre-release, over a lower stable published later, and skips drafts' {
        $release = Select-ShipwritRelease -Releases (Get-FixtureReleases) -Channel beta
        $release.tag_name | Should Be 'v0.2.0-beta.1'
    }

    It 'stable: picks the newest non-draft, non-prerelease release' {
        $release = Select-ShipwritRelease -Releases (Get-FixtureReleases) -Channel stable
        $release.tag_name | Should Be 'v0.1.1'
    }

    It 'stable: returns nothing when every release is a pre-release or a draft' {
        $releases = @(Get-FixtureReleases | ForEach-Object { $_ } | Where-Object { $_.prerelease -or $_.draft })
        Select-ShipwritRelease -Releases $releases -Channel stable | Should BeNullOrEmpty
    }

    It 'skips tags that are not v followed by a version' {
        $releases = @(
            (New-Object PSObject -Property @{ tag_name = 'nightly'; draft = $false; prerelease = $false }),
            (New-Object PSObject -Property @{ tag_name = '9.9.9'; draft = $false; prerelease = $false }),
            (New-Object PSObject -Property @{ tag_name = 'v1.0.0'; draft = $false; prerelease = $false })
        )
        (Select-ShipwritRelease -Releases $releases -Channel stable).tag_name | Should Be 'v1.0.0'
    }
}

Describe 'Get-ShipwritListedHash' {
    $hash = 'ab' * 32
    $other = 'cd' * 32

    It 'reads the line for the name, with LF endings' {
        $path = Join-Path $TestDrive 'lf'
        [IO.File]::WriteAllText($path, "$other  other.zip`n$($hash.ToUpperInvariant())  $installerName`n")
        Get-ShipwritListedHash -SumsPath $path -Name $installerName | Should BeExactly $hash
    }

    It 'tolerates CRLF endings' {
        $path = Join-Path $TestDrive 'crlf'
        [IO.File]::WriteAllText($path, "$hash  $installerName`r`n$other  other.zip`r`n")
        Get-ShipwritListedHash -SumsPath $path -Name $installerName | Should BeExactly $hash
    }

    It 'stops when the name has no line, or only a near match' {
        $path = Join-Path $TestDrive 'missing'
        [IO.File]::WriteAllText($path, "$hash *$installerName`n$hash  $($installerName.ToLowerInvariant())`n$hash $installerName`n")
        { Get-ShipwritListedHash -SumsPath $path -Name $installerName } | Should Throw 'has no line for'
    }

    It 'stops when the name is listed twice' {
        $path = Join-Path $TestDrive 'twice'
        [IO.File]::WriteAllText($path, "$hash  $installerName`n$other  $installerName`n")
        { Get-ShipwritListedHash -SumsPath $path -Name $installerName } | Should Throw 'more than once'
    }
}

Describe 'Get-ShipwritReleases' {
    $global:ShipwritTestStatus = 0
    Mock Invoke-RestMethod {
        if ($global:ShipwritTestStatus -ne 0) {
            $exception = New-Object System.Exception 'The remote server returned an error.'
            $response = New-Object PSObject -Property @{ StatusCode = $global:ShipwritTestStatus }
            Add-Member -InputObject $exception -MemberType NoteProperty -Name Response -Value $response
            throw (New-Object System.Management.Automation.ErrorRecord $exception, 'WebCmdletWebResponseException', 'InvalidOperation', $null)
        }
        # 5.1 emits a top-level JSON array as one object.
        $parsed = Get-Content -Raw -LiteralPath (Join-Path $fixtures 'releases.json') | ConvertFrom-Json
        Write-Output $parsed -NoEnumerate
    }

    It 'asks for 100 releases with a User-Agent and returns each release' {
        $global:ShipwritTestStatus = 0
        $releases = Get-ShipwritReleases -ApiBase 'https://api.example.test/repos/shipwrit/releases'
        $releases.Count | Should Be 5
        Assert-MockCalled Invoke-RestMethod -Times 1 -Exactly -Scope It -ParameterFilter {
            $Uri -eq 'https://api.example.test/repos/shipwrit/releases/releases?per_page=100' -and $UserAgent -eq 'shipwrit-install'
        }
    }

    It 'stops with a rate-limit message on HTTP 403' {
        $global:ShipwritTestStatus = 403
        { Get-ShipwritReleases -ApiBase 'https://api.example.test' } | Should Throw 'rate limit'
    }

    It 'stops with a rate-limit message on HTTP 429' {
        $global:ShipwritTestStatus = 429
        { Get-ShipwritReleases -ApiBase 'https://api.example.test' } | Should Throw 'rate limit'
    }

    It 'reports other HTTP failures with their status' {
        $global:ShipwritTestStatus = 500
        { Get-ShipwritReleases -ApiBase 'https://api.example.test' } | Should Throw 'HTTP 500'
    }

    Remove-Variable -Scope Global -Name ShipwritTestStatus -ErrorAction SilentlyContinue
}

Describe 'Install-ShipwritViewer' {
    # Each test sets these globals; the mocks read them.
    Mock Get-ShipwritReleases { return , $global:ShipwritTestReleases }
    Mock Save-ShipwritAsset {
        $global:ShipwritTestTempDirs += Split-Path -Parent $Path
        Copy-Item -LiteralPath (Join-Path $global:ShipwritTestAssets (Split-Path -Leaf $Url)) -Destination $Path
    }
    Mock Start-Process {
        if ($global:ShipwritTestStartError) { throw $global:ShipwritTestStartError }
        return New-Object PSObject -Property @{ ExitCode = $global:ShipwritTestExitCode }
    }
    # The cmdlet itself, taken before the mock, so the mock can run the real check.
    $global:ShipwritTestRealSignature = Get-Command -Name Get-AuthenticodeSignature -CommandType Cmdlet
    Mock Get-AuthenticodeSignature {
        if ($global:ShipwritTestSignature) { return New-Object PSObject -Property @{ Status = $global:ShipwritTestSignature } }
        # The real check, on the fake installer: it isn't signed.
        return & $global:ShipwritTestRealSignature -FilePath $FilePath
    }
    Mock Write-Host {}
    # The terms question: never a real prompt. Tests that reach it set these.
    Mock Test-ShipwritInteractive { return $global:ShipwritTestInteractive }
    Mock Read-ShipwritTermsAnswer { return $global:ShipwritTestAnswer }
    # Belt and braces: the release list and the downloads are mocked above, so these never run.
    Mock Invoke-RestMethod { throw 'Invoke-RestMethod called' }
    Mock Invoke-WebRequest { throw 'Invoke-WebRequest called' }

    $savedChannel = $env:SHIPWRIT_CHANNEL
    $savedAcceptTerms = $env:SHIPWRIT_ACCEPT_TERMS

    BeforeEach {
        Remove-Item Env:SHIPWRIT_CHANNEL -ErrorAction SilentlyContinue
        # Most tests are about the install, so the terms are accepted; the terms tests remove this.
        $env:SHIPWRIT_ACCEPT_TERMS = '1'
        $global:ShipwritTestInteractive = $false
        $global:ShipwritTestAnswer = $null
        $global:ShipwritTestReleases = Get-FixtureReleases
        $global:ShipwritTestAssets = Join-Path $TestDrive ('assets-' + [guid]::NewGuid().ToString('N'))
        Copy-Item -LiteralPath (Join-Path $fixtures 'assets') -Destination $global:ShipwritTestAssets -Recurse
        $global:ShipwritTestTemp = Join-Path $TestDrive ('temp-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $global:ShipwritTestTemp | Out-Null
        $global:ShipwritTestTempDirs = @()
        $global:ShipwritTestExitCode = 0
        $global:ShipwritTestStartError = $null
        $global:ShipwritTestSignature = $null
    }

    AfterEach {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS -ErrorAction SilentlyContinue
    }

    # Nothing was fetched: no release list, no download, no installer run.
    function Assert-NothingDownloaded {
        Assert-MockCalled Get-ShipwritReleases -Times 0 -Exactly -Scope It
        Assert-MockCalled Save-ShipwritAsset -Times 0 -Exactly -Scope It
        Assert-MockCalled Invoke-RestMethod -Times 0 -Exactly -Scope It
        Assert-MockCalled Invoke-WebRequest -Times 0 -Exactly -Scope It
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    # The temp folder was used and is gone.
    function Assert-TempRemoved {
        @($global:ShipwritTestTempDirs).Count | Should BeGreaterThan 0
        foreach ($dir in $global:ShipwritTestTempDirs) {
            $dir.StartsWith($global:ShipwritTestTemp) | Should Be $true
            Test-Path -LiteralPath $dir | Should Be $false
        }
        @(Get-ChildItem -LiteralPath $global:ShipwritTestTemp -Force).Count | Should Be 0
    }

    It 'installs the newest release, a pre-release, by default and runs the installer with /S /currentuser' {
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
            (Split-Path -Leaf $FilePath) -eq $installerName -and
            ($ArgumentList -join ' ') -eq '/S /currentuser' -and $Wait -and $PassThru
        }
        Assert-MockCalled Save-ShipwritAsset -Times 1 -Exactly -Scope It -ParameterFilter {
            $Url -eq "https://github.com/shipwrit/releases/releases/download/v0.2.0-beta.1/$installerName"
        }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*0.2.0-beta.1 is a beta*' }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*0.2.0-beta.1 is installed*' }
        Assert-TempRemoved
    }

    It 'names the beta terms and the privacy notice, with their URLs, before installing' {
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*Shipwrit Viewer beta terms*' }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*https://github.com/shipwrit/releases/blob/main/TERMS.md*' }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*https://github.com/shipwrit/releases/blob/main/PRIVACY.md*' }
    }

    It '-AcceptTerms accepts the terms without asking' {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS
        Install-ShipwritViewer -AcceptTerms -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 0 -Exactly -Scope It
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It 'SHIPWRIT_ACCEPT_TERMS=1 accepts the terms without asking' {
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 0 -Exactly -Scope It
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*SHIPWRIT_ACCEPT_TERMS=1*' }
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It 'asks in an interactive session, and a yes downloads and installs' {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS
        $global:ShipwritTestInteractive = $true
        $global:ShipwritTestAnswer = ' Y '
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 1 -Exactly -Scope It
        Assert-MockCalled Save-ShipwritAsset -Times 2 -Exactly -Scope It
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It 'stops before any download when the answer is no' {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS
        $global:ShipwritTestInteractive = $true
        $global:ShipwritTestAnswer = 'n'
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "didn't accept the Shipwrit Viewer beta terms"
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 1 -Exactly -Scope It
        Assert-NothingDownloaded
    }

    It 'treats an empty answer, or anything but yes, as no' {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS
        $global:ShipwritTestInteractive = $true
        foreach ($answer in '', 'sure', 'yes please') {
            $global:ShipwritTestAnswer = $answer
            { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "didn't accept"
        }
        Assert-NothingDownloaded
    }

    It 'asks when SHIPWRIT_ACCEPT_TERMS is set to anything but 1' {
        $env:SHIPWRIT_ACCEPT_TERMS = 'yes'
        $global:ShipwritTestInteractive = $true
        $global:ShipwritTestAnswer = 'n'
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "didn't accept"
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 1 -Exactly -Scope It
    }

    It 'never asks in a non-interactive session, and stops before any download naming both ways to accept' {
        Remove-Item Env:SHIPWRIT_ACCEPT_TERMS
        $global:ShipwritTestInteractive = $false
        $failure = $null
        try { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } catch { $failure = $_.Exception.Message }
        $failure | Should Match 'nothing was downloaded or installed'
        $failure | Should Match '-AcceptTerms'
        $failure | Should Match 'SHIPWRIT_ACCEPT_TERMS=1'
        Assert-MockCalled Read-ShipwritTermsAnswer -Times 0 -Exactly -Scope It
        Assert-NothingDownloaded
    }

    It 'adds TLS 1.2 to the enabled protocols' {
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        ([Net.ServicePointManager]::SecurityProtocol -band [Net.SecurityProtocolType]::Tls12) | Should Be ([Net.SecurityProtocolType]::Tls12)
    }

    It 'prints the unsigned notice for the unsigned fake installer' {
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*unsigned beta build*' }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like "*'More info', then 'Run anyway'*" }
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -like '*Smart App Control*must be off*' }
    }

    It 'prints no unsigned notice when the signature is valid' {
        $global:ShipwritTestSignature = 'Valid'
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Write-Host -Times 0 -Exactly -Scope It -ParameterFilter { $Object -like '*unsigned*' }
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It '-Channel stable installs the newest stable release' {
        # The fixture has no 0.1.1 installer to copy, so the download stops it after the choice.
        { Install-ShipwritViewer -Channel stable -TempRoot $global:ShipwritTestTemp } | Should Throw
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -eq 'Installing Shipwrit Viewer 0.1.1, stable release.' }
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    It 'SHIPWRIT_CHANNEL=stable picks the stable channel when -Channel is not given' {
        $env:SHIPWRIT_CHANNEL = 'stable'
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw
        Assert-MockCalled Write-Host -Scope It -ParameterFilter { $Object -eq 'Installing Shipwrit Viewer 0.1.1, stable release.' }
    }

    It '-Channel beta wins over SHIPWRIT_CHANNEL' {
        $env:SHIPWRIT_CHANNEL = 'stable'
        Install-ShipwritViewer -Channel beta -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It 'stops on an unknown channel' {
        $env:SHIPWRIT_CHANNEL = 'nightly'
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "Unknown channel 'nightly'"
        Assert-MockCalled Get-ShipwritReleases -Times 0 -Exactly -Scope It
    }

    It 'stops clearly when there is no stable release yet' {
        $global:ShipwritTestReleases = @($global:ShipwritTestReleases | Where-Object { $_.prerelease -or $_.draft })
        { Install-ShipwritViewer -Channel stable -TempRoot $global:ShipwritTestTemp } | Should Throw 'no stable release of Shipwrit Viewer yet'
        Assert-MockCalled Save-ShipwritAsset -Times 0 -Exactly -Scope It
    }

    It 'stops when there is no release at all' {
        $global:ShipwritTestReleases = @()
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw 'no release of Shipwrit Viewer yet'
    }

    It 'stops when the release has no installer asset' {
        $release = Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1'
        $release.assets = @($release.assets | Where-Object { $_.name -ne $installerName })
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "has no $installerName"
        Assert-MockCalled Save-ShipwritAsset -Times 0 -Exactly -Scope It
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'stops when the release has no SHA256SUMS asset' {
        $release = Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1'
        $release.assets = @($release.assets | Where-Object { $_.name -ne 'SHA256SUMS' })
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw 'has no SHA256SUMS'
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    }

    It 'stops when SHA256SUMS has no line for the installer, and removes the temp folder' {
        $sums = Join-Path $global:ShipwritTestAssets 'SHA256SUMS'
        [IO.File]::WriteAllText($sums, ('ab' * 32) + "  Shipwrit-Viewer-0.2.0-beta.1-win-x64.zip`n")
        (Get-FixtureAsset (Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1') 'SHA256SUMS').digest = $null
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw 'has no line for'
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    It 'stops on a tampered installer without running it, and removes the temp folder' {
        Add-Content -LiteralPath (Join-Path $global:ShipwritTestAssets $installerName) -Value 'tampered'
        # No API digest, so SHA256SUMS is the check that catches it.
        (Get-FixtureAsset (Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1') $installerName).digest = $null
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "doesn't match SHA256SUMS"
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    It 'accepts a CRLF SHA256SUMS' {
        $sums = Join-Path $global:ShipwritTestAssets 'SHA256SUMS'
        [IO.File]::WriteAllText($sums, ([IO.File]::ReadAllText($sums) -replace "`n", "`r`n"))
        (Get-FixtureAsset (Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1') 'SHA256SUMS').digest = $null
        Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp
        Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It
    }

    It "stops when the installer doesn't match GitHub's asset digest" {
        (Get-FixtureAsset (Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1') $installerName).digest = 'sha256:' + ('0' * 64)
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "doesn't match GitHub's digest"
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    It "stops when SHA256SUMS doesn't match GitHub's asset digest" {
        (Get-FixtureAsset (Get-FixtureRelease $global:ShipwritTestReleases 'v0.2.0-beta.1') 'SHA256SUMS').digest = 'sha256:' + ('0' * 64)
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw "SHA256SUMS doesn't match GitHub's digest"
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    It 'stops when the installer exits non-zero, and removes the temp folder' {
        $global:ShipwritTestExitCode = 2
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw 'exited with code 2'
        Assert-TempRemoved
    }

    It 'names Smart App Control when Windows refuses to start the installer' {
        $global:ShipwritTestStartError = 'An Application Control policy has blocked this file.'
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw 'Smart App Control'
        Assert-TempRemoved
    }

    It 'removes the temp folder when a download fails' {
        Remove-Item -LiteralPath (Join-Path $global:ShipwritTestAssets 'SHA256SUMS')
        { Install-ShipwritViewer -TempRoot $global:ShipwritTestTemp } | Should Throw
        Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
        Assert-TempRemoved
    }

    $env:SHIPWRIT_CHANNEL = $savedChannel
    $env:SHIPWRIT_ACCEPT_TERMS = $savedAcceptTerms
    foreach ($name in 'ShipwritTestInteractive', 'ShipwritTestAnswer', 'ShipwritTestReleases', 'ShipwritTestAssets', 'ShipwritTestTemp', 'ShipwritTestTempDirs', 'ShipwritTestExitCode', 'ShipwritTestStartError', 'ShipwritTestSignature', 'ShipwritTestRealSignature') {
        Remove-Variable -Scope Global -Name $name -ErrorAction SilentlyContinue
    }
}
