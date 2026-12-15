#!/usr/bin/env bash
# install-claude-accounts.sh — Claude Code with several accounts, ready to use.
#
# Usage:
#   bash install-claude-accounts.sh                    ask questions, set everything up
#   bash install-claude-accounts.sh -y                 use defaults / previous answers, no questions
#   bash install-claude-accounts.sh --restore FILE     also bring back skills/settings from a
#                                                      claude-shared.tar.gz made on another machine
#
# Safe to run again at any time: to add an account, switch the skills mode,
# or repair the setup. Nothing is deleted; anything replaced goes to a backup folder.
#
# Layout:
#   ~/.claude-<account>/          one folder per account (login, history, MCP servers, plugins)
#   ~/.claude-shared/             things shared by all accounts (skills, CLAUDE.md, ...)
#   ~/.config/claude-accounts/    this installer's config + shell commands
#   ~/.local/bin/claude-usage     usage limits of all accounts

set -euo pipefail

# ------------------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------------------

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*"; }
die()  { warn "$*"; exit 1; }

YES=0
RESTORE=""
while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes)     YES=1 ;;
    --restore)    RESTORE="${2:-}"; shift ;;
    -h|--help)    sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            die "Unknown option: $1 (try --help)" ;;
  esac
  shift
done

ask() {  # ask <question> <default>
  local ans=""
  if [ "$YES" = 1 ] || [ ! -r /dev/tty ]; then echo "$2"; return; fi
  read -r -p "$1 [$2]: " ans </dev/tty || true
  echo "${ans:-$2}"
}

STAMP="$(date +%Y%m%d-%H%M%S)"
SHARED="$HOME/.claude-shared"
STATE="$HOME/.config/claude-accounts"
CONF="$STATE/config"
BIN="$HOME/.local/bin"
BACKUP="$HOME/.claude-backup-$STAMP"
CONFIG_ITEMS=(CLAUDE.md settings.json commands agents)

backup() {  # backup <path> <name-in-backup>
  mkdir -p "$BACKUP"
  mv "$1" "$BACKUP/$2"
  info "backed up $1 -> $BACKUP/$2"
}

new_item() {  # new_item <path> <item>  — create an empty item of the right kind
  case "$2" in
    settings.json) echo '{}' > "$1" ;;
    CLAUDE.md)     : > "$1" ;;
    *)             mkdir -p "$1" ;;
  esac
}

merge_into() {  # merge_into <src> <dest>  — copy without overwriting what is already there
  local src=$1 dest=$2
  if [ -d "$src" ]; then
    mkdir -p "$dest"
    # drop links that point back into the shared folder before merging
    find "$src" -mindepth 1 -maxdepth 1 -type l -delete 2>/dev/null || true
    cp -rn "$src/." "$dest/" 2>/dev/null || true
  elif [ -f "$src" ]; then
    if [ ! -s "$dest" ] || [ "$(tr -d '[:space:]' < "$dest" 2>/dev/null)" = "{}" ]; then
      cp "$src" "$dest"
    fi
  fi
}

make_shared() {  # make_shared <account-dir> <item>
  local p="$1/$2" s="$SHARED/$2"
  [ -e "$s" ] || new_item "$s" "$2"
  if [ -L "$p" ]; then
    [ "$(readlink "$p")" = "$s" ] && return 0
    rm "$p"
  elif [ -e "$p" ]; then
    if [ "$2" = skills ] && [ -d "$p" ] && ! keep_own_skills "$1"; then
      # not shared: drop links into the shared folder, keep the rest only in the backup
      find "$p" -mindepth 1 -maxdepth 1 -type l -delete 2>/dev/null || true
    else
      merge_into "$p" "$s"
    fi
    backup "$p" "$(basename "$1" | sed "s/^\.claude-//")-$2"
  fi
  ln -sfn "$s" "$p"
}

