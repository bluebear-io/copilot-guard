# Copilot-specific agentless config for the shared dispatcher (POSIX sh).
#
# Composed with shared.sh (shared.sh + copilot.sh) to form the deployed Copilot guard library,
# inlined into hooks.json; every hook runs `<lib>; copilot_main <Dispatch>`. copilot_main sets the
# agent config and calls the shared `bluebear_agent_main` — the dispatch+capture loop lives ONCE in
# shared.sh. Copilot's only structural differences from Claude/Cursor: no block_check path, a
# GitHub-login identity source (the shared global plugin carries no org id) and a once-a-day
# self-update. The hooks are registered under their PascalCase names, for which Copilot CLI sends
# the snake_case payload with hook_event_name that ingest reads.
#
# POSIX sh only — no bashisms, no `local`.

# Developer's GitHub login — Copilot CLI is GitHub-authenticated, so `gh` is present/authed.
# The BE resolves the org from this login (the shared global plugin carries no org id).
copilot_gh_login() {
  # Use the GitHub login Copilot itself is authenticated as (the Copilot-seat identity),
  # read from Copilot's own config. `gh api user` can resolve a DIFFERENT logged-in gh
  # account on multi-account machines, which won't match the developer's Copilot seat and
  # breaks org resolution (â "Unrecognized organization" â fail-open allow). Fall back to
  # gh only when Copilot's config login is unavailable.
  BB_CP="$HOME/.copilot/config.json"
  if [ -r "$BB_CP" ]; then
    BB_L=$(sed -n 's/.*"login"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$BB_CP" 2>/dev/null | head -n1)
    [ -n "$BB_L" ] && { printf '%s' "$BB_L"; return 0; }
  fi
  command -v gh >/dev/null 2>&1 || return 0
  gh api user --jq .login 2>/dev/null
}

# Copilot CLI's deny: hookSpecificOutput on PreToolUse, a block decision on any other hook, and
# exit status 2 (BB_DENY_EXIT). $1 = reason, $2 = prefix.
copilot_emit_deny() {
  if [ "$BB_HOOK" = "PreToolUse" ]; then
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s%s"}}' \
      "$(bluebear_json_escape "$2")" "$(bluebear_json_escape "$1")"
    return
  fi
  printf '{"decision":"block","reason":"%s%s"}' "$(bluebear_json_escape "$2")" "$(bluebear_json_escape "$1")"
}

# Best-effort self-update (Copilot-specific). Copilot CLI pins an installed plugin to its
# version and never re-checks the marketplace, so a shipped guard fix wouldn't reach existing
# seats without a manual `copilot plugin update`. Called ONLY from the sessionStart hook and
# throttled to once per calendar day via a state file, so it costs at most one backgrounded
# subprocess per machine per day — never on a tool call. Fully non-blocking (backgrounded,
# output discarded) so it can never delay a session or influence a deny decision, and
# PATH-guarded so it silently no-ops where `copilot` isn't resolvable. The attempt date is
# recorded BEFORE spawning, so a hung/failed update won't retry until the next day. The pull
# takes effect on the NEXT session (the current one already loaded its hooks). Uses the shared
# ~/.bluebear-agentless state dir; the file name is the operator-visible "last attempt" record.
copilot_self_update() {
  command -v copilot >/dev/null 2>&1 || return 0
  BB_SDIR="$HOME/.bluebear-agentless"
  mkdir -p "$BB_SDIR" 2>/dev/null
  BB_UF="$BB_SDIR/.plugin-update-day"
  BB_TODAY=$(date +%Y-%m-%d 2>/dev/null) || return 0
  [ -n "$BB_TODAY" ] || return 0
  [ "$(cat "$BB_UF" 2>/dev/null)" = "$BB_TODAY" ] && return 0
  printf '%s' "$BB_TODAY" >"$BB_UF" 2>/dev/null
  ( copilot plugin update bluebear-guard@bluebear </dev/null >/dev/null 2>&1 & ) 2>/dev/null
}

# --- agent config callbacks (consumed by bluebear_agent_main) -------------------------------
# Copilot hooks are registered with PascalCase names and pass them as $1 → identity map.
bb_canon() { printf '%s' "$1"; }

# Keep the seat on the latest guard despite Copilot's plugin-version pinning. Runs before the
# handler check (regardless of handler presence) and is self-throttled to once per day.
bb_pre() { [ "$1" = "SessionStart" ] && copilot_self_update; }

# Identity: GitHub login + git via the shared per-session cache (prompt_id must be resolved first
# so the ctx cache path is set). session_ctx sets BB_LOGIN/BB_DEV/BB_GB/BB_GR.
bb_ident() {
  BB_CWD=$(bluebear_field cwd)
  bluebear_prompt_id "$BB_HOOK"
  bluebear_session_ctx "$BB_CWD" copilot_gh_login
}

# The plugin is shared by every org, so it names the developer's GitHub login, from which ingest
# resolves the org.
bb_body() {
  bluebear_wrap_event "$(printf '"agent":"%s","github_login":%s,"developer_email":%s,"event_id":"%s","prompt_id":%s,"git_branch":%s,"git_repo_root":%s' \
    "$BB_AGENT_TYPE" "$(bluebear_json_value "$BB_LOGIN")" "$(bluebear_json_value "$BB_DEV")" "$(bluebear_uuid)" \
    "$(bluebear_json_value "$BB_PID")" "$(bluebear_json_value "$BB_GB")" "$(bluebear_json_value "$BB_GR")")"
}

bb_emit_deny() { copilot_emit_deny "$1" "$2"; }

# --- entrypoint ----------------------------------------------------------------------------
copilot_main() {
  BB_AGENT_TYPE="copilot-cli"
  BB_SID_FIELD="session_id"
  BB_BLOCK_HOOK="PreToolUse"
  BB_BLOCK_CHECK=""   # Copilot has no block_check path
  BB_DENY_EXIT=2
  bluebear_agent_main "$1"
}
