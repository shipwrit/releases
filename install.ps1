# Installs Shipwrit Viewer for Windows x64 from GitHub Releases in shipwrit/releases, for the current
# user, without admin rights:
#
#   irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
#
# By default it installs the newest release, betas included. For the newest stable release only,
# set SHIPWRIT_CHANNEL first (in the same PowerShell window):
#
#   $env:SHIPWRIT_CHANNEL = 'stable'; irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
#
# Shipwrit Viewer is used under the Shipwrit Viewer beta terms
# (https://github.com/shipwrit/releases/blob/main/TERMS.md). Before it downloads anything the script
# names them and asks whether you accept them; anything but yes stops it. Where it can't ask (a
# non-interactive session), accept them up front with SHIPWRIT_ACCEPT_TERMS:
#
#   $env:SHIPWRIT_ACCEPT_TERMS = '1'; irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
#
# or, once the function is defined in the session, Install-ShipwritViewer -AcceptTerms.
#
# What it does: picks the release from the GitHub API, downloads the installer
# (Shipwrit-Viewer-<version>-win-x64.exe) and SHA256SUMS to a new temp folder, checks the
# installer's SHA-256 against SHA256SUMS and against GitHub's asset digest where there is one, and
# runs the installer silently for the current user (/S /currentuser) only when every check passes.
# The temp folder is removed whatever happens. Any failure stops with an error and runs nothing.
#
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII and 5.1-only syntax, and keep
# every setting inside functions: `iex` runs the file in the caller's own scope.

# A semver 2.0.0 version's parts (Core: three numbers, Pre: the pre-release identifiers), or $null
# when the text isn't one. Build metadata is dropped. Mirrors parseVersion in the viewer's
# scripts/release-channel.mjs.
function ConvertTo-ShipwritVersion {
    param([string]$Text)
    $numeric = '0|[1-9]\d*'
    $identifier = "(?:$numeric|\d*[a-zA-Z-][0-9a-zA-Z-]*)"
    $pattern = "^($numeric)\.($numeric)\.($numeric)(?:-($identifier(?:\.$identifier)*))?(?:\+[0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*)?$"
    if ($Text -cnotmatch $pattern) { return $null }
    $pre = @()
    if ($Matches[4]) { $pre = @($Matches[4].Split('.')) }
    return New-Object PSObject -Property @{
        Core = @([decimal]$Matches[1], [decimal]$Matches[2], [decimal]$Matches[3])
        Pre  = $pre
    }
}

# Semver precedence: negative when A < B, 0 when equal, positive when A > B. Both must be versions.
# Mirrors compareVersions in the viewer's scripts/release-channel.mjs.
function Compare-ShipwritVersion {
    param([string]$A, [string]$B)
    $left = ConvertTo-ShipwritVersion $A
    $right = ConvertTo-ShipwritVersion $B
    if ($null -eq $left) { throw "'$A' isn't a semver version" }
    if ($null -eq $right) { throw "'$B' isn't a semver version" }
    for ($i = 0; $i -lt 3; $i++) {
        if ($left.Core[$i] -ne $right.Core[$i]) { return [Math]::Sign($left.Core[$i] - $right.Core[$i]) }
    }
    # A release outranks its pre-releases.
    if ($left.Pre.Count -eq 0 -or $right.Pre.Count -eq 0) { return [Math]::Sign($right.Pre.Count - $left.Pre.Count) }
    $count = [Math]::Min($left.Pre.Count, $right.Pre.Count)
    for ($i = 0; $i -lt $count; $i++) {
        $x = $left.Pre[$i]
        $y = $right.Pre[$i]
        if ($x -ceq $y) { continue }
        $xNum = $x -match '^\d+$'
        $yNum = $y -match '^\d+$'
        if ($xNum -and $yNum) { return [Math]::Sign([decimal]$x - [decimal]$y) }
        # A numeric identifier ranks below an alphanumeric one; two alphanumerics compare in ASCII order.
        if ($xNum -ne $yNum) { if ($xNum) { return -1 } else { return 1 } }
        return [Math]::Sign([string]::CompareOrdinal($x, $y))
    }
    return [Math]::Sign($left.Pre.Count - $right.Pre.Count)
}

