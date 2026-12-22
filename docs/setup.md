# Install Cronos

Download your ZIP from the [README](../README.md). Check it against [SHA256SUMS](../downloads/SHA256SUMS), then extract it.

- **macOS 15 or later, Apple silicon** — Run `./install.command` in the extracted folder. The signed, notarized app installs in `~/Applications`.
- **Windows 10 or 11, x64** — Run `install.cmd` in the extracted folder. Requires .NET Framework 4.8. The unsigned app installs in your user Programs folder with a Start menu shortcut. Respect Windows security prompts.

Choose a provider and a profile name such as `work`. Use [Claude Code](https://code.claude.com/docs/en/setup) or [Codex CLI](https://developers.openai.com/codex/cli/) to sign in. Use Setup to add more profiles. Choose none for cloud unless you want AWS or Google Cloud. Billing opens in your browser, so check which account is active there. Inventory requires the appropriate CLI and permission to list machines. AWS covers the region you select.

Click **Sign in…** next to a profile on Mac. Your browser opens, and the provider’s CLI saves the login in that profile. Check the account shown in the browser first.

Already have separate profile directories? Link them to keep their login, settings and history. Cronos copies nothing out of them:

```sh
~/Applications/Cronos.app/Contents/MacOS/cronos-cli link claude work ~/.claude-work --launch claude-work
```

`--launch` is optional: the command you already use to start that profile. A linked Claude Code profile shows no usage until you set its status line command to `cronos-cli capture claude work` (with the full path), or add `--usage FILE` for a JSON file you keep updated: `{"fetched_at": UNIX_TIME, "windows": {"weekly": {"used": PERCENT, "resets_at": UNIX_TIME}}}`.

Click a profile to copy its command. Paste it in Terminal or PowerShell. On Windows, right-click for the login command. Claude usage comes from the [status line](https://code.claude.com/docs/en/statusline) during interactive sessions. Codex uses [App Server](https://developers.openai.com/codex/app-server/) during Refresh and after login or exit. A tilde marks readings older than ten minutes. A dash means a limit is unavailable. Use next recommends the Claude profile with the highest remaining percentage in its most constrained reported window.

## Continue a conversation in another profile

1. Click **Continue conversation** under Use next, or pick **Continue conversation here** from a Claude Code profile’s **⋯** menu (right-click the profile on Windows). Cronos copies a command.
2. Type `/exit` in your current chat and paste the command in the same terminal. On Windows, use PowerShell.
3. Claude Code opens the conversation in the new profile. If it belongs to another account, Claude Code asks first, unless you told it not to ask again. Choose **Copy to … and continue**, then **Continue**.

The other account then gets the conversation history, including files Claude read. The original stays in its profile. If both profiles use the same account, there is no copy: the chat goes on in its original file. Cronos picks the folder’s latest conversation among the profiles you added or linked, and lists the choices if you used several within an hour. An organization’s history rules may block the copy. This works between Claude Code profiles, not between Claude Code and Codex, and needs a current Claude Code.

The current downloads predate Continue, **Sign in…** and `link`. [Build from source](#build-from-source) to use them now.

## Privacy and upgrades

Cronos starts with empty profiles. It gives each CLI its own configuration directory. Each provider manages its own login. Local directories may hold credentials, session history and account data. Keep them private and out of bug reports.

- Mac profiles live under `~/Library/Application Support/Cronos/Profiles`.
- Windows profiles live under `%APPDATA%\Cronos\Profiles`.

To upgrade, quit Cronos and back up the old app. Replace the app in place on Mac or rerun the Windows installer. Keeping the installation path unchanged preserves the Claude status line command. Removing the app leaves profiles in place.

## Build from source

With Go 1.23+ and the native tools for your platform installed, run:

- Mac with Apple Command Line Tools — `./build.sh` then `Tests/e2e.sh`. Open `.build/portable/Cronos.app` directly for local testing. `./preview.sh` renders only demo data. The distribution installer verifies the publisher signature. A local build uses ad hoc signing unless you supply your own signing identity.
- Windows with PowerShell and .NET Framework — `./windows/build.ps1`. The Windows workflow installs the package and tests the native UI using synthetic profiles.

Provider marks from [Lobe Icons](https://github.com/lobehub/lobe-icons) are covered by the [included license](../Resources/Icons-LICENSE.txt). Product names and logos belong to their respective owners.
