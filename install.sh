#!/bin/sh
# Installs PokePop, connects it to your coding agents and starts it when you log in.
#   curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh
#                                    download the ready-made release (no Xcode needed)
#   ./install.sh                     from a checkout: build it here instead
#   ./install.sh --claude --codex    connect only the agents named (also --cursor; after | sh add: -s -- --claude)
#   ./install.sh --no-login          do not start it now or at login
# Run it again to update. ./uninstall.sh undoes all of it.
set -eu
release="${POKEPOP_RELEASE_URL:-https://github.com/LiangSTL/PokePop/releases/latest/download/pokepop-macos.tar.gz}"
art="https://raw.githubusercontent.com/PMDCollab/SpriteCollab/master"
species="https://raw.githubusercontent.com/PokeAPI/pokeapi/master/data/v2/csv/pokemon_species.csv"
login=yes want_claude=no want_codex=no want_cursor=no named=no
for arg in "$@"; do
  case "$arg" in
    --no-login) login=no ;;
    --claude) want_claude=yes named=yes ;;
    --codex) want_codex=yes named=yes ;;
    --cursor) want_cursor=yes named=yes ;;
    *) echo "Usage: ./install.sh [--claude] [--codex] [--cursor] [--no-login]" >&2; exit 2 ;;
  esac
done
say() { printf '%s\n' "$*"; }
stop() { printf '%s\n' "$*" >&2; exit 1; }

# The ChatGPT app carries its own codex command even when none is on the PATH.
codex=$(command -v codex || true)
bundled="/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
if [ -z "$codex" ] && [ -x "$bundled" ]; then codex="$bundled"; fi
if [ "$named" = no ]; then
  if command -v claude >/dev/null; then want_claude=yes; fi
  if [ -n "$codex" ]; then want_codex=yes; fi
  if [ -d /Applications/Cursor.app ] || command -v cursor-agent >/dev/null; then want_cursor=yes; fi
fi

[ "$(uname -s)" = Darwin ] || stop "PokePop runs on macOS only."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || stop "PokePop needs macOS 14 or later."
if [ "$want_claude" = yes ]; then command -v claude >/dev/null || stop "Claude Code's claude command was not found. Install it first, then run this again."; fi
if [ "$want_codex" = yes ]; then [ -n "$codex" ] || stop "The codex command was not found. Install Codex first, then run this again."; fi
[ "$want_claude" = yes ] || [ "$want_codex" = yes ] || [ "$want_cursor" = yes ] || stop "Found no Claude Code, Codex or Cursor. PokePop needs one of them."

home="$HOME/.pokepop"
label=io.github.liangstl.pokepop
plist="$HOME/Library/LaunchAgents/$label.plist"
settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"

# A checkout builds itself; anything else (curl ... | sh) downloads the ready-made release.
src=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
if [ -n "$src" ] && [ -f "$src/Package.swift" ] && [ -f "$src/Sources/PokePop/main.swift" ]; then
  cd "$src"
  command -v swift >/dev/null || stop "Install Apple's command line tools first (xcode-select --install), or use the one-line install from the README."
  say "Building..."
  swift build -c release >/dev/null || stop "The build failed. Run swift build -c release to see why."
  built="$src/.build/release"
else
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  say "Downloading PokePop..."
  curl -fsSL "$release" | tar -xz -C "$tmp" || stop "Could not download PokePop. Check the connection and try again."
  src="$tmp/pokepop"
  [ -x "$src/bin/pokepop" ] || stop "The download is incomplete. Try again."
  cd "$src"
  built="$src/bin"
fi

legacy="$HOME/.agentpet"
oldLabel=io.github.liangstl.agentpet
oldPlist="$HOME/Library/LaunchAgents/$oldLabel.plist"
check_requests() {
  if [ -S "$home/pet.sock" ]; then
    state=$("$1" status) || stop "Could not check pending requests. Try again later."
    if printf '%s\n' "$state" | grep -Eq 'Needs approval|Needs an answer'; then
      stop "Answer pending requests in your agent before updating."
    fi
  fi
}
if [ -d "$legacy" ] && [ ! -e "$home" ]; then
  ln -s "$legacy" "$home"
fi
mkdir -p "$home/bin"
if [ "$login" = yes ]; then
  if [ -x "$home/bin/pokepop" ]; then check_requests "$home/bin/pokepop"
  elif [ -x "$home/bin/agentpet" ]; then check_requests "$home/bin/agentpet"; fi
fi
backupDir=$(mktemp -d "$home/backup-pokepop.XXXXXX")
say "Backup: $backupDir"
for item in "$home/bin" "$oldPlist" "$plist" "$settings" "$home/marketplace" "$HOME/.cursor/hooks.json"; do
  if [ -e "$item" ]; then ditto "$item" "$backupDir/$(basename "$item")"; fi
