# Claude Code with several accounts

`install-claude-accounts.sh` sets up [Claude Code](https://claude.com/claude-code) so that you can use several Claude accounts on one Linux machine, for example a work account and a personal one.

- Each account has its own command, such as `claude-office` or a short name you pick, like `co`.
- Plain `claude` starts your default account.
- Each account keeps its own login, history, MCP servers, plugins and trusted folders.
- Skills, `CLAUDE.md`, `settings.json`, commands and agents can be shared by every account or kept separate.
- `claude-usage` shows the usage limits of all accounts at once.

The installer is safe to run again at any time: that is how you add an account, rename a command or change a choice. It never deletes your files. Anything it has to replace is moved to a backup folder.

## Requirements

- Linux with `bash`. Your shell can be zsh or bash.
- `curl`, `git`, `jq`, `unzip` and `watch`. If any are missing, the installer installs them with `sudo apt-get`, so on Debian or Ubuntu it asks for your password. On other distributions, install them yourself first.
- Claude Code. If it is not installed, the installer installs it with the official script (`curl -fsSL https://claude.ai/install.sh | bash`).
- A Claude account for each entry, so that you can sign in.

## Setup, step by step

### 1. Close Claude Code

Quit every Claude Code session, in every terminal and editor. The installer refuses to run while Claude Code is running, because it may move its config folder.

### 2. Run the installer

From this folder:

```bash
bash install-claude-accounts.sh
```

It checks your tools and Claude Code, then asks five questions. Each question shows a default in brackets; press Enter to keep it.

### 3. Answer the questions

**Account names**, separated by spaces, for example `office personal`. Use lowercase letters, numbers and dashes. `shared` and `backup` are reserved. Each name becomes a folder, `~/.claude-<name>`.

**Default account.** This is the account that plain `claude` starts.

**Commands.** You choose the command that starts each account. The default is `claude-<name>`, but you can type anything shorter or easier to remember:

```
==> Commands
    Each account gets its own command that starts Claude Code with it.
    Plain 'claude' always starts the default account (office).
  Command for 'office' [claude-office]: co
  Command for 'personal' [claude-personal]: cp-me
```

A command name may use letters, numbers, `-` and `_`, and must start with a letter. The installer stops with a message if the name:

- is already a command or shell builtin on your system, such as `cd` or `ls`
- is one of this setup's own commands: `claude`, `ca`, `claude-usage`, `claude-accounts`, `add-skill`, `remove-skill`, `skills-list` or `skills-sync`
- is given to two accounts

**Skills mode.**

| Mode | What it means |
|---|---|
| 1) shared | One skills folder used by every account |
| 2) separate | Each account has its own skills |
| 3) both (default) | Shared skills for every account, plus extra skills for each account |

**Share other settings?** Answer `y` to make `CLAUDE.md`, `settings.json`, `commands` and `agents` shared by all accounts. Answer `n` to give each account its own copy.

### 4. If you already used Claude Code

If you have an existing `~/.claude` folder, the installer asks which account it belongs to. That folder, and `~/.claude.json`, become that account's folder, so its login and history stay with it.

In `shared` or `both` mode, its skills move to the shared folder, so every account gets them. If settings are shared, its `CLAUDE.md`, `settings.json`, commands and agents become the shared copies.

### 5. Log in to each account

For every account that is not logged in yet, the installer offers to log you in now:

1. Press Enter. Claude Code opens with that account's folder.
2. Sign in in your browser **with the matching account**.
3. Type `/exit` to come back to the installer.

You can skip this and log in later by running the account's command.

### 6. Open a new terminal

The installer adds your commands to `~/.zshrc` and `~/.bashrc`. Open a new terminal, or run `source ~/.zshrc` (or `source ~/.bashrc`), and check the setup:

```bash
claude-accounts
```

## Everyday use

| Command | What it does |
|---|---|
| `claude` | Starts Claude Code with the default account |
| `claude-office`, or the name you chose | Starts Claude Code with that account. Extra arguments are passed on, e.g. `co --continue` |
| `ca` | Shows a menu of accounts. Enter picks the default |
| `ca <account>` | Starts that account by its account name |
| `claude-accounts` | Lists the accounts, their commands and whether each is logged in |
| `claude-usage` | Shows the usage limits of every account |
| `claude-usage --short` | One line, e.g. `office 34% · personal 12%` |
| `claude-usage --watch [seconds]` | Refreshes every 60 seconds, or the interval you give |