keep_own_skills() {  # keep_own_skills <account-dir>  — ask before an account's own skills become shared
  local acct own=() s name
  acct=$(basename "$1" | sed "s/^\.claude-//")
  while IFS= read -r s; do
    name=$(basename "$s")
    [ -e "$SHARED/skills/$name" ] || own+=("$name")
  done < <(find "$1/skills" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
  [ ${#own[@]} -eq 0 ] && return 0
  warn "'$acct' has skills of its own: ${own[*]}"
  info "Skills are now shared, so these would become available to every account."
  case "$(ask "  Share them with every account? (n = keep them only in $BACKUP)" "y")" in
    y|Y|yes) return 0 ;;
    *)       info "not shared; '$acct' skills stay in $BACKUP/$acct-skills"; return 1 ;;
  esac
}

make_separate() {  # make_separate <account-dir> <item>
  local p="$1/$2" t
  if [ -L "$p" ]; then
    t=$(readlink -f "$p" || true)
    rm "$p"
    if [ -n "$t" ] && [ -e "$t" ]; then cp -r "$t" "$p"; fi
  fi
  # turn per-skill links (from "both" mode) into real copies
  if [ "$2" = skills ] && [ -d "$p" ]; then
    find "$p" -mindepth 1 -maxdepth 1 -type l | while IFS= read -r l; do
      t=$(readlink -f "$l" || true); rm "$l"
      [ -n "$t" ] && [ -d "$t" ] && cp -r "$t" "$l"
    done
  fi
  [ -e "$p" ] || new_item "$p" "$2"
}

make_both_skills() {  # make_both_skills <account-dir>  — own folder + links to every shared skill
  local p="$1/skills"
  [ -L "$p" ] && rm "$p"
  mkdir -p "$p" "$SHARED/skills"
  sync_skills_for "$p"
}

sync_skills_for() {  # sync_skills_for <account-skills-dir>
  local d=$1 s name
  find "$SHARED/skills" -mindepth 1 -maxdepth 1 -type d | while IFS= read -r s; do
    name=$(basename "$s")
    if [ ! -e "$d/$name" ] || [ -L "$d/$name" ]; then ln -sfn "$s" "$d/$name"; fi
  done
  find "$d" -mindepth 1 -maxdepth 1 -xtype l -delete 2>/dev/null || true   # links to removed skills
}

# ------------------------------------------------------------------------------------------
# 1. Basic tools
# ------------------------------------------------------------------------------------------

echo
say "Checking basic tools"
need=()
for p in curl git jq unzip; do command -v "$p" >/dev/null 2>&1 || need+=("$p"); done
command -v watch >/dev/null 2>&1 || need+=(procps)
if [ ${#need[@]} -gt 0 ]; then
  command -v apt-get >/dev/null || die "Please install: ${need[*]}"
  info "installing: ${need[*]} (needs your sudo password)"
  sudo apt-get update -qq
  sudo apt-get install -y -qq "${need[@]}"
else
  info "curl, git, jq, unzip, watch: OK"
fi

# ------------------------------------------------------------------------------------------
# 2. Claude Code
# ------------------------------------------------------------------------------------------

export PATH="$BIN:$PATH"
say "Checking Claude Code"
if command -v claude >/dev/null 2>&1; then
  info "already installed: $(claude --version 2>/dev/null || echo 'version unknown')"
else
  info "not found, installing..."
  curl -fsSL https://claude.ai/install.sh | bash
  hash -r
  command -v claude >/dev/null 2>&1 || die "Install finished but 'claude' is not in $BIN. Check the output above."
  info "installed: $(claude --version 2>/dev/null || echo ok)"
fi

case "$(readlink -f "$(command -v claude)")" in
  "$HOME/.claude/"*|"$HOME/.claude-"*)
    die "Your claude program is inside a config folder. Reinstall it: curl -fsSL https://claude.ai/install.sh | bash" ;;
esac

if pgrep -x claude >/dev/null 2>&1; then
  die "Claude Code is running. Close every Claude Code session, then run this again."
fi

# ------------------------------------------------------------------------------------------
# 3. Questions (defaults come from the previous run, if any)
# ------------------------------------------------------------------------------------------

CA_ACCOUNTS="office dea"; CA_DEFAULT="office"; CA_SKILLS_MODE="both"; CA_SHARE_CONFIG="yes"; CA_ALIASES=""
[ -f "$CONF" ] && . "$CONF"

alias_of() {  # alias_of <account>  — its command name, from CA_ALIASES ("account:alias ...")
  local pair
  for pair in $CA_ALIASES; do [ "${pair%%:*}" = "$1" ] && { echo "${pair#*:}"; return; }; done
  echo "claude-$1"
}
RESERVED_CMDS=" claude ca claude-usage claude-accounts add-skill remove-skill skills-list skills-sync "

echo
say "Accounts"
CA_ACCOUNTS=$(ask "  Account names, separated by spaces" "$CA_ACCOUNTS")
read -r -a ACCTS <<< "$CA_ACCOUNTS"
[ ${#ACCTS[@]} -ge 1 ] || die "Give at least one account name."
for a in "${ACCTS[@]}"; do
  [[ "$a" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "Invalid name '$a' (use lowercase letters, numbers, dashes)."
  [ "$a" != shared ] && [ "$a" != backup ] || die "'$a' is a reserved name."
done
[ "$(printf '%s\n' "${ACCTS[@]}" | sort | uniq -d)" = "" ] || die "Account names must be different."
CA_ACCOUNTS="${ACCTS[*]}"

case " $CA_ACCOUNTS " in *" $CA_DEFAULT "*) ;; *) CA_DEFAULT="${ACCTS[0]}" ;; esac
CA_DEFAULT=$(ask "  Default account (used by plain 'claude')" "$CA_DEFAULT")
case " $CA_ACCOUNTS " in *" $CA_DEFAULT "*) ;; *) die "'$CA_DEFAULT' is not one of: $CA_ACCOUNTS" ;; esac

echo
say "Commands"
info "Each account gets its own command that starts Claude Code with it."
info "Plain 'claude' always starts the default account ($CA_DEFAULT)."
new_aliases=""; seen=" "
for a in "${ACCTS[@]}"; do
  al=$(ask "  Command for '$a'" "$(alias_of "$a")")
  [[ "$al" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || die "Invalid command name '$al' (letters, numbers, - and _, starting with a letter)."
  case "$RESERVED_CMDS" in *" $al "*) die "'$al' is already used by this setup. Pick another name." ;; esac
  case "$seen" in *" $al "*) die "'$al' is given to two accounts." ;; esac
  case "$(type -t "$al" 2>/dev/null || true)" in
    builtin|keyword|file) die "'$al' is already a command on this system ($(type -t "$al")). Pick another name." ;;
  esac
  seen+="$al "; new_aliases+="$a:$al "
done
CA_ALIASES="${new_aliases% }"

echo
say "Skills"
info "1) shared   - one skills folder used by every account"
info "2) separate - each account has its own skills"
info "3) both     - shared skills for every account + extra skills per account"
case "$CA_SKILLS_MODE" in shared) d=1 ;; separate) d=2 ;; *) d=3 ;; esac
case "$(ask "  Choose" "$d")" in
  1|shared)   CA_SKILLS_MODE=shared ;;
  2|separate) CA_SKILLS_MODE=separate ;;
  3|both)     CA_SKILLS_MODE=both ;;
  *) die "Choose 1, 2 or 3." ;;
