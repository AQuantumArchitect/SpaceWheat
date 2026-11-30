# Closed Demos checkpoint

This offline check covers the authored Millwright lesson from the three-biome
Demos opening. The packet carries the build-bound bundle digest, wallet, known
words, ordered register axes, dense row-major complex values, and the held or
settled obligation. All loaders validate the packet before creating scratch
state. The prototype reads and writes only explicit test paths.

The native ledgers are built from the matching host control. The Godot import
uses a native save at the same lesson. The standalone Unreal import materializes
the stage through its native verbs before applying the common values. These
controls scope the rehearsal to this single contract. General save conversion
and the player's Continue menu do not use this format.

From the Godot project, capture the two ordinary-play control states with
`python tools/campaign/checkpoint_control.py <scratch-dir>`. Enter the
headless Godot tools with the verified SHA-256 of the Unreal
`gameplay-bundle.json` and an explicit output path.

```text
godot --headless --script tools/campaign/export_millwright_checkpoint.gd -- HELD.tres SHA GODOT_HELD.json
godot --headless --script tools/campaign/import_millwright_checkpoint.gd -- UNREAL_SETTLED.json SHA SETTLED_CONTROL.tres RETURNED.tres
python tools/campaign/checkpoint_control.py OUT --resume RETURNED.tres --packet UNREAL_SETTLED.json
```

For the reverse trip, Unreal exports its held packet using `swcheckpoint`.
Import it against `HELD_CONTROL.tres` and run the same Godot control command.
That plays the delivery and claim with normal keyboard input and writes a
settled save. Export the save and pass the resulting packet back to the
standalone Unreal tool.

Both trips compare the fixed trade's wallet delta, one settlement, Wayfinding,
and refusal of a second delivery. The ordered axes and density are compared
at the import boundary. The readback checks produced differences under
`1.2e-16` per density component.

## Opening observation

Run `godot --headless --script tools/campaign/observe_opening.gd` with a fresh
user-data directory. The probe presses Explore and Strike, observes the first
terminal, waits five seconds, and appends one axis in the isolated graph.
The Semantica4 reader compares the selected observation against the standalone
Unreal `swfieldcheck --opening-edit` output and writes a pinned Hive fixture.
Register identity is tested within the session.
