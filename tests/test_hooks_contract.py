"""Hook-registration contract for the Copilot guard plugin.

Copilot only invokes a plugin hook when its top-level key in `hooks.json` exactly matches a hook
event name; a mismatch means the hook silently never fires. The guard registers the PascalCase
names, for which Copilot CLI sends the snake_case payload (hook_event_name, session_id, tool_name,
tool_input) that Bluebear's ingest reads, as the Bluebear handler does.
"""
import json
from pathlib import Path

VALID_COPILOT_HOOK_EVENTS = frozenset(
    {
        "PreToolUse",
        "PostToolUse",
        "UserPromptSubmit",
        "SessionStart",
        "SessionEnd",
        "Stop",
    }
)

# The prompt hook names a session and keeps it out of the zero-prompt filter; without
# it, governed Copilot sessions vanish from the console and are uncounted.
REQUIRED_HOOK_EVENTS = frozenset({"UserPromptSubmit", "PreToolUse", "Stop"})

HOOKS_JSON = Path(__file__).resolve().parents[1] / "plugins" / "bluebear-guard" / "hooks.json"


def _registered_keys() -> set:
    return set(json.loads(HOOKS_JSON.read_text())["hooks"].keys())


def test_all_hook_keys_are_real_copilot_events() -> None:
    invalid = _registered_keys() - VALID_COPILOT_HOOK_EVENTS
    assert not invalid, (
        f"hooks.json registers keys Copilot never fires (hook silently never runs): "
        f"{sorted(invalid)}. Valid events: {sorted(VALID_COPILOT_HOOK_EVENTS)}"
    )


def test_prompt_and_stop_hooks_are_registered() -> None:
    missing = REQUIRED_HOOK_EVENTS - _registered_keys()
    assert not missing, (
        f"required Copilot hooks not registered: {sorted(missing)} — "
        f"missing the prompt hook means zero-prompt Copilot sessions hidden from the console"
    )


if __name__ == "__main__":
    for _name, _fn in sorted(globals().items()):
        if _name.startswith("test_") and callable(_fn):
            _fn()
            print(f"PASS {_name}")
    print("all contract checks passed")
