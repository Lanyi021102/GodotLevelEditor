# 0.5.0 发布验证 · 2026-12-03

## 范围

在 3f5fa89 的当前源码上发布制作助手与液态玻璃界面，插件版本提升为 0.5.0。生产逻辑未因这次复测改写。作者地图、配表与个人资源不进入安装 ZIP；原有工作区作品不被测试保存。

## 制作助手复测

使用完整作者工程的独立副本，补全其测试关卡引用的根目录场景和 tools 脚本，沿用本机已导入资源。固定模型回复，不调用付费模型。原始专项脚本仅在临时副本中增加状态诊断打印，没有删除或放宽断言：

- Headless：21 项，0 失败。
- Metal Forward+：23 项，0 失败。确认前不放置、确认后 NPC／机关的所有权与坐标、原生手选位置与点击放置均通过。
- 上次源码同步的 5 项放置失败在此次完整副本、导入后重新打开的环境中没有重复。保留上次历史记录，不把本次复测解释为修复了一个已定位的生产代码问题。

## 已知边界

首次从兼容渲染切到 Metal Forward+ 并自动重新导入纹理时，Godot 4.7.1 曾报告 progress dialog / message queue 错误。因此本版不宣称空工程首次图形导入全程无错误。重新打开已导入的完整副本可以完成上述图形专项。

编辑器退出仍有 debugger 解绑及场景树绝对路径访问提示。Windows 制作助手的进程连接未做实机验证。当前新增与沿用名称符合共同命名约定，稳定 ID、图协议和用户资源路径未修改。

## 0.5.0 安装包与文档

- `python3 tools/release/build.py --version 0.5.0 --godot /Applications/Godot.app/Contents/MacOS/Godot` 生成约 104.8 MiB 的插件 ZIP，含 601 份清单文件；文件哈希与包目录边界检查通过。
- `python3 tools/release/verify.py dist/GodotLevelEditor-0.5.0.zip --godot /Applications/Godot.app/Contents/MacOS/Godot --output dist/release_0_5_0/verification` 通过：首次安装 56 项、覆盖更新 49 项，均 0 失败；升级保留 4 份用户工程文件；空工程默认 F5 与实际玩家移动、相机、HUD、13 个 NPC 和 5 种机关加载检查通过。结果见 installation-summary.json。
- 本次安装包验证为 headless，独立的图形专项结果见上文，不将它表述为完整安装包 `--visual` 通过。
- 双语 Wiki 严格构建、48 页的链接／图片／搜索检查通过；README、版本记录、发布步骤与安装文件名已同步 0.5.0。

![Metal 图形专项中的制作助手确认窗口](assistant-visual.png)