esac

echo
say "Other settings (CLAUDE.md, settings.json, commands, agents)"
case "$CA_SHARE_CONFIG" in yes) d=y ;; *) d=n ;; esac
case "$(ask "  Share them between all accounts? (y/n)" "$d")" in
  y|Y|yes) CA_SHARE_CONFIG=yes ;;
  *)       CA_SHARE_CONFIG=no ;;
esac

# ------------------------------------------------------------------------------------------
# 4. Existing single-account setup (~/.claude) and restore
# ------------------------------------------------------------------------------------------

if [ -d "$HOME/.claude" ] && [ ! -L "$HOME/.claude" ]; then
  echo
  say "Found an existing Claude Code setup in ~/.claude"
  owner=$(ask "  Which account does it belong to? (its login and history move there)" "$CA_DEFAULT")
  case " $CA_ACCOUNTS " in *" $owner "*) ;; *) die "'$owner' is not one of: $CA_ACCOUNTS" ;; esac
  dest="$HOME/.claude-$owner"
  if [ ! -e "$dest" ] || [ -z "$(ls -A "$dest" 2>/dev/null)" ]; then
    rmdir "$dest" 2>/dev/null || true
    mv "$HOME/.claude" "$dest"
    [ -f "$HOME/.claude.json" ] && mv "$HOME/.claude.json" "$dest/.claude.json"
    info "moved ~/.claude -> $dest"
    # its skills were global before, so keep them available to every account
    if [ "$CA_SKILLS_MODE" != separate ] && [ -d "$dest/skills" ] && [ ! -L "$dest/skills" ]; then
      merge_into "$dest/skills" "$SHARED/skills"
      backup "$dest/skills" "$owner-skills"
      info "its skills are now shared by all accounts"
    fi
  else
    for item in "${CONFIG_ITEMS[@]}" skills; do
      [ -e "$HOME/.claude/$item" ] && merge_into "$HOME/.claude/$item" "$SHARED/$item"
    done
    backup "$HOME/.claude" "dot-claude"
    [ -f "$HOME/.claude.json" ] && backup "$HOME/.claude.json" "claude.json"
  fi
