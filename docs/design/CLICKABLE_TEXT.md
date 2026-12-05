# Clickable text

- **LINK** goes somewhere. Show link-coloured, underlined text and a pointing
  hand. Use the shared BBCode URL handler for links within rich text.
- **ACTION** does something. Show a bordered, filled chip with hover, focus
  and pressed states.

Choose the kind based on the next click. Whole-control targets use
`ClickableText` and receive the pointer within their own bounds. Keep the
existing activation edge and routing when migrating a control. The quest toast
uses LINK to open its destination or travel there and ACTION for dismissal or
cancellation. Quest selection and the existing [R] Accept control keep their
confirmation behavior.

## Follow-on migrations

- [ ] Act filament and objective banner (`ActFilament`, `ObjectiveSpotlight`)
- [ ] Contract chip (`ContractChip`)
- [ ] Resource counters (`ResourcePanel`, watch-only)
- [ ] FPS chip (`FpsDisplay`)
- [ ] Action bar chips (`ActionPreviewRow`)
- [ ] Selection rows (`SelectionButtonRow`, `ModeSelectionRow`,
  `ToolSelectionRow`, `MenuSelectionRow`, `ClockSpeedRow`,
  `MultiSelectToggle`, `ReapButton`)
- [ ] Bubbles and plots (`PlotTile`, `QuantumField3D` orbs)
- [ ] Menus and panels (`EscapeMenu`, `ControlsOverlay`, `QubitAtlasOverlay`,
  `QuestBoard`, `InspectorOverlay`, `MapMetaOverlay`, `Surface`)
- [ ] Arc rows in `ControlsOverlay` and `QuestBoard`

Check pointer and touch behavior against the [mouse parity audit](MOUSE_PARITY_AUDIT.md).