`claude-usage` uses the same internal endpoint as Claude Code's `/usage` screen. That endpoint is not documented and may change. If an account's login token has expired, open that account once to renew it.

## Managing skills

A skill can be a folder, a `.zip` file or a `.skill` file. Restart running Claude Code sessions after a change.

```bash
add-skill ./my-skill              # for every account
add-skill ./my-skill.zip office   # for one account
remove-skill my-skill             # from every account
remove-skill my-skill office      # from one account
skills-list                       # shared skills and each account's own
skills-sync                       # relink shared skills ("both" mode)
```

How the mode affects these commands:

- **shared:** every skill belongs to all accounts. `add-skill … office` still installs for everyone, and says so. `remove-skill <name> office` is refused: remove the skill with `remove-skill <name> all`.
- **separate:** `add-skill` without an account copies the skill into every account. You can remove it from any one account.
- **both:** `add-skill` without an account adds a shared skill, which every account sees through a link. `add-skill … office` adds a skill for that account only. You can remove an account's own skill from that account. A shared skill can only be removed from all accounts at once, so `remove-skill <name> office` on a shared skill is refused with the right command to use.

## Changing the setup later

Run the installer again. Your previous answers are the defaults, so press Enter for everything you want to keep.

- **Add an account:** add its name to the list. Then log in when asked.
- **Rename a command:** type the new name at its question. The old command disappears in new terminals.
- **Change the default account:** pick another one.
- **Switch skills mode:**
  - shared to separate, or both to separate: each account gets real copies of the skills it had.
  - Separate or both to shared: if an account has skills of its own, the installer lists them and asks whether to share them with every account. Answer `n` to keep them only in the backup folder.
- **Stop sharing settings:** each account gets its own copy of the shared files.

To rerun without questions, keeping every previous answer:

```bash
bash install-claude-accounts.sh -y
```

Removing a name from the account list does not delete its folder.

## Moving to another machine

Pack the shared folder on the old machine:

```bash
tar czf claude-shared.tar.gz -C ~ .claude-shared
```

On the new machine, copy the archive over and run:

```bash
bash install-claude-accounts.sh --restore claude-shared.tar.gz
```

The archive's files are merged into `~/.claude-shared` without overwriting anything already there. Logins are not in the archive: log in to each account again.

## What goes where

| Path | Contents |
|---|---|
| `~/.claude-<account>/` | One folder per account: login, history, MCP servers, plugins, trusted folders |
| `~/.claude-shared/` | Everything shared by all accounts: skills, `CLAUDE.md`, `settings.json`, commands, agents |
| `~/.config/claude-accounts/config` | Your answers. The next run uses them as defaults |
| `~/.config/claude-accounts/shell.sh` | The generated commands. Do not edit it: run the installer again |
| `~/.local/bin/claude-usage` | The usage script |
| `~/.claude-backup-<date-time>/` | Anything the installer replaced |
| `~/.zshrc.bak-<date-time>`, `~/.bashrc.bak-<date-time>` | Your rc files as they were before each run |

Shared items appear inside each account folder as symbolic links into `~/.claude-shared`. Editing one changes it for every account.

Each command sets `CLAUDE_CONFIG_DIR` to the account's folder before starting Claude Code. That is Claude Code's own setting for which config folder to use.

## Troubleshooting

- **"Claude Code is running."** Close every Claude Code session, including those inside editors, and run the installer again.
- **"Your claude program is inside a config folder."** Claude Code was installed inside `~/.claude`, which the installer would move. Reinstall it with `curl -fsSL https://claude.ai/install.sh | bash`, then run the installer again.
- **A command is not found after setup.** Open a new terminal, or `source ~/.zshrc`.
- **The installer rejects a command name.** Choose another one; see the rules under [Answer the questions](#3-answer-the-questions).
- **`claude-usage` says the login token expired.** Start that account once; Claude Code renews the token.

## Uninstalling

The installer has no uninstall option. To remove the setup by hand:

1. Delete the block between `# >>> claude-accounts >>>` and `# <<< claude-accounts <<<` in `~/.zshrc` and `~/.bashrc`.
2. Delete `~/.config/claude-accounts` and `~/.local/bin/claude-usage`.
3. Keep or delete the account folders `~/.claude-<account>` and `~/.claude-shared`. They hold your logins, history and skills.

To go back to a single account, you could move one account's folder back to `~/.claude`. The shared items inside it are links, so first replace each link with a copy of what it points to.
