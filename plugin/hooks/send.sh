#!/bin/sh
# Hands one hook event to the pet. If the pet is not running, the agent carries on as usual.
# $1 is how many seconds to wait for an answer.
# $2 "json" makes it print {} when the pet has nothing to say: Cursor blocks a tool when a hook prints nothing.
# Cursor also runs Claude Code plugins, and sets CURSOR_PLUGIN_ROOT when it does. PokePop has its own
# Cursor hooks, so this copy stays quiet: otherwise every Cursor event would arrive twice.
if [ -n "${CURSOR_PLUGIN_ROOT:-}" ] && [ "${2:-}" != json ]; then exit 0; fi
home="$HOME/.pokepop"
if [ ! -d "$home" ] && [ -d "$HOME/.agentpet" ]; then home="$HOME/.agentpet"; fi
sock="${POKEPOP_SOCKET:-${AGENTPET_SOCKET:-$home/pet.sock}}"
answer=""
if [ -S "$sock" ]; then
  # The Claude app names each of its sessions local_..., and opens one from that name.
  answer=$(curl -s --max-time "${1:-1}" --unix-socket "$sock" -H 'Expect:' -H 'Content-Type: application/json' \
    -H "X-Host-Session: ${CLAUDE_CODE_HOST_SESSION_ID:-}" --data-binary @- http://pet/event 2>/dev/null || true)
fi
if [ -n "$answer" ]; then printf '%s' "$answer"; elif [ "${2:-}" = json ]; then printf '{}'; fi
exit 0