elif [ -f "$HOME/.claude.json" ]; then
  backup "$HOME/.claude.json" "claude.json"
fi

mkdir -p "$SHARED"
if [ -n "$RESTORE" ]; then
  [ -f "$RESTORE" ] || die "Restore file not found: $RESTORE"
  say "Restoring shared files from $RESTORE"
  tmp=$(mktemp -d)
  tar xzf "$RESTORE" -C "$tmp"
  src="$tmp/.claude-shared"; [ -d "$src" ] || src="$tmp"
  merge_into "$src" "$SHARED"
  rm -rf "$tmp"
fi

# ------------------------------------------------------------------------------------------
# 5. Account folders
# ------------------------------------------------------------------------------------------

echo
say "Setting up account folders"
for a in "${ACCTS[@]}"; do
  dir="$HOME/.claude-$a"
  mkdir -p "$dir"; chmod 700 "$dir"

  for item in "${CONFIG_ITEMS[@]}"; do
    if [ "$CA_SHARE_CONFIG" = yes ]; then make_shared "$dir" "$item"; else make_separate "$dir" "$item"; fi
  done

  case "$CA_SKILLS_MODE" in
    shared)   make_shared   "$dir" skills ;;
    separate) make_separate "$dir" skills ;;
    both)     make_both_skills "$dir" ;;
  esac
  info "$dir  ok"
done

# ------------------------------------------------------------------------------------------
# 6. Config file, shell commands, claude-usage
# ------------------------------------------------------------------------------------------

mkdir -p "$STATE" "$BIN"
cat > "$CONF" << EOF
# Written by install-claude-accounts.sh — run the installer again to change these.
CA_ACCOUNTS="$CA_ACCOUNTS"
CA_DEFAULT="$CA_DEFAULT"
CA_SKILLS_MODE="$CA_SKILLS_MODE"
CA_SHARE_CONFIG="$CA_SHARE_CONFIG"
CA_ALIASES="$CA_ALIASES"
EOF

SHELL_FILE="$STATE/shell.sh"
{
  echo "# Generated by install-claude-accounts.sh on $(date '+%F %T'). Do not edit; run the installer again."
  echo 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
  echo "CLAUDE_ACCOUNTS_SKILLS_MODE=$CA_SKILLS_MODE"
  echo "__ca_default() { echo $CA_DEFAULT; }"
  printf '__ca_accounts() { printf "%%s\\n"'; for a in "${ACCTS[@]}"; do printf ' %s' "$a"; done; echo '; }'
  printf '__ca_alias() { case "$1" in'; for a in "${ACCTS[@]}"; do printf ' %s) echo %s ;;' "$a" "$(alias_of "$a")"; done; echo ' *) echo "claude-$1" ;; esac; }'
  for a in "${ACCTS[@]}"; do
    echo "alias $(alias_of "$a")='CLAUDE_CONFIG_DIR=\$HOME/.claude-$a command claude'"
  done
  echo "alias claude='CLAUDE_CONFIG_DIR=\$HOME/.claude-$CA_DEFAULT command claude'"
  cat << 'FUNCS'

__ca_is_account() { __ca_accounts | grep -qx -- "$1"; }

# ca            pick an account from a menu, then start Claude Code
# ca <account>  start Claude Code with that account (extra arguments are passed on)
ca() {
  local a="" n i
  if [ -n "${1:-}" ] && __ca_is_account "$1"; then
    a="$1"; shift
  else
    echo "Which Claude account?"
    i=0
    for n in $(__ca_accounts); do i=$((i + 1)); echo "  $i) $n"; done
    printf "Choose (Enter = %s): " "$(__ca_default)"
    read -r n
    [ -z "$n" ] && n=$(__ca_default)
    case "$n" in
      *[!0-9]*) a="$n" ;;
      *)        a=$(__ca_accounts | sed -n "${n}p") ;;
    esac
    if [ -z "$a" ] || ! __ca_is_account "$a"; then echo "Cancelled."; return 1; fi
  fi
  CLAUDE_CONFIG_DIR="$HOME/.claude-$a" command claude "$@"
}

