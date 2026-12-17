# Shipwrit Viewer for Windows

> **Unsigned beta.** Shipwrit Viewer for Windows is in beta, and its builds aren't code-signed yet.
> Windows treats it as an app from an unknown publisher: see
> [SmartScreen and Smart App Control](#smartscreen-and-smart-app-control) before you install.

Shipwrit Viewer finds Shipwrit ledgers across your projects and renders them, and the view
updates live as their files change. This repository holds only what you need to install it:

- the Windows x64 builds, on [Releases](https://github.com/shipwrit/releases/releases);
- `install.ps1`, the PowerShell install script;
- the Scoop bucket (`bucket/shipwrit-viewer.json`).

Shipwrit Viewer, and the ledger plugin bundled with it, are used under the
[Shipwrit Viewer beta terms](TERMS.md). The installer shows them when you run it yourself, and the
PowerShell install asks you to accept them before it downloads anything. Scoop (which installs the
zip) only mentions them in its install notes, so read them here before you install with Scoop. A
copy is also in the app's `resources\legal` folder.

<!-- TERMS.md must stay byte-identical to resources/BETA-TERMS.txt in shipwrit/viewer. Change both together. -->

What the Viewer sends, what a Shipwrit server stores and what stays on your computer are in the
[beta privacy notice](PRIVACY.md).

This repository's own files (`install.ps1`, the bucket, the scripts and tests, this README) are
under the [MIT licence](LICENSE). That doesn't cover `TERMS.md` or `PRIVACY.md`, or Shipwrit Viewer
and its builds on Releases, which are under the beta terms.

The Viewer's source is private and isn't here. The "Source code" archives GitHub attaches to each
release hold this repository's files (this README, `install.ps1`, the bucket), not the Viewer's.

Every release has these assets, where `<version>` is the release's version without the `v`
(such as `0.2.0-beta.1`):

| Asset | What it is |
|---|---|
| `Shipwrit-Viewer-<version>-win-x64.exe` | The installer |
| `Shipwrit-Viewer-<version>-win-x64.zip` | The portable build, which Scoop installs |
| `SHA256SUMS` | SHA-256 of the installer and the zip |
| `Shipwrit-Viewer-<version>-win-x64.exe.sigstore.json` | The installer's cosign bundle |
| `Shipwrit-Viewer-<version>-win-x64.zip.sigstore.json` | The zip's cosign bundle |

A beta (`v<x.y.z>-beta.<n>`) is published as a pre-release; a stable release (`v<x.y.z>`) will be
code-signed. A published release is never replaced: a fix ships as a new version.

## Install with PowerShell

In Windows PowerShell 5.1 or PowerShell 7, no admin rights needed:

```powershell
irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
```

Before it downloads anything, the script links the [beta terms](TERMS.md) and the
[privacy notice](PRIVACY.md) and asks:

```text
Do you accept the Shipwrit Viewer beta terms? [y/N]:
```

Type `y` to go on. Anything else stops it with nothing downloaded or installed.

Where nothing can answer the question (a script, a scheduled task, `powershell -NonInteractive`),
the script doesn't ask: it stops, unless you accept the terms up front. Set `SHIPWRIT_ACCEPT_TERMS`
to `1` in the same command:

```powershell
$env:SHIPWRIT_ACCEPT_TERMS = '1'; irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
```

What the script does:

1. Shows the terms and the privacy notice and checks you accept the terms, as above.
2. Lists this repository's releases from the GitHub API and picks the highest version among them,
   betas included. (The API allows 60 unauthenticated calls an hour per IP address; past that the
   script says so and stops.)
3. Downloads that release's installer and `SHA256SUMS` to a new temporary folder.
4. Checks the installer's SHA-256 against `SHA256SUMS`, and the installer and `SHA256SUMS` against
   GitHub's own digest for each asset where GitHub gives one. Any mismatch stops it before anything
   runs.
5. Runs the installer silently for the current user only (`/S /currentuser`), so it needs no admin
   rights. Shipwrit Viewer is then in the Start menu.

It removes the temporary folder whatever happens, and any failure stops it with an error without
installing anything. It doesn't check the cosign signature: see [Check a download](#check-a-download)
to do that yourself.

For the newest **stable** release only, set `SHIPWRIT_CHANNEL` first, in the same window:

```powershell
$env:SHIPWRIT_CHANNEL = 'stable'; irm https://raw.githubusercontent.com/shipwrit/releases/main/install.ps1 | iex
```

There is no stable release yet, so for now this stops with a message saying so. The variable stays
set in that window; `Remove-Item Env:SHIPWRIT_CHANNEL` clears it, as
`Remove-Item Env:SHIPWRIT_ACCEPT_TERMS` clears the other. Once the script has run in a window, its
function is defined there too, so `Install-ShipwritViewer -Channel stable` (or `-Channel beta`)
works in that same window, and `-AcceptTerms` accepts the terms without the question:

```powershell
Install-ShipwritViewer -AcceptTerms
```

To update, click **Update and restart** when the Viewer says a newer version is out. It downloads
the installer, checks it against `SHA256SUMS` and GitHub's digest as `install.ps1` does, then runs
it: the installer shows its progress, asks nothing, and reopens the Viewer. Running Claude sessions
end when the Viewer closes, so it asks first if any are open. Rerunning the install command also
updates it. A copy installed for all users, or an unzipped one, doesn't get the button: the Viewer
shows the command to run instead. The button comes with 0.2.0-beta.4, so a copy older than that
needs the command once more.

## Install with Scoop

With [Scoop](https://scoop.sh) installed:

```powershell
scoop bucket add shipwrit https://github.com/shipwrit/releases
scoop install shipwrit-viewer
```

Scoop installs the portable build (the zip), checks it against the SHA-256 in the bucket's
manifest, and adds a Start menu shortcut, Shipwrit Viewer. The bucket follows the same release
`install.ps1` picks, betas included, and is refreshed every six hours, so a new release can take
that long to reach it.

Using Shipwrit Viewer means accepting the [beta terms](TERMS.md). Scoop doesn't ask; it prints that
in its install notes, with the terms' URL.

To update:

```powershell
scoop update shipwrit-viewer
```

The Viewer doesn't update a Scoop install itself: it shows this command when a newer version is
out. The Scoop install and an install made with `install.ps1` or the installer are separate
copies, each updated its own way: rerunning `install.ps1` updates the installed copy, not Scoop's.
Both use the same settings, in `%APPDATA%`, which `scoop uninstall` leaves in place.

## Download it yourself

Download the installer (or the zip) from [Releases](https://github.com/shipwrit/releases/releases).
Betas are marked "Pre-release". Before you run it, you can [check the download](#check-a-download).

## SmartScreen and Smart App Control

Beta builds aren't code-signed, so:

- **SmartScreen.** Microsoft Defender SmartScreen may stop an installer downloaded in a browser with
  "Windows protected your PC". Choose **More info**, then **Run anyway**. SmartScreen builds
  reputation per file, so each new version can show the warning again. Downloads made by
  PowerShell (`install.ps1`) or Scoop usually don't get it.
- **Smart App Control** (Windows 11) blocks unsigned apps however they were downloaded, and has no
  per-app exception. If it is on, the installer and the app won't run; the only way past it is to
  turn Smart App Control off (Windows Security > App & browser control > Smart App Control
  settings). Recent Windows updates let you turn it back on later without reinstalling Windows.
- Windows shows the publisher as **Unknown publisher**.
- Antivirus software may flag an unsigned build by mistake.
- A work or school PC may be managed to block unsigned apps altogether; ask your administrator.

## Check a download

Run these in PowerShell in the folder you downloaded to. Set the version and the file first:

```powershell
$version = '0.2.0-beta.1'
$file = "Shipwrit-Viewer-$version-win-x64.exe"   # or the .zip
```

**SHA-256.** Download `SHA256SUMS` from the same release, then compare:

```powershell
$listed = (Get-Content SHA256SUMS | Where-Object { $_ -like "*  $file" }) -split '  ' | Select-Object -First 1
$listed -eq (Get-FileHash $file -Algorithm SHA256).Hash
```

`True` means the file matches the release's checksum.

**Provenance (cosign).** Each installer and zip is signed with [cosign](https://docs.sigstore.dev/cosign/system_config/installation/)
by the Viewer's release workflow, keyless, through its GitHub Actions identity, and the signature
is in Sigstore's public Rekor log. Download the file's `.sigstore.json` bundle from the same
release, then:

```powershell
cosign verify-blob $file `
  --bundle "$file.sigstore.json" `
  --certificate-identity "https://github.com/shipwrit/viewer/.github/workflows/release.yml@refs/tags/v$version" `
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

`Verified OK` means the file was built and signed by the `shipwrit/viewer` release workflow for tag
`v$version`. To accept the workflow at any release tag rather than one version, use
`--certificate-identity-regexp` instead:

```powershell
cosign verify-blob $file `
  --bundle "$file.sigstore.json" `
  --certificate-identity-regexp '^https://github\.com/shipwrit/viewer/\.github/workflows/release\.yml@refs/tags/v' `
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```