# The HTTP status code of a failed Invoke-RestMethod / Invoke-WebRequest call, or 0. On 5.1 the
# exception carries an HttpWebResponse, on 7 an HttpResponseMessage; both have StatusCode.
function Get-ShipwritHttpStatus {
    param($ErrorRecord)
    $exception = $ErrorRecord.Exception
    if ($null -ne $exception -and $null -ne $exception.Response -and $null -ne $exception.Response.StatusCode) {
        return [int]$exception.Response.StatusCode
    }
    return 0
}

# The releases of shipwrit/releases from the GitHub API, newest 100 by creation. Stops with a clear
# message on rate limiting.
function Get-ShipwritReleases {
    param([string]$ApiBase)
    $uri = "$ApiBase/releases?per_page=100"
    try {
        $response = Invoke-RestMethod -Uri $uri -UseBasicParsing -UserAgent 'shipwrit-install' -Headers @{
            'Accept'               = 'application/vnd.github+json'
            'X-GitHub-Api-Version' = '2022-11-28'
        }
    } catch {
        $status = Get-ShipwritHttpStatus $_
        if ($status -eq 403 -or $status -eq 429) {
            throw "GitHub refused the request for the release list (HTTP $status), most likely because of its rate limit: 60 unauthenticated API calls an hour per IP address. Wait up to an hour and try again."
        }
        if ($status -ne 0) { throw "Couldn't list the releases at $uri (HTTP $status): $($_.Exception.Message)" }
        throw "Couldn't list the releases at ${uri}: $($_.Exception.Message)"
    }
    # 5.1 emits a top-level JSON array as one object; assign first, then enumerate.
    $releases = @()
    foreach ($release in $response) { $releases += $release }
    return , $releases
}

# The release to install, or $null: the highest semver among the non-draft releases whose tag is
# v<version>, pre-releases included for 'beta' and left out for 'stable'.
function Select-ShipwritRelease {
    param([object[]]$Releases, [string]$Channel)
    $best = $null
    $bestVersion = $null
    foreach ($release in $Releases) {
        if ($null -eq $release -or $release.draft -eq $true) { continue }
        if ($Channel -eq 'stable' -and $release.prerelease -eq $true) { continue }
        $tag = [string]$release.tag_name
        if (-not $tag.StartsWith('v')) { continue }
        $version = $tag.Substring(1)
        if ($null -eq (ConvertTo-ShipwritVersion $version)) { continue }
        if ($null -eq $best -or (Compare-ShipwritVersion $version $bestVersion) -gt 0) {
            $best = $release
            $bestVersion = $version
        }
    }
    return $best
}

# Downloads one release asset to Path. Progress is off for the call (5.1's progress bar slows
# downloads badly); it's a function-scope setting, so the caller's is untouched.
function Save-ShipwritAsset {
    param([string]$Url, [string]$Path)
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing -UserAgent 'shipwrit-install'
    } catch {
        $status = Get-ShipwritHttpStatus $_
        if ($status -ne 0) { throw "Couldn't download $Url (HTTP $status): $($_.Exception.Message)" }
        throw "Couldn't download ${Url}: $($_.Exception.Message)"
    }
}

# The lowercase SHA-256 listed for Name in a SHA256SUMS file ("<64 hex><two spaces><name>" lines,
# LF or CRLF). Throws when the name has no line, or more than one.
function Get-ShipwritListedHash {
    param([string]$SumsPath, [string]$Name)
    $found = @()
    foreach ($line in [IO.File]::ReadAllText($SumsPath).Split("`n")) {
        $line = $line.TrimEnd("`r")
        if ($line -cmatch '^([0-9a-fA-F]{64})  (.+)$' -and $Matches[2] -ceq $Name) { $found += $Matches[1].ToLowerInvariant() }
    }
    if ($found.Count -eq 0) { throw "SHA256SUMS has no line for $Name, so the download can't be checked. Nothing was installed." }
    if ($found.Count -gt 1) { throw "SHA256SUMS lists $Name more than once, so the download can't be checked. Nothing was installed." }
    return $found[0]
}

