#!/bin/sh
# Plays every state on a running pet with made-up events. Nothing is executed.
#   demo.sh             ends on an approval card that waits for a click
#   demo.sh --no-card   skips the card, so it needs nobody at the screen
cd "$(dirname "$0")" || exit 1
s() { echo "{\"hook_event_name\":\"$1\",\"session_id\":\"demo-$2\",\"cwd\":\"/demo/demo-project-$2\"${3:+,$3}}" | plugin/hooks/send.sh "${4:-1}"; }
s UserPromptSubmit A; sleep 4
s PreToolUse A '"tool_name":"Read"'; sleep 4
s PreToolUse A '"tool_name":"Edit"'; sleep 4
s PreToolUse A '"tool_name":"Bash"'
for h in 1 2 3; do s SubagentStart A "\"agent_id\":\"h$h\""; done; sleep 5
for h in 1 2 3; do s SubagentStop A "\"agent_id\":\"h$h\""; done
s UserPromptSubmit B; s StopFailure B; sleep 5
s UserPromptSubmit B; s Stop A; sleep 5
[ "${1:-}" = --no-card ] || { echo "answer:"; s PermissionRequest B '"tool_name":"Bash","tool_input":{"command":"echo this is a demo, nothing runs"}' 590; }
s Stop B; sleep 6
s SessionEnd A; s SessionEnd B
