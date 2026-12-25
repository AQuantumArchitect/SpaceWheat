def test_arc_teaching_offer_reborn_on_load_and_claimed_pair_stays_claimed(rig_boot) -> None:
    # The vocabulary loop's load contract (leg L2i): quest offers are session
    # state, so a load must REGENERATE the arc offer for every fired flag whose
    # teaching (reward pair) is not yet in known_icons — and must NOT re-offer
    # a claimed teaching (its pair is in the signature; re-offering would
    # double-teach and pump standing via save/load cycling) nor carry the
    # previous session's offers across (a stale tutorial row shadowed the one
    # live teaching on every loaded checkpoint).
    rig, _proc = rig_boot(
        prefix="sw_pytest_arc_rebirth_",
        load_slot=None,
        scenario_id="demos_normal",
        allow_resource_injection=True,
        listener_stdout="null",
        rig_log_profile="quiet",
        extra_env={"RIG_QUEUE_POLL_MS": "80"},
    )

    turn = [1]

    def step(action, **kw):
        turn[0] += 1
        return rig.run_turn(turn[0], action, timeout_s=60.0, **kw)

    def offers():
        row = step("story_offers")
        assert row.get("ok", False), row
        return row.get("story_offers", [])

    def offers_by_flag():
        return {str(o.get("source_flag", "")): o for o in offers()}

    def signature_icons():
        row = step("known_icons")
        assert row.get("ok", False), row
        return {(i.get("north", ""), i.get("south", "")) for i in row.get("icons", [])}

    def held_flags():
        row = step("active_quests", full=True)
        return [str(q.get("source_flag", "")) for q in row.get("quests", [])]

    def work_charge(flag_id, faction, channel, value):
        # 2026-08-17 reorder: village_stirs/spring_connects' arc_quest.state_predicates
        # gate on faction standing (access/trust). Driving a real delivery grind here
        # would test the market, not the load contract this test pins, so
        # grant_standing sets the channel directly. The charge pays itself.
        assert held_flags().count(flag_id) == 1, held_flags()
        gs = step("grant_standing", faction=faction, deltas={channel: value})
        assert gs.get("ok", True), gs
        # Readiness is polled by QuestManager._physics_process; give it frames.
        step("press_key", key="ESCAPE", settle_frames=30)
        assert flag_id not in held_flags(), "%s did not pay itself" % flag_id

    # Fire two TEACHING flags through the real firing path.
    for flag_id in ("village_stirs", "spring_connects"):
        fired = step("fire_flag", id=flag_id)
        assert fired.get("ok", False) and fired.get("fired", False), fired
    held = held_flags()
    assert "village_stirs" in held and "spring_connects" in held, held

    # Pay village_stirs → 💨/🔨 joins the signature (the payment IS the teaching).
    work_charge("village_stirs", "Millwright's Union", "access", 0.2)
    assert ("💨", "🔨") in signature_icons()

    save_path = rig.xdg_root / "arc_rebirth.tres"
    assert step("save_game_path", path=str(save_path)).get("saved", False)
    assert step("load_game_path", path=str(save_path)).get("loaded", False)

    # Post-load: exactly the unpaid teaching comes back, held once. The paid pair
    # must not return, and no offer leaks in from the old session.
    post = held_flags()
    assert post.count("spring_connects") == 1, post
    assert "village_stirs" not in post, post
    assert not {"village_stirs", "spring_connects"} & set(offers_by_flag()), offers()
    assert all(str(o.get("source_flag", "")) != "" for o in offers()), \
        "session offer leaked across the load: %s" % offers()
    assert ("💨", "🔨") in signature_icons()

    # The restored charge completes the ritual: work → pay → teach.
    work_charge("spring_connects", "Hearth Keepers", "trust", 0.8)
    assert ("💧", "🌊") in signature_icons()

    # And a further roundtrip re-offers neither claimed teaching — both are
    # held. new_voices (a pair-less guidance quest cascaded by village_stirs,
    # itself never completed here) legitimately DOES reappear:
    # StoryEngine._restore_arc_quests_after_load's resume-guidance pass
    # (2026-08-13) re-offers at most one such quest on load so a reloading
    # player doesn't lose the next-step nudge.
    assert step("save_game_path", path=str(save_path)).get("saved", False)
    assert step("load_game_path", path=str(save_path)).get("loaded", False)
    final_offers = offers_by_flag()
    assert "village_stirs" not in final_offers, final_offers
    assert "spring_connects" not in final_offers, final_offers
    assert not {"village_stirs", "spring_connects"} & set(held_flags()), held_flags()
    assert {("💨", "🔨"), ("💧", "🌊")} <= signature_icons()
