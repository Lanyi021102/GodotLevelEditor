GodotLevelEditor 0.5.0

- **制作助手**：连接本机 Codex 或模型 API，读取当前任务／关卡图，提出节点、连线和任务草稿；确认后应用，并可放置已有 NPC 与机关素材。
- **液态玻璃界面**：统一导航、面板、目录卡片、表格和节点图背景，保留现有布局、字体与编辑操作。
- 继续包含白盒法线轴、切面、地形、载具、玩家预设与演出工具。

下载 **GodotLevelEditor-0.5.0.zip**，使用 Godot 4.7.1 标准版。关闭 Godot 后替换工程内的 `addons/godot_level_editor`，保留自己的 `content/`，重新导入并启用 GodotLevelEditor。安装包不含作者地图和个人配表，附 SHA-256 校验文件。制作助手需要本机 Codex 登录，或自行配置模型 API。

已知边界：macOS 的 Godot 4.7.1 在首次切换渲染器并自动重新导入纹理时，可能报告 progress dialog / message queue 错误；完成导入后重新打开编辑器再操作。Windows 的制作助手进程连接尚未实机验证。检查中仍观察到编辑器退出时的 debugger 解绑提示。详情见[发布验证](https://github.com/Lanyi021102/GodotLevelEditor/blob/plugin-v0.5.0/docs/qa/release_0_5_0/validation.md)。

---

- **Authoring Assistant**: connect local Codex or a model API, inspect the active task/level graph, propose nodes, connections and task drafts, then apply reviewed changes or place existing NPC/mechanism assets after confirmation.
- **Liquid glass interface**: unified navigation, panels, cards, tables and graph backgrounds while preserving layout, fonts and editing behavior.
- Retains whitebox normal axes, face cuts, terrain, vehicles, player presets and performance tools.

Install **GodotLevelEditor-0.5.0.zip** in Godot 4.7.1 Standard. Close Godot, replace `addons/godot_level_editor`, preserve your `content/`, then reopen, import and enable GodotLevelEditor. Author maps and personal workbooks are excluded. A SHA-256 checksum is included. The assistant requires local Codex login or your own model API connection.

Known limitations: Godot 4.7.1 on macOS may report progress-dialog/message-queue errors when switching renderers and automatically reimporting textures. Finish importing and reopen the editor before editing. The assistant's Windows process connection has not been tested on hardware. Debugger-detachment messages can occur during editor shutdown. See the [verification record](https://github.com/Lanyi021102/GodotLevelEditor/blob/plugin-v0.5.0/docs/qa/release_0_5_0/validation.md).

[中文 Wiki](https://lanyi021102.github.io/GodotLevelEditor/) · [English Wiki](https://lanyi021102.github.io/GodotLevelEditor/en/)