# Checks a downloaded file against its API asset's digest ("sha256:<hex>") when GitHub gives one.
function Test-ShipwritAssetDigest {
    param($Asset, [string]$Hash)
    $property = $Asset.PSObject.Properties['digest']
    if ($null -eq $property -or [string]::IsNullOrEmpty([string]$property.Value)) { return }
    $digest = [string]$property.Value
    if ($digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { return }
    if ($Matches[1] -ine $Hash) {
        throw "$($Asset.name) doesn't match GitHub's digest for it (expected $($Matches[1].ToLowerInvariant()), got $Hash). The download may have been tampered with; nothing was installed."
    }
}

# Whether this session can ask a question and get an answer typed in. False when PowerShell was
# started with -NonInteractive (or an abbreviation of it), when stdin is redirected in a console
# host, when the process isn't interactive, or when the check itself fails. `irm | iex` in a
# console window is interactive: the pipe is inside PowerShell, not on stdin.
function Test-ShipwritInteractive {
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        foreach ($arg in [Environment]::GetCommandLineArgs()) {
            if ($arg -match '^[-/]noni') { return $false }
        }
        if ($Host.Name -eq 'ConsoleHost' -and [Console]::IsInputRedirected) { return $false }
        return $true
    } catch {
        return $false
    }
}

# The answer typed to the beta terms question.
function Read-ShipwritTermsAnswer {
    return Read-Host 'Do you accept the Shipwrit Viewer beta terms? [y/N]'
}

# Names the beta terms and the privacy notice, then returns only once the terms are accepted:
# by -AcceptTerms, by $env:SHIPWRIT_ACCEPT_TERMS = '1', or by a yes to the question when the
# session can ask one. Anything else throws, before anything is downloaded.
function Confirm-ShipwritTerms {
    param([switch]$AcceptTerms)
    $termsUrl = 'https://github.com/shipwrit/releases/blob/main/TERMS.md'
    $privacyUrl = 'https://github.com/shipwrit/releases/blob/main/PRIVACY.md'
    Write-Host 'Shipwrit Viewer is used under the Shipwrit Viewer beta terms:'
    Write-Host "  $termsUrl"
    Write-Host 'What it sends and what a Shipwrit server keeps is in the beta privacy notice:'
    Write-Host "  $privacyUrl"
    if ($AcceptTerms) {
        Write-Host 'Beta terms accepted (-AcceptTerms).'
        return
    }
    if ($env:SHIPWRIT_ACCEPT_TERMS -eq '1') {
        Write-Host 'Beta terms accepted (SHIPWRIT_ACCEPT_TERMS=1).'
        return
    }
    if (-not (Test-ShipwritInteractive)) {
        throw ("This PowerShell session can't ask whether you accept the Shipwrit Viewer beta terms ($termsUrl), so nothing was downloaded or installed. " +
            "To accept them, set SHIPWRIT_ACCEPT_TERMS=1 before the install command (" + '$env:SHIPWRIT_ACCEPT_TERMS = ''1''' + "), or run Install-ShipwritViewer -AcceptTerms.")
    }
    $answer = Read-ShipwritTermsAnswer
    if ([string]$answer -match '^\s*(y|yes)\s*$') { return }
    throw "You didn't accept the Shipwrit Viewer beta terms, so nothing was downloaded or installed."
}

