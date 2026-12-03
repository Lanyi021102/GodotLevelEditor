# Changelog

## 0.5.0 — 2026-12-03

- Release the Authoring Assistant: connect local Codex or a model API, inspect graphs, propose node edits, create task drafts and place existing NPCs/mechanisms after confirmation.
- Release the liquid glass interface for navigation, panels, cards, tables and graph backgrounds, preserving layout and native editing.
- Keep maps, workbooks and task graphs in the host project. The installation ZIP contains only the addon, built-ins and empty template.

Download [release 0.5.0](https://github.com/Lanyi021102/GodotLevelEditor/releases/tag/plugin-v0.5.0). See [release verification](../qa/release_0_5_0/validation.md) for actual results and known limitations.

## Authoring assistant · 2026-12-02

Use the floating chat to inspect, locate and edit task and persistent level graph nodes. The assistant connects to local Codex or a model API and previews tasks, nodes and scene instances before applying them. See the [authoring assistant guide](guides/assistant.md).

## Liquid Glass interface · 2026-12-02

The top navigation and the lower buttons, panels, cards, lists and node graphs now share softened glass backgrounds, edge highlights and subtle refraction. The overall layout, fonts, control positions, identity colors and editing actions stay the same. See the [actual interface and validation](../godot_level_editor_suite/liquid_glass_2026-12-02/validation.md).

## 0.4.0 (2026-12-01)

- **Normal Axes** aligns the manipulator with the selected face, so sloped faces can be pushed and pulled along their normals.
- **Cut Face** splits a whitebox face and creates a movable edge. Edit each side separately and save the cut with the scene.

See the [level guide](guides/levels.en.md) and [verification record](../level_editor/face_controls_2026-12-01/validation.md).

## 0.3.0 (2026-11-24)

This release brings together the earlier authoring and playtesting preview with whitebox terrain, player 3C presets, vehicle presets and the performance timeline. It includes native viewport measurement, per-instance NPC conversations, task execution feedback, sky thumbnails and Excel workbook conflict handling. The installation ZIP contains the addon, built-in assets and the empty template; authored maps, personal models and workbooks remain in the development project. Install `GodotLevelEditor-0.3.0.zip` with Godot 4.7.1 and preserve your `content/` folder when updating.

## Performance timeline (2026-11-24)

Capture shots from the native 3D viewport, stage NPC movement and animation, and scrub through the result. Persistent level graphs and task graphs can trigger performances. See [Performance timeline](guides/levels.md#performance).

## Whitebox terrain (2026-11-24)

Place peaks, draw rivers and drag out plateaus in the native viewport. Nearby peaks can form a ridge with an editable saddle. Terrain controls save with the level. See [Draw terrain](guides/levels.md#terrain).

## Vehicle presets (2026-11-24)

Quick Add offers a kart, motorcycle and hovercraft. Use the Inspector to edit the model, driving, animations and camera, then save a reusable preset. See [Vehicle presets](guides/vehicles.md).

## Player 3C presets (2026-11-24)

The **玩家** page edits ability switches, camera, keyboard and gamepad input, and animation clips. Save or duplicate a preset, select it in **关卡 → 关卡编辑**, and press F6. See [Player 3C presets](guides/player.md).

## 0.2.0-preview — Authoring and playtesting (2026-11-19)

Start or resume a map from Workspace, measure whitebox geometry in 3D, filter built-in or personal assets, and add a task directly from an event row. A placed behavior NPC can take part in dialogue. Task graphs show their level, task, workbook and recent execution or waits. Workbook saves preserve author columns and extra sheets and detect external changes. Sky previews light the same whitebox scene.

Try the [button and door](tutorials/button-door.md#wire-button) and [conversation and task](guides/npc-samples.md#first-conversation-task) exercises in a new project.

## 2026-11-17 — Plugin structure workflow regression fixes

My Levels browses real scene files while maps retain native saving and F6; Level Editing provides persistent logic. Fixes cover Save As identity/registration, indexed destination replacement, saved thumbnails, personal copies of built-in NPCs/mechanisms, NPC scene/import locations and generated collision dimensions, inherited sky references, save-time reference refresh and HDRI retry after cancellation. See the [scope and actual checks](../qa/structure_2026-11-17/validation.md).

## 2026-11-17 — Restore Level secondary navigation

The Level page restores **我的关卡** (My Levels) and **关卡编辑** (Level Editing). Browse real `.tscn` files, search, open, locate or create an inherited map from the template. Switching pages preserves unsaved graph edits and UndoRedo. Native saves, moves and deletions update the browser. See the [guide](guides/levels.md) and [browser checks](../godot_level_editor_suite/level_browser_2026-11-17/validation.md); the [earlier single-entry checks](../godot_level_editor_suite/level_navigation_2026-11-17/validation.md) remain as historical evidence.

## 2026-11-17 — Complete addon and native scenes

The addon, built-ins and runtime components are grouped under `addons/godot_level_editor/`; author content is under `content/`. Project Excel data is in `content/tables/`. All project folders use English names.

Maps use Godot's native scene tree, FileSystem, 3D viewport, save and F6, while retaining the wheel and face/edge/point tools. The separate Level page edits current-scene persistent logic. Native saves register task level IDs and native file notifications update index paths.

Activation in an empty project creates a start scene for F5 with the included player/camera/HUD. Existing main scenes and input bindings remain. Single-entry activation, MIT licensing, map-free installation ZIPs and GitHub release automation were added. See [installation](plugin-install.md) and [actual validation](../cleanup/plugin_2026-11-17/validation.md).

Chinese/English documentation and README feature screenshots are maintained alongside the current code.

## 2026-11-16 — Editor and example updates

The earlier work added rigged NPC examples, model/animation import, five independent mechanism assets, rotating-door state/curve nodes, task graph categories and ownership synchronization, free/stationary dialogue, Room triggers, native object-reference drag/drop, placement grouping, viewport selection tools, sky controls and display preferences.

Older dated entries and detailed test counts are retained in the original Chinese changelog and module records. They are historical evidence, not a blanket current-release retest claim. Removed timeline/clone/energy systems and the removed custom map-card workflow are not current features.
