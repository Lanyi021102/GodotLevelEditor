# 液态玻璃界面验证

日期：2026-12-02。Godot 4.7.1，macOS / Metal。测试使用独立工程副本。

## 视觉范围

顶部一级与二级导航，以及下方的按钮、面板、目录卡片、表格、输入框和节点图使用统一玻璃背板。Godot canvas shader 提供背景柔化、轻微边缘折射、上沿反光和柔和阴影；深色操作按钮继续使用可读白字。背景为窗口内的静态浅蓝／珍珠色光照层，不依赖桌面透明窗口。

保留现有布局、顺序、控件位置、内容边距、最小尺寸、宋体字号与选中字重。节点分类标题、连线、端口、网格及实色身份标签保持。材质只绘制在控件后方，文字、图标、端口及 SubViewport 内的素材预览不应用玻璃过滤。原生提示框／菜单的最外层继续完整绘制不透明浅色背景，以保留此前黑边修复。

设计参考：[Apple Materials](https://developer.apple.com/design/human-interface-guidelines/materials)。本项目为 Godot 内的液态玻璃风格实现。

## 检查

| 检查 | 结果 |
|---|---|
| Headless 专项 | 23 项，0 失败 |
| Metal 原生渲染专项 | 24 项，0 失败 |
| 作者内容对比 | 50 份场景／资源／配表／脚本一致 |
| 中英 Wiki 检查 | 48 页、3172 个本地链接，0 错误 |

检查覆盖全部主要页面切换、导航悬停与快速切换后的命中范围、原生文字材质保持、NPC 标签保留、节点子控件与端口数量、图节点位置／连线／数据保持、网格保持、临时控件释放背板 RID、面板移出窗口后的样式恢复与重新进入后的绑定、素材预览隔离及弹窗浅色边角。实际截图已人工核对文字、颜色及布局。

检查不进行作者作品保存。图检查只创建内存中的临时任务图，并恢复原图。原生退出有 debugger 未附加、场景树绝对路径访问和 1 个 ObjectDB 泄漏提示，保留在日志中；不将其描述为无警告退出。本次没有新增用户可见名称或变更技术 ID。

```sh
/Applications/Godot.app/Contents/MacOS/Godot --headless --path <isolated-project> --editor -- --liquid-glass-test --capture-dir=<output>
/Applications/Godot.app/Contents/MacOS/Godot --path <isolated-project> --editor -- --liquid-glass-test --capture-dir=<output>
```

## 实际画面

![工作台](workspace.png)

![关卡浏览](levels.png)

![NPC 目录](npcs.png)

![台本](dialogue.png)

![任务图](task_graph.png)
