# Authoring assistant

Open the GodotLevelEditor workspace and click the robot icon in its lower-right corner. Godot's **Project → Tools → 打开制作助手** also opens it. Drag the title bar to move the chat and click the robot to reopen it after collapsing. It uses the workspace's Liquid Glass material and follows the UI animation preference.

![The authoring assistant above the existing task graph](../../godot_level_editor_assistant/assistant-editor.png)

## Connect a model

Open **工作台 → 界面偏好 → 制作助手设置** (Workspace → Interface Preferences → Assistant Settings), or use **Project → Tools → 制作助手设置**.

- **本机 Codex** uses your installed, signed-in Codex. The default is GPT-6.1 Sol at medium reasoning. GPT-6.2 Sol and high reasoning are also available. If the executable is not detected, enter its path.
- **模型 API** accepts an OpenAI-compatible chat endpoint and model ID. A key entered in this dialog lasts for the current editor session. The official OpenAI endpoint can also use `OPENAI_API_KEY`.

## Inspect or edit a task

1. Open the task graph or persistent level graph you want to work on. Ask why a dialogue does not play or ask the assistant to insert a two-second wait after the selected node. It uses the current draft, the owning level's instances and any existing playtest trace.
2. When it finds a concrete issue, use **定位** to select the original node. It looks for NPCs, mechanisms and rooms in the current level that already fulfill the requested role.
3. For a new task, node, NPC or mechanism, review the proposed purpose and changes. Refine the proposal in chat or choose **确认添加**. Use **确认修改** for node parameter and connection changes.
4. A new task starts as a draft in the event list and task graph. NPC and mechanism placement uses the existing asset catalog. For a proposal without coordinates, choose a position in the native 3D viewport. Use the existing save and undo actions for each graph and scene.

The assistant can inspect assets in the mechanism and NPC editors. Graph edits apply to task and persistent level graphs.

The selected provider receives your request, the relevant editor snapshot and recent conversation. Files are saved through the existing editor actions.
