#!/bin/sh
# Removes everything install.sh added. Your companion's growth and your settings backups are kept.
#   ./uninstall.sh         keep the growth, so a later install carries on
#   ./uninstall.sh --all   also delete the growth and its key
set -eu
home="$HOME/.pokepop"
label=io.github.liangstl.pokepop
plist="$HOME/Library/LaunchAgents/$label.plist"
case "${1:-}" in
  "") all=no ;;
  --all) all=yes ;;
  *) echo "Usage: ./uninstall.sh [--all]" >&2; exit 2 ;;
esac
if [ -f "$plist" ]; then
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  rm -f "$plist"
fi
pkill -x pokepop 2>/dev/null || true
# Deletes this Mac's mailbox on the relay, if a cloud agent was connected.
if [ -x "$home/bin/pokepop" ] && [ -f "$home/relay.json" ]; then "$home/bin/pokepop" disconnect cloud >/dev/null 2>&1 || true; fi
if command -v claude >/dev/null; then
  claude plugin uninstall pokepop@pokepop >/dev/null 2>&1 || true
  claude plugin marketplace remove pokepop >/dev/null 2>&1 || true
fi
codex=$(command -v codex || true)
bundled="/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
if [ -z "$codex" ] && [ -x "$bundled" ]; then codex="$bundled"; fi
if [ -x "$home/bin/pokepop" ] && grep -q "pokepop/plugin/hooks/send.sh" "$HOME/.cursor/hooks.json" 2>/dev/null; then
  "$home/bin/pokepop" disconnect cursor >/dev/null || true
fi
if [ -n "$codex" ]; then
  "$codex" plugin remove pokepop@pokepop >/dev/null 2>&1 || true
  "$codex" plugin marketplace remove pokepop >/dev/null 2>&1 || true
fi
if [ -L "$HOME/.local/bin/pokepop" ]; then rm -f "$HOME/.local/bin/pokepop"; fi
if [ "$(readlink "$HOME/.local/bin/agentpet" || true)" = "$HOME/.agentpet/bin/agentpet" ] && [ -L "$home/bin/agentpet" ]; then
  rm -f "$HOME/.local/bin/agentpet"
fi
rm -rf "$home/bin" "$home/marketplace-pokepop"
rm -f "$home/pet.sock" "$home/companion"
if [ "$all" = yes ]; then
  rm -f "$home/growth.json" "$home/growth.backup.json"
  security delete-generic-password -s "AgentPet growth key" >/dev/null 2>&1 || true
fi
rmdir "$home" 2>/dev/null || echo "Kept in $home: $(ls "$home" | tr '\n' ' ')"
echo "PokePop is removed."
