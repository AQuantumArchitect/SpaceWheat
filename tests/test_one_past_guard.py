"""There is one past rule (Farm.refusal_in_past), asked at two doors and nowhere else.

Source checks: a new way into the world from outside the instrument input, or a new rig
verb that writes, fails here until a human classifies it.
"""
import re

from conftest import ROOT, read_source

QII = "UI/Core/QuantumInstrumentInput.gd"
RIG = "🍄/🎛️/rig_listener.gd"

# Every acting entry of the instrument input asks the rule first.
GUARDED = ["_dispatch_action_key", "dispatch_action", "_execute_action", "apply_chain_gate",
           "chart_node", "go_up", "step_time_controls", "step_resolution",
           "apply_balance_patch"]
# Public entries that reach the world only through a guarded one.
DELEGATES = {"invoke_action", "invoke_verb", "handle_bubble_tap", "handle_bubble_hold"}
# Public entries that select, read or wire up; they write no world.
SELECTION_ONLY = {
    "batch_positions", "build_chip_context", "can_execute_action", "cancel_pending_confirm",
    "clear_all_checks",
    "confirm_biome_switch", "cycle_frame_hat", "get_checked_plots", "get_current_frame",
    "get_current_selection", "get_target_observation_stride", "has_pending_confirm",
    "hold_armed_key", "inject_farm", "inject_instrument", "inject_plot_grid_display",
    "owns_ef_keys", "pending_confirm_label", "predict_tap_verb_for_focus",
    "set_checked_plots", "set_cursor_layer", "set_multi_select_mode",
    "toggle_multi_select_mode", "try_escape_unwind",
}
# A handler that writes the world by one of these may not be on the rig's past list.
RIG_WRITES = re.compile(
    r"_instrument\.(action_(?!cost|world_tree)|gate_inject|lindblad_(?!snapshot)|time_skip|set_|quest_"
    r"|add_resource|set_resource|configure|patch_balance|reset_balance|load_balance|apply_farm"
    r"|load_farm|probe_cycle|victory_lap)"
    r"|bridge_register\.(build|braid|fuse)|berry\.|berry_register\.|fire_flag|fire_story_flag"
    r"|time_skip_phrames|CampaignFixture|_perform_time_skip|_collect_reap_rewards"
    r"|apply_standing_deltas|quest_accept|clear_timescale|auto_apply_timescale")


def _funcs(text):
    parts = re.split(r"(?m)^(?:static )?func ([A-Za-z_0-9]+)\(", text)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts), 2)}


def _code(body):
    return "\n".join(line.split("#", 1)[0] for line in body.splitlines())


def test_the_rule_is_asked_only_at_the_two_doors():
    funcs = _funcs(read_source(QII))
    asking = [name for name, body in funcs.items() if "refusal_in_past" in _code(body)]
    assert asking == ["_past_refusal"], asking
    rig = read_source(RIG)
    assert "refusal_in_past" not in rig
    assert rig.count("past_refusal_line()") == 1 and rig.count("not PAST_OK.has(action)") == 1


def test_every_acting_entry_asks_before_it_touches_anything():
    funcs = _funcs(read_source(QII))
    for name in GUARDED:
        code = _code(funcs[name])
        asked = [i for i in (code.find("_past_refusal("), code.find("_refused_in_past(")) if i >= 0]
        assert asked, f"{name} never asks the past rule"
        before = code[:min(asked)]
        acting = re.findall(r"_instrument\.|_run_|_perform_|_execute_|_cancel_pending|_decrease_"
                            r"|_increase_|clear_all_checks|action_chart|action_ascend|BalanceService", before)
        assert not acting, f"{name} acts before asking: {acting}"


def test_nothing_else_checks_the_past_for_writing():
    funcs = _funcs(read_source(QII))
    # The transport verbs themselves read the playhead to say which way they go.
    execute = _code(funcs["_execute_action"])
    assert execute.count("is_past()") == 2
    assert [name for name, body in funcs.items() if "is_past()" in _code(body)] == ["_execute_action"]
    for rel in ("UI/Core/ActionValidator.gd", "UI/Widgets/ClockSpeedRow.gd"):
        assert "is_past" not in read_source(rel), rel
    skip = _funcs(read_source("Core/Farm.gd"))["time_skip_phrames"]
    assert "is_past" not in skip and "refusal_in_past" not in skip


def test_every_outside_entry_of_the_instrument_is_classified():
    funcs = _funcs(read_source(QII))
    public = {name for name in funcs if not name.startswith("_")}
    call = re.compile(r"(?:instrument_input|quantum_input|mid_input|qii|qi|input)\.([a-z_]+)\(")
    bound = re.compile(r"Callable\(\s*(?:instrument_input|quantum_input),\s*\"([a-z_]+)\"")
    used = set()
    for folder in ("UI", "Core", "scenes", "🍄"):
        for path in (ROOT / folder).rglob("*.gd"):
            if path.name == "QuantumInstrumentInput.gd":
                continue
            text = path.read_text(encoding="utf-8", errors="replace")
            used |= set(call.findall(text)) | set(bound.findall(text))
    outside = used & public
    assert {"apply_chain_gate", "chart_node", "go_up", "step_time_controls",
            "apply_balance_patch"} <= outside, outside
    unclassified = outside - set(GUARDED) - DELEGATES - SELECTION_ONLY
    assert not unclassified, f"classify these entries against the past rule: {sorted(unclassified)}"


def test_no_rig_verb_that_writes_is_allowed_in_the_past():
    rig = read_source(RIG)
    allowed = set(re.findall(r'"([a-z_0-9]+)"', rig.split("const PAST_OK := [", 1)[1].split("]", 1)[0]))
    table = rig.split("\n\tmatch action:", 1)[1].split("\nfunc ", 1)[0]
    parts = re.split(r'(?m)^\t\t((?:"[a-z_0-9]+"(?:, )?)+):\s*$', table)
    handlers = {}
    for i in range(1, len(parts), 2):
        for verb in re.findall(r'"([a-z_0-9]+)"', parts[i]):
            handlers[verb] = _code(parts[i + 1])
    assert len(handlers) > 100, len(handlers)
    assert allowed <= set(handlers), sorted(allowed - set(handlers))
    writers = sorted(v for v in allowed if RIG_WRITES.search(handlers[v]))
    assert not writers, writers
    # And the check can see a writer: the known ones match it and are refused.
    for verb in ("add_resource", "fire_flag", "inject_icon", "set_stride", "time_skip", "chart",
                 "accept_quest", "consume_berry", "bridge_build", "reap_probe", "start_at_beat"):
        assert RIG_WRITES.search(handlers[verb]) and verb not in allowed, verb


def test_no_page_writes_the_running_economy_around_the_instrument():
    for path in (ROOT / "UI").rglob("*.gd"):
        if path.name == "QuantumInstrumentInput.gd":
            continue
        text = _code(path.read_text(encoding="utf-8", errors="replace"))
        assert not re.search(r"BalanceService\.(apply_patch|reset|load)", text), path.name
