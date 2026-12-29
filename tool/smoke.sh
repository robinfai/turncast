#!/bin/bash
set -euo pipefail
export HOME="$(mktemp -d "$PWD/build/hook-test.XXXXXX")"
support="$HOME/Library/Application Support/Turncast"
exe="$support/turncast-hook"
mkdir -p "$support" "$HOME/.codex" "$HOME/.claude"
cp build/helper/turncast-hook "$exe"
for agent in codex claude; do
  conf="$HOME/.codex/hooks.json"
  if [[ "$agent" = claude ]]; then conf="$HOME/.claude/settings.json"; fi
  echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo existing"}]}]},"initial":true}' > "$conf"
  "$exe" install "$agent" >/dev/null
  "$exe" install "$agent" >/dev/null
  jq -e '.hooks.Stop| length==2' "$conf" >/dev/null
  for n in 1 1 2; do
   printf '{"hook_event_name":"Stop","turn_id":"turn%s","session_id":"smoke-%s","cwd":"/example/test","last_assistant_message":"已修复登录窗口错位，测试全部通过。"}' "$n" "$agent" | "$exe" stop "$agent"
  done
  "$exe" uninstall "$agent" >/dev/null
  jq -e '.initial and (.hooks.Stop | length == 1) and (.hooks.Stop[0].hooks[0].command=="echo existing")' "$conf" >/dev/null
done
jq -e '(.rows|length==4) and (.rows[0].suggestion=="主线提交推送")' "$support/History.turncast/turncast.json"