__ca_copy_skill() {  # __ca_copy_skill <src> <dest-dir>
  mkdir -p "$2"
  case "$1" in
    *.zip|*.skill) unzip -o -q "$1" -d "$2" ;;
    *)             cp -r "$1" "$2/" ;;
  esac
}

# Link every shared skill into each account (only used in "both" mode)
skills-sync() {
  [ "$CLAUDE_ACCOUNTS_SKILLS_MODE" = both ] || return 0
  local a d s name
  for a in $(__ca_accounts); do
    d="$HOME/.claude-$a/skills"; mkdir -p "$d"
    find "$HOME/.claude-shared/skills" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | while IFS= read -r s; do
      name=$(basename "$s")
      if [ ! -e "$d/$name" ] || [ -L "$d/$name" ]; then ln -sfn "$s" "$d/$name"; fi
    done
    find "$d" -mindepth 1 -maxdepth 1 -xtype l -delete 2>/dev/null
  done
  return 0
}

# add-skill <folder|file.zip|file.skill> [account|all]
add-skill() {
  local src="${1:-}" target="${2:-all}" a
  if [ -z "$src" ]; then
    echo "Usage: add-skill <folder|file.zip|file.skill> [account|all]"
    echo "Accounts: $(__ca_accounts | tr '\n' ' ')  (skills mode: $CLAUDE_ACCOUNTS_SKILLS_MODE)"
    return 1
  fi
  [ -e "$src" ] || { echo "Not found: $src"; return 1; }
  if [ "$target" != all ] && ! __ca_is_account "$target"; then echo "Unknown account: $target"; return 1; fi

  case "$CLAUDE_ACCOUNTS_SKILLS_MODE" in
    shared)
      [ "$target" != all ] && echo "Note: skills are shared, so this goes to every account."
      __ca_copy_skill "$src" "$HOME/.claude-shared/skills" ;;
    both)
      if [ "$target" = all ]; then
        __ca_copy_skill "$src" "$HOME/.claude-shared/skills"; skills-sync
      else
        __ca_copy_skill "$src" "$HOME/.claude-$target/skills"
      fi ;;
    separate)
      if [ "$target" = all ]; then
        for a in $(__ca_accounts); do __ca_copy_skill "$src" "$HOME/.claude-$a/skills"; done
      else
        __ca_copy_skill "$src" "$HOME/.claude-$target/skills"
      fi ;;
  esac
  echo "Installed for: $target. Restart Claude Code sessions to load it."
  skills-list
}