# Installs Shipwrit Viewer. -Channel beta (the default) takes the newest release, betas included;
# -Channel stable the newest stable one. Without -Channel, $env:SHIPWRIT_CHANNEL decides. Nothing is
# downloaded until the beta terms are accepted (see Confirm-ShipwritTerms).
function Install-ShipwritViewer {
    param(
        [string]$Channel,
        [switch]$AcceptTerms,
        [string]$ApiBase = 'https://api.github.com/repos/shipwrit/releases',
        [string]$TempRoot = [IO.Path]::GetTempPath()
    )
    $ErrorActionPreference = 'Stop'
    if ([string]::IsNullOrEmpty($Channel)) { $Channel = $env:SHIPWRIT_CHANNEL }
    if ([string]::IsNullOrEmpty($Channel)) { $Channel = 'beta' }
    $Channel = $Channel.ToLowerInvariant()
    if ($Channel -ne 'beta' -and $Channel -ne 'stable') {
        throw "Unknown channel '$Channel': use beta (the newest release, betas included) or stable."
    }

    Confirm-ShipwritTerms -AcceptTerms:$AcceptTerms

    # 5.1 may still default to TLS 1.0/1.1, which GitHub refuses; add 1.2 to what's enabled.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $releases = Get-ShipwritReleases -ApiBase $ApiBase
    $release = Select-ShipwritRelease -Releases $releases -Channel $Channel
    if ($null -eq $release) {
        if ($Channel -eq 'stable') {
            throw "There is no stable release of Shipwrit Viewer yet. Install the newest beta instead: remove SHIPWRIT_CHANNEL (Remove-Item Env:SHIPWRIT_CHANNEL) and run the install command again."
        }
        throw "There is no release of Shipwrit Viewer yet."
    }
    $version = ([string]$release.tag_name).Substring(1)
    $installerName = "Shipwrit-Viewer-$version-win-x64.exe"
    $installerAsset = $null
    $sumsAsset = $null
    foreach ($asset in @($release.assets)) {
        if ($null -eq $asset) { continue }
        if ($asset.name -ceq $installerName) { $installerAsset = $asset }
        if ($asset.name -ceq 'SHA256SUMS') { $sumsAsset = $asset }
    }
    if ($null -eq $installerAsset) { throw "Release $($release.tag_name) has no $installerName. Nothing was installed." }
    if ($null -eq $sumsAsset) { throw "Release $($release.tag_name) has no SHA256SUMS, so the installer can't be checked. Nothing was installed." }

    $kind = 'stable release'
    if ($release.prerelease -eq $true) { $kind = 'beta (a pre-release)' }
    Write-Host "Installing Shipwrit Viewer $version, $kind."

    $temp = Join-Path $TempRoot ('shipwrit-viewer-' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $temp | Out-Null
        $installerPath = Join-Path $temp $installerName
        $sumsPath = Join-Path $temp 'SHA256SUMS'
        Save-ShipwritAsset -Url $installerAsset.browser_download_url -Path $installerPath
        Save-ShipwritAsset -Url $sumsAsset.browser_download_url -Path $sumsPath

        $sumsHash = (Get-FileHash -LiteralPath $sumsPath -Algorithm SHA256).Hash.ToLowerInvariant()
        Test-ShipwritAssetDigest -Asset $sumsAsset -Hash $sumsHash
        $hash = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash.ToLowerInvariant()
        Test-ShipwritAssetDigest -Asset $installerAsset -Hash $hash
        $listed = Get-ShipwritListedHash -SumsPath $sumsPath -Name $installerName
        if ($listed -ine $hash) {
            throw "$installerName doesn't match SHA256SUMS (expected $listed, got $hash). The download may be corrupt or tampered with; nothing was installed."
        }
        Write-Host "SHA-256 checked: $hash"

        $signature = Get-AuthenticodeSignature -FilePath $installerPath
        if ($signature.Status -ne 'Valid') {
            Write-Host "This is an unsigned beta build of Shipwrit Viewer (signature status: $($signature.Status))."
            Write-Host "  Microsoft Defender SmartScreen may warn about it: choose 'More info', then 'Run anyway'."
            Write-Host "  Smart App Control (Windows 11) blocks unsigned apps; it must be off to run this installer."
        }
        if ($release.prerelease -eq $true) {
            Write-Host "Shipwrit Viewer $version is a beta: expect rough edges."
        }

        Write-Host "Running the installer for the current user..."
        try {
            $process = Start-Process -FilePath $installerPath -ArgumentList '/S', '/currentuser' -Wait -PassThru
        } catch {
            throw "Windows didn't run the installer: $($_.Exception.Message) If Smart App Control is on, it blocks unsigned apps; it must be off to install this build."
        }
        if ($process.ExitCode -ne 0) {
            throw "The installer exited with code $($process.ExitCode); Shipwrit Viewer may not be installed."
        }
        Write-Host "Shipwrit Viewer $version is installed. Start it from the Start menu."
    } finally {
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Install-ShipwritViewer
