# Shipwrit Viewer beta privacy notice

Effective [TO CONFIRM: effective date].

This notice covers the Shipwrit Viewer for Windows beta and the ledger plugin bundled with it. It
says what leaves your computer, what we store and what stays on your machine. It isn't a full
privacy policy for the hosted Team service.

## Who we are

Shipwrit LLC makes Shipwrit Viewer. Questions, and requests to see or delete your data, go to
<hello@shipwrit.com>.

## What the Viewer doesn't collect

The Viewer has no analytics, telemetry, crash reporting or advertising code, and it doesn't phone
home with how you use it. Its fonts and code are bundled with the app, so it loads none of its own
from a font service or CDN when it runs (images in your ledgers are another matter: see below). It
doesn't update itself: it tells you a newer version exists, and you install it yourself.

Ledgers on your computer stay there unless you publish them to a Shipwrit server (below). In
Offline mode, the default, the Viewer doesn't sync with or read from a Shipwrit server.

## What leaves your computer

**The update check.** The installed app asks GitHub's API for the list of releases in
[shipwrit/releases](https://github.com/shipwrit/releases) when it starts and then once a day, in
Offline mode too. The request carries no account details; its `User-Agent` header is
`shipwrit-viewer/<version>`. GitHub sees your IP address and that version, under
[GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).
There is no setting to turn it off yet.

**Signing in to Shipwrit.** Signing in contacts the Shipwrit server (by default
`https://staging.shipwrit.com`, or a server you added yourself). The Viewer sends the name
"Shipwrit Viewer on _your computer's name_", which the server shows on the approval page and keeps
as the name of the sign-in token it issues (valid for 90 days). You then sign in in your browser
through the server's sign-in provider (see Third parties). The browser sign-in sets a session
cookie on the server's site.

**Team mode.** While you're in Team mode the Viewer reads your account, your workspaces and their
ledgers from the server, and keeps a connection open to be told about changes.

**Publishing and syncing a ledger.** Nothing is published unless you choose to. When you publish a
ledger, or sync one you published, the Viewer sends the server:

- every `.md` and `.json` file in the ledger's folder (not files whose names start with a dot, and
  not subfolders), in full;
- the ledger's name and state (live, backlog or archive);
- the project's folder name, and the project's git `origin` remote as `host/owner/repo` (plus the
  path within the repository), so a private repository's name is sent too;
- your sign-in token.

The ledger plugin's own `ledger-sync.sh` sends the same things when you publish or sync from Claude
Code.

**Images and links in ledgers.** A ledger's Markdown can include images from the web; when the
Viewer shows that ledger it loads them, so the site hosting an image sees your IP address. Links you
click in the Viewer open in your default browser.

## Claude sessions

Sessions the Viewer starts run the `claude` command-line tool already installed on your computer,
under your own Claude account. What Claude Code sends to Anthropic, including the prompt the Viewer
starts it with (such as `/ledger:ledger --resume <name>`), is covered by Anthropic's terms and
privacy policy, not this notice. The Viewer itself sends Anthropic nothing.

## What the Shipwrit server stores

If you sign in, the server stores:

- **Your account:** a login name and email address from the sign-in provider (the email only when
  the provider gives one; an address it hasn't verified is kept only with that browser session),
  the provider's id for your account, and when you joined.
- **Sign-ins:** sign-in tokens with their names (including your computer's name, above) and when
  they were last used, and browser sessions. Only a hash of each token and session secret is
  stored, never the token itself.
- **Organisations:** your tenants, workspaces, memberships and roles, and the email address of
  anyone you invite by email.
- **Published ledgers:** each ledger's current files, and every earlier version of them (the file
  contents of each push that changed them), with who pushed each version and when, and the project
  names and git remotes above.
- **An audit log** of security-related actions, such as approving a sign-in or deleting a ledger.

The server's code doesn't record IP addresses; the hosting provider's infrastructure sees them.

[TO CONFIRM: retention periods for accounts, sign-in records, ledgers and their history, and logs.]

## Deleting your data

- **A ledger.** Deleting a published ledger hides it, but its files and history stay on the server
  until a workspace admin purges it, which removes the ledger and every earlier version.
- **A tenant.** A tenant's owner can delete it. It is frozen for a grace period (14 days by default)
  so members can download their ledgers, then everything in it is purged. A short record of the
  deleted tenant (its name, short name, plan, who asked and when) is kept.
- **Your account.** There is no way to delete your account yourself yet; deleting a tenant doesn't
  delete your login. Email <hello@shipwrit.com> to ask. [TO CONFIRM: how account deletion requests
  are handled, and how long they take.]

## What stays on your computer

- **Settings:** `%APPDATA%\scribe.ai.viewer` holds `settings.json` (the folders you scan, your
  servers and the current mode), a cache of tenant and workspace names, the last folder you picked,
  the update check's dismissed version, the list of Claude sessions started from the app (their
  folders, ledgers and session ids, not their output), logs, and Electron's own browser storage.
  Its `launch` folder can hold the script that opened a Claude session in Windows Terminal, with
  that session's prompt; the script deletes itself when it runs.
- **Sign-ins:** `%USERPROFILE%\.shipwrit\credentials` holds a file per sign-in with the server,
  tenant, user name, expiry and the token itself, in plain text. The ledger plugin uses the same
  files. Anyone who can read your user folder can use the token, so sign out (or revoke the token on
  the server) on a shared computer.
- **Sync state:** `%USERPROFILE%\.shipwrit\sync`, and a `.shipwrit-binding` file in each published
  ledger's folder, record where each ledger is published and the last version synced.

Uninstalling the Viewer leaves these in place; delete the folders to remove them.

## Third parties

- **GitHub** serves the update check, these downloads and `install.ps1`, and may be a sign-in
  provider.
- **Microsoft Azure** hosts the Shipwrit server and its PostgreSQL database
  [TO CONFIRM: Azure region].
- **The sign-in provider:** Auth0 or GitHub [TO CONFIRM: which provider(s) the hosted service
  uses]. It receives what you give it when you sign in, and passes the server your login name and
  email address.
- **Email:** invitation and tenant deletion emails are sent through an SMTP provider (Resend by
  default) [TO CONFIRM: email provider].
- **Anthropic,** for Claude sessions, as above; you deal with Anthropic directly.

[TO CONFIRM: We don't sell your data or share it with anyone else, except where the law requires
it.]

## Changes to this notice

We change this notice by updating this file in
[shipwrit/releases](https://github.com/shipwrit/releases); its history shows every change, and the
effective date above changes with it. [TO CONFIRM: how users are told about a change, such as a
note in the next Viewer release's notes.]