# remove-skill <name> [account|all]
remove-skill() {
  local name="${1:-}" target="${2:-all}" a
  [ -z "$name" ] && { echo "Usage: remove-skill <name> [account|all]"; return 1; }
  case "$name" in */*|.|..) echo "Invalid skill name: $name"; return 1 ;; esac
  if [ "$target" != all ] && ! __ca_is_account "$target"; then echo "Unknown account: $target"; return 1; fi
  if [ "$target" = all ]; then
    rm -rf "$HOME/.claude-shared/skills/$name"
    for a in $(__ca_accounts); do rm -rf "$HOME/.claude-$a/skills/$name"; done
  else
    # In "shared" mode the account's skills folder is the shared one, and in "both" mode
    # skills-sync would link a shared skill straight back: either way it is not per-account.
    if [ "$CLAUDE_ACCOUNTS_SKILLS_MODE" = shared ] || \
       { [ "$CLAUDE_ACCOUNTS_SKILLS_MODE" = both ] && [ -L "$HOME/.claude-$target/skills/$name" ]; }; then
      echo "'$name' is a shared skill, used by every account. To remove it everywhere:"
      echo "  remove-skill $name all"
      return 1
    fi
    if [ ! -e "$HOME/.claude-$target/skills/$name" ]; then echo "'$name' is not installed for: $target"; return 1; fi
    rm -rf "$HOME/.claude-$target/skills/$name"
  fi
  skills-sync
  echo "Removed '$name' from: $target"
}

skills-list() {
  local a d
  if [ "$CLAUDE_ACCOUNTS_SKILLS_MODE" != separate ]; then
    echo "Shared (all accounts):"
    find "$HOME/.claude-shared/skills" -mindepth 1 -maxdepth 1 -type d -printf '  - %f\n' 2>/dev/null | sort
  fi
  if [ "$CLAUDE_ACCOUNTS_SKILLS_MODE" != shared ]; then
    for a in $(__ca_accounts); do
      d="$HOME/.claude-$a/skills"
      echo "$a only:"
      find "$d" -mindepth 1 -maxdepth 1 -type d ! -type l -printf '  - %f\n' 2>/dev/null | sort
    done
  fi
}

# Show the setup at a glance
claude-accounts() {
  local a f
  echo "Accounts:     $(__ca_accounts | tr '\n' ' ')(default: $(__ca_default))"
  echo "Skills mode:  $CLAUDE_ACCOUNTS_SKILLS_MODE"
  for a in $(__ca_accounts); do
    f="$HOME/.claude-$a/.credentials.json"
    if [ -s "$f" ]; then echo "  $a: logged in   ($(__ca_alias "$a"))"; else echo "  $a: NOT logged in   (run: $(__ca_alias "$a"))"; fi
  done
}
FUNCS
} > "$SHELL_FILE"

cat > "$BIN/claude-usage" << 'USAGE_EOF'
#!/usr/bin/env bash
# claude-usage — show plan usage limits for every Claude Code account at once.
#
#   claude-usage             full view
#   claude-usage --short     one line:  office 34% · dea 12%
#   claude-usage --watch     full view, refresh every 60s (Ctrl+C to stop)
#   claude-usage --watch 120 refresh every 120s
#
# Needs: curl, jq
# Uses the same internal endpoint as Claude Code's /usage screen (undocumented, may change).

# Accounts come from the installer's config file.
CONF="$HOME/.config/claude-accounts/config"
ACCOUNTS=()
if [ -f "$CONF" ]; then
  . "$CONF"
  for a in $CA_ACCOUNTS; do ACCOUNTS+=("$a:$HOME/.claude-$a"); done
fi
alias_of() { local p; for p in ${CA_ALIASES:-}; do [ "${p%%:*}" = "$1" ] && { echo "${p#*:}"; return; }; done; echo "claude-$1"; }
[ ${#ACCOUNTS[@]} -eq 0 ] && { echo "No accounts configured. Run install-claude-accounts.sh first."; exit 1; }

ENDPOINT="https://api.anthropic.com/api/oauth/usage"

MODE=full
case "$1" in
  --watch|-w)
    interval="${2:-60}"
    exec watch -c -t -n "$interval" "$0"
    ;;
  --short|-s) MODE=short ;;
  --help|-h)
    sed -n '3,8p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
esac

for bin in curl jq; do
  command -v "$bin" >/dev/null || { echo "Missing '$bin'. Install it: sudo apt install $bin"; exit 1; }
done

NOW=$(date +%s)
RED='\033[31m'; YEL='\033[33m'; GRN='\033[32m'; DIM='\033[2m'; BOLD='\033[1;36m'; RST='\033[0m'

pct_color() {  # pct_color <percent> -> color code
  local p=${1%.*}; [ -z "$p" ] && p=0
  if (( p >= 80 )); then printf "$RED"; elif (( p >= 50 )); then printf "$YEL"; else printf "$GRN"; fi
}

bar() {  # bar <percent>
  local pct=${1%.*} width=20 filled
  [ -z "$pct" ] && pct=0
  filled=$(( pct * width / 100 )); (( filled > width )) && filled=$width
  pct_color "$pct"; printf '█%.0s' $(seq 1 $filled) 2>/dev/null
  printf "$DIM"; printf '░%.0s' $(seq 1 $((width - filled))) 2>/dev/null
  printf "$RST"
}

fmt_dur() {  # fmt_dur <seconds> -> "2d 3h" / "4h 12m" / "8m"
  local s=$1 d h m
  (( s < 0 )) && s=0
  d=$(( s / 86400 )); h=$(( (s % 86400) / 3600 )); m=$(( (s % 3600) / 60 ))
  if (( d > 0 )); then printf "%dd %dh" "$d" "$h"
  elif (( h > 0 )); then printf "%dh %dm" "$h" "$m"
  else printf "%dm" "$m"; fi
}

ago() {  # ago <epoch> -> "5m ago" / "never"
  [ -z "$1" ] && { echo "never"; return; }
  local diff=$(( NOW - $1 ))
  if (( diff < 60 )); then echo "just now"
  else echo "$(fmt_dur "$diff") ago  ($(date -d "@$1" '+%a %d %b %H:%M'))"; fi
}

when() {  # when <iso-timestamp> -> local time + time left
  [ -z "$1" ] || [ "$1" = "null" ] && { echo "-"; return; }
  local ts
  ts=$(date -d "$1" +%s 2>/dev/null) || { echo "$1"; return; }
  if (( ts - NOW >= 86400 )); then
    printf "%s (in %s)" "$(date -d "@$ts" '+%a %d %b %H:%M')" "$(fmt_dur $((ts - NOW)))"
  else
    printf "%s (in %s)" "$(date -d "@$ts" '+%H:%M')" "$(fmt_dur $((ts - NOW)))"
  fi
}

row() {  # row <label> <json-object-for-period>
  local label=$1 obj=$2 pct reset
  [ "$obj" = "null" ] || [ -z "$obj" ] && return
  pct=$(jq -r '.utilization // 0' <<<"$obj")
  reset=$(jq -r '.resets_at // empty' <<<"$obj")
  printf "  %-16s %s %5.1f%%   resets %s\n" "$label" "$(bar "$pct")" "$pct" "$(when "$reset")"
}

short_parts=()

for entry in "${ACCOUNTS[@]}"; do
  name=${entry%%:*}; dir=${entry#*:}
  cred="$dir/.credentials.json"

  # local info (no network)
  email=$(jq -r '.oauthAccount.emailAddress // empty' "$dir/.claude.json" 2>/dev/null)
  last=$(find "$dir/projects" -name '*.jsonl' -printf '%T@\n' 2>/dev/null | sort -n | tail -1)
  last=${last%.*}

  status=""; body=""; plan=""; expires=0

  if [ ! -f "$cred" ]; then
    status="not logged in (run: $(alias_of "$name"), then /login)"
  else
    token=$(jq -r '.claudeAiOauth.accessToken // empty' "$cred")
    plan=$(jq -r '.claudeAiOauth.subscriptionType // "unknown"' "$cred")
    expires=$(jq -r '.claudeAiOauth.expiresAt // 0' "$cred"); expires=${expires%.*}

    if [ -z "$token" ]; then
      status="no login token (run: $(alias_of "$name"), then /login)"
    elif (( expires > 0 && expires / 1000 < NOW )); then
      status="login token expired (open $(alias_of "$name") once to refresh it)"
    else
      resp=$(curl -sS --max-time 10 -w '\n%{http_code}' "$ENDPOINT" \
        -H "Authorization: Bearer $token" \
        -H "anthropic-beta: oauth-2025-04-20" \
        -H "Content-Type: application/json" 2>/dev/null)
      code=${resp##*$'\n'}; body=${resp%$'\n'*}
      [ "$code" != "200" ] && status="could not fetch usage (HTTP $code)"
    fi
  fi

  # ---- short mode: collect one item per account ----
  if [ "$MODE" = "short" ]; then
    if [ -z "$status" ]; then
      pct=$(jq -r '.five_hour.utilization // 0' <<<"$body")
      short_parts+=("$name $(pct_color "$pct")$(printf '%.0f' "$pct")%${RST}")
    else
      short_parts+=("$name ${DIM}—${RST}")
    fi
    continue
  fi

  # ---- full mode ----
  printf "\n${BOLD}● %s${RST}" "$name"
  [ -n "$email" ] && printf "  %s" "$email"
  [ -n "$plan" ] && printf "  ${DIM}(%s plan)${RST}" "$plan"
  echo

  printf "  %-16s %s\n" "Last used" "$(ago "$last")"

  if (( expires > 0 )); then
    left=$(( expires / 1000 - NOW ))
    if (( left > 0 )); then
      printf "  %-16s valid for %s ${DIM}(renews automatically when Claude Code runs)${RST}\n" "Login token" "$(fmt_dur "$left")"
    else
      printf "  %-16s ${RED}expired${RST}\n" "Login token"
    fi
  fi

  if [ -n "$status" ]; then
    printf "  ${YEL}%s${RST}\n" "$status"
    continue
  fi

  row "Current session"  "$(jq -c '.five_hour'        <<<"$body")"
  row "Weekly (all)"     "$(jq -c '.seven_day'        <<<"$body")"
  row "Weekly (Opus)"    "$(jq -c '.seven_day_opus'   <<<"$body")"
  row "Weekly (Sonnet)"  "$(jq -c '.seven_day_sonnet' <<<"$body")"
done

if [ "$MODE" = "short" ]; then
  out=""
  for p in "${short_parts[@]}"; do
    [ -n "$out" ] && out+=" · "
    out+="$p"
  done
  printf "%b\n" "$out"
else
  printf "\n${DIM}Updated %s${RST}\n" "$(date '+%H:%M:%S')"
fi
USAGE_EOF
chmod +x "$BIN/claude-usage"

# Hook into zsh and bash (create ~/.zshrc if zsh is your shell and it is missing)
[ -f "$HOME/.bashrc" ] || touch "$HOME/.bashrc"
case "${SHELL:-}" in *zsh) [ -f "$HOME/.zshrc" ] || touch "$HOME/.zshrc" ;; esac
for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
  [ -f "$rc" ] || continue
  cp "$rc" "$rc.bak-$STAMP"
  sed -i '/^# >>> claude-accounts >>>$/,/^# <<< claude-accounts <<<$/d' "$rc"
  printf '\n# >>> claude-accounts >>>\n[ -f "$HOME/.config/claude-accounts/shell.sh" ] && . "$HOME/.config/claude-accounts/shell.sh"\n# <<< claude-accounts <<<\n' >> "$rc"
  info "shell commands added to $rc"
done

# ------------------------------------------------------------------------------------------
# 7. Log in
# ------------------------------------------------------------------------------------------

missing=()
for a in "${ACCTS[@]}"; do [ -s "$HOME/.claude-$a/.credentials.json" ] || missing+=("$a"); done

if [ ${#missing[@]} -gt 0 ] && [ "$YES" = 0 ] && [ -r /dev/tty ]; then
  echo
  say "Not logged in yet: ${missing[*]}"
  if [[ "$(ask "  Log in now? (y/n)" "y")" =~ ^[Yy] ]]; then
    for a in "${missing[@]}"; do
      echo
      say "Log in to the '$a' account"
      info "Claude Code will open. Sign in with the '$a' account in your browser,"
      info "then type /exit to come back here."
      read -r -p "    Press Enter to start..." _ </dev/tty || true
      CLAUDE_CONFIG_DIR="$HOME/.claude-$a" claude </dev/tty || true
      if [ -s "$HOME/.claude-$a/.credentials.json" ]; then say "'$a' logged in."
      else warn "'$a' is not logged in yet. Later run: $(alias_of "$a")"; fi
    done
  fi
fi

# ------------------------------------------------------------------------------------------
# Done
# ------------------------------------------------------------------------------------------

echo
say "All done. Open a NEW terminal (or run: source ~/.zshrc), then use:"
echo
printf '  %-34s %s\n' "claude" "start Claude Code with '$CA_DEFAULT'"
for a in "${ACCTS[@]}"; do printf '  %-34s %s\n' "$(alias_of "$a")" "start Claude Code with '$a'"; done
printf '  %-34s %s\n' "ca" "pick an account from a menu"
printf '  %-34s %s\n' "claude-usage  [--short|--watch]" "usage limits of all accounts"
printf '  %-34s %s\n' "claude-accounts" "show accounts and login status"
printf '  %-34s %s\n' "add-skill <folder|zip> [account]" "install a skill (default: all accounts)"
printf '  %-34s %s\n' "remove-skill <name> [account]" "remove a skill"
printf '  %-34s %s\n' "skills-list" "list skills"
echo
info "Skills mode: $CA_SKILLS_MODE    Shared settings: $CA_SHARE_CONFIG"
info "Shared folder: $SHARED"
info "Separate per account: login, history, MCP servers, plugins, trusted folders"
[ -d "$BACKUP" ] && info "Backups: $BACKUP"
info "Run this installer again any time to add an account or change these choices."
exit 0