done
chmod 700 "$home"
# A new file, not an overwrite: macOS refuses to run a signed program changed in place.
ditto "$built/PokePop_PokePop.bundle" "$home/bin/PokePop_PokePop.bundle"
cp "$built/pokepop" "$home/bin/pokepop.new"
mv -f "$home/bin/pokepop.new" "$home/bin/pokepop"
market="$home/marketplace-pokepop"
if [ -d "$market" ]; then mv "$market" "$backupDir/"; fi
mkdir -p "$market"
cp -R .claude-plugin .agents plugin "$market/"
cp uninstall.sh "$home/uninstall.sh"
cp demo.sh "$market/demo.sh"
# The artwork is not part of PokePop. Without a library, fetch the catalog now and each companion's art when it is first shown.
library="$home/SpriteCollab-master"
if [ -z "${POKEPOP_SPRITECOLLAB:-}" ] && [ ! -f "$library/tracker.json" ] && [ ! -f "$HOME/Downloads/SpriteCollab-master/tracker.json" ]; then
  say "Downloading the Pokémon catalog from SpriteCollab..."
  mkdir -p "$library"
  for f in tracker.json LICENSE.md README.md credit_names.txt; do
    curl -fsSL "$art/$f" -o "$library/$f.part" && mv "$library/$f.part" "$library/$f" || stop "Could not download $f from SpriteCollab. Check the connection and try again."
  done
  "$home/bin/pokepop" fetch-art 0000/0004 0172 0025 0026 || say "The first artwork will download when PokePop starts."
  say "Artwork: SpriteCollab (github.com/PMDCollab/SpriteCollab), mostly CC BY-NC 4.0. See $library/LICENSE.md."
fi
if [ ! -f "$home/pokemon_species.csv" ]; then
  curl -fsSL "$species" -o "$home/pokemon_species.csv.part" && mv "$home/pokemon_species.csv.part" "$home/pokemon_species.csv" \
    || say "Could not download the evolution list. Companions will hatch but not evolve until you run this again."
fi
if [ "$want_claude" = yes ]; then
  claude plugin uninstall pokepop@pokepop >/dev/null 2>&1 || true
  claude plugin marketplace remove pokepop >/dev/null 2>&1 || true
  claude plugin marketplace add "$market" >/dev/null || stop "Claude Code did not accept the plugin folder."
  claude plugin install pokepop@pokepop --scope user >/dev/null || stop "Claude Code could not install the plugin."
  if [ -f "$legacy/marketplace/.claude-plugin/marketplace.json" ]; then
    claude plugin uninstall agentpet@agentpet >/dev/null 2>&1 || true
    claude plugin marketplace remove agentpet >/dev/null 2>&1 || true
  fi
  say "Connected Claude Code."
fi
if [ "$want_codex" = yes ]; then
  # Install over the old copy instead of removing it: removing the plugin makes Codex forget that the person trusted its hooks.
  if ! "$codex" plugin marketplace add "$market" >/dev/null 2>&1; then
    "$codex" plugin marketplace remove pokepop >/dev/null 2>&1 || true
    "$codex" plugin marketplace add "$market" >/dev/null || stop "Codex did not accept the plugin folder."
  fi
  "$codex" plugin add pokepop@pokepop >/dev/null || stop "Codex could not install the plugin."
  say "Connected Codex."
fi
if [ "$want_cursor" = yes ]; then
  "$home/bin/pokepop" connect cursor || stop "Could not connect Cursor."
fi

if [ -d "$HOME/.local/bin" ] && { [ ! -e "$HOME/.local/bin/pokepop" ] || [ -L "$HOME/.local/bin/pokepop" ]; }; then
  ln -sf "$home/bin/pokepop" "$HOME/.local/bin/pokepop"
fi

if [ "$login" = yes ]; then
  check_requests "$home/bin/pokepop"
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$home/bin/pokepop</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST
  if [ -f "$oldPlist" ]; then
    launchctl bootout "gui/$(id -u)/$oldLabel" 2>/dev/null || true
    mv "$oldPlist" "$backupDir/"
  fi
  if [ -f "$home/bin/agentpet" ] && [ ! -L "$home/bin/agentpet" ]; then
    ln -sf pokepop "$home/bin/agentpet"
  fi
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  n=0
  until launchctl bootstrap "gui/$(id -u)" "$plist" 2>/dev/null; do
    n=$((n + 1)); [ "$n" -lt 10 ] || stop "Installed, but macOS did not start it. Run $home/bin/pokepop yourself."
    sleep 0.5
  done
  say "Your companion is on the desktop and comes back when you log in."
fi
agents=""
[ "$want_claude" = yes ] && agents="Claude Code"
[ "$want_codex" = yes ] && agents="${agents:+$agents, }Codex"
[ "$want_cursor" = yes ] && agents="${agents:+$agents, }Cursor"
say "Done. $agents sessions you start from now on will show up."
# Trusting hooks is the one step Codex leaves to the person. Open the place to do it, unless it is done already.
if [ "$want_codex" = yes ] && ! grep -A4 'pokepop' "$HOME/.codex/config.toml" 2>/dev/null | grep -q 'trusted_hash'; then
  if [ -d /Applications/ChatGPT.app ]; then
    open "codex://settings" 2>/dev/null || true
    say "One click left: in the ChatGPT settings that just opened, search Hooks and trust PokePop. (In the Codex terminal: /hooks.)"
  else
    say "One click left: in Codex type /hooks and trust PokePop."
  fi
fi
