#!/usr/bin/env bash
# Set up the "Karpathy-style knowledge stack" from Mr_Buzzoni's article:
#   Obsidian vault (plain markdown) -> Hermes Agent -> a model (MiniMax M3, or the local Fable)
#
# What it does:
#   1. Create the vault folders (Inbox, Projects, People, Reading, Daily, Reviews, AI).
#   2. Export OBSIDIAN_VAULT in your shell rc file.
#   3. Install Hermes if missing (official Nous Research installer).
#   4. Run `hermes doctor`, then `hermes setup` and `hermes model`.
#
# Usage:
#   scripts/setup-hermes-obsidian.sh [--vault PATH] [--portal] [--no-install] [--skip-wizard]
set -euo pipefail

VAULT="${OBSIDIAN_VAULT:-$HOME/Documents/Obsidian/MainVault}"
PORTAL=0
INSTALL=1
WIZARD=1

# Official installer URL. Verify against https://github.com/NousResearch/hermes-agent
HERMES_INSTALL_URL="https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh"

while [ $# -gt 0 ]; do
  case "$1" in
    --vault) VAULT="$2"; shift 2 ;;
    --portal) PORTAL=1; shift ;;
    --no-install) INSTALL=0; shift ;;
    --skip-wizard) WIZARD=0; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

say() { printf '\n==> %s\n' "$*"; }

# 1. Vault folders
say "Vault: $VAULT"
for d in Inbox Projects People Reading Daily Reviews AI; do
  mkdir -p "$VAULT/$d"
done
ls "$VAULT"

# 2. OBSIDIAN_VAULT in the shell rc
case "${SHELL##*/}" in
  zsh) RC="$HOME/.zshrc" ;;
  bash) RC="$HOME/.bashrc" ;;
  *) RC="$HOME/.profile" ;;
esac
if ! grep -qs 'OBSIDIAN_VAULT=' "$RC"; then
  say "Adding OBSIDIAN_VAULT to $RC"
  printf '\nexport OBSIDIAN_VAULT="%s"\n' "$VAULT" >> "$RC"
else
  say "OBSIDIAN_VAULT already set in $RC (left unchanged)"
fi
export OBSIDIAN_VAULT="$VAULT"

# 3. Hermes
if ! command -v hermes >/dev/null 2>&1; then
  if [ "$INSTALL" -eq 1 ]; then
    say "Installing Hermes from $HERMES_INSTALL_URL"
    curl -fsSL "$HERMES_INSTALL_URL" | bash
    export PATH="$HOME/.local/bin:$PATH"
  else
    echo "hermes not found and --no-install given." >&2
    exit 1
  fi
fi
command -v hermes >/dev/null 2>&1 || { echo "hermes still not on PATH; open a new shell and re-run." >&2; exit 1; }

# 4. Check + wizard
say "hermes doctor"
hermes doctor || echo "doctor reported problems (see above)"

if [ "$WIZARD" -eq 1 ]; then
  if [ "$PORTAL" -eq 1 ]; then
    say "hermes setup --portal"
    hermes setup --portal
  else
    say "hermes setup"
    hermes setup
  fi
  say "hermes model (pick the backend that exposes MiniMax M3, or your local model)"
  hermes model
fi

cat <<EOF

Done. Next:
  - Open $VAULT in Obsidian.
  - Run: hermes
  - Try: "Read everything in Reading/AI/ and write one note, agent-architecture-overview.md"
  - Rule from the article: Hermes writes summaries into Projects/, Reviews/ and topic folders like AI/.
    Keep Inbox/ and Daily/ for your own raw notes.
EOF
