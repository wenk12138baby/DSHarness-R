# 主题令牌（lib/theme）

把官方 `@deepseek-ai/dsh-client-ui-theme` 的 `--dsw-static-*` / `--dsw-alias-*` CSS 变量
翻译成 Dart 常量，提供浅/深两套 `ThemeData`。

**所有者**：子智能体 theme-tokens（`dsw_tokens.dart` / `dsw_theme.dart`）；
`dsw_icons.dart` 的图标清单与像素验证由子智能体 dev-icons-extract 维护。其他子智能体只读。

## 三个文件

| 文件 | 用途 |
|---|---|
| [dsw_tokens.dart](dsw_tokens.dart) | 93 个颜色令牌（`DswTokens` 抽象类 + `DswLightTokens` / `DswDarkTokens` 两个实现），另有圆角、间距、线宽、动效、字号等几何/排版常量。每个令牌注释里写明来源 CSS 变量名与原始值。 |
| [dsw_theme.dart](dsw_theme.dart) | `buildDswTheme(Brightness)` → Material 3 `ThemeData`，含 `ColorScheme`、`TextTheme`、按钮/输入框/卡片/开关/Tab 等组件主题。 |
| [dsw_icons.dart](dsw_icons.dart) | 54 个官方图标，用 `Path` + `CustomPainter` 复刻；`DswIcon` 组件按 `IconTheme` 颜色绘制。其中 29 个是**官方 web 侧边栏实际引用**的图标，常量名与官方组件名逐字对应（见下表）。 |

## 用法

```dart
final t = DswTokens.of(Brightness.light);          // 取令牌
MaterialApp(
  theme: buildDswTheme(Brightness.light),
  darkTheme: buildDswTheme(Brightness.dark),
  themeMode: ThemeMode.system,
);
DswIcon(DswIcons.settings, size: 20, color: t.textSecondary);
```

## 注意

- 主按钮/主色填充上的文字请用 `t.textOnPrimaryFill`（浅色白字、深色深字），
  不要用恒白的 `t.textOnColor`，否则深色模式下白底白字。
- 令牌是常量快照，不跟随系统字体缩放；需要放大正文请自行乘 `MediaQuery.textScaler`。

## 图标清单（官方 web 侧边栏）

**铁律**：App 里侧边栏的图标必须全部用 web 端官方的，一一对应。下表左侧是官方
`@deepseek-ai/dsh-client-ui-*` 源码里 `grep` 出来的组件名，Dart 常量名就是它的
camelCase（`IconAppsAddOutlineRegular` → `DswIcons.appsAddOutlineRegular`）。

数据来源（全部从构建产物/已装包反推，安装目录里没有 `dsh-client-ui-primitives` 源码）：

- `Vw` 图标表：`dsh-web-frontend/dist/assets/index-Ciz7DZxv.js`（102 个 `{size, svg(stroke)}` 对象，
  `ICON_SYMBOLS` 由它生成 `<symbol>`，`stroke-width` 由 `ICON_REGULAR_STROKE=1` / `ICON_MEDIUM_STROKE=1.3` 注入）。
- `brainOutlineRegular`：官方 `dsh-mnemon` 包的内联组件 `Pc`（`lib/client.js`），不在 `Vw` 里。
- `marketLogo`：官方 `dshmarket` 的 `MarketLogo`（`market-mark.ts`），8 块 3.3×3.3 圆角块 + 空格角外一块 9° 旋转的插入块。

**像素验证**：`90-临时/dshr-icons-official/verify_dart.mjs` 直接解析本目录 `dsw_icons.dart` 里的
Path 函数 → 还原成绘制指令 → sharp 渲染 512×512 → 与官方 SVG 逐像素比对。当前 54/54 全部通过，
最大平均像素差 **0.0324/255**（远优于 0.5 的门槛）。重新跑：

```bash
cd "<图标生成脚本目录>"
node verify_dart.mjs "lib/theme/dsw_icons.dart"
```

官方 SVG 原件已按 Dart 常量名导出到 `90-临时/dshr-icons-official/svg/<常量名>.svg`。

| 官方组件 / 来源 | 用途 | 在 bundle 哪里找到 | Dart 常量 | 像素差 |
|---|---|---|---|---|
| `appsAddOutlineRegular` | 工具区「更多」入口（官方 `PanelMoreMenu`，SidebarRoot.tsx:136） | `Vw`（经 `rb()` 工厂，`apps-add-outline`） | `DswIcons.appsAddOutlineRegular` | 0.0000 |
| `pluginPinwheelOutlineRegular` | 工具区「插件」面板图标（PluginsPanelIcon.tsx） | `Vw`（index-Ciz7DZxv.js） | `DswIcons.pluginPinwheelOutlineRegular` | 0.0106 |
| `clockOutlineRegular` | 工具区「自动化任务」面板图标（TaskManagerIcon.tsx） | `Vw` | `DswIcons.clockOutlineRegular` | 0.0008 |
| `brainOutlineRegular` | 工具区「记忆系统」面板图标（dsh-mnemon `Pc` 内联 SVG） | `dsh-mnemon/lib/client.js` 内联 `Pc`（不在 Vw） | `DswIcons.brainOutlineRegular` | 0.0065 |
| `marketLogo` | 工具区「插件市场」面板图标（dshmarket `MarketLogo`） | `dshmarket/client/client.js` `market-mark.ts`（不在 Vw） | `DswIcons.marketLogo` | 0.0002 |
| `panelLeftOutlineRegular` | 收起/展开面板（SidebarRoot.tsx:301、HeaderLeadingControls.tsx:43） | `Vw` | `DswIcons.panelLeftOutlineRegular` | 0.0000 |
| `newChatOutlineMedium` | 新会话按钮图标（展开态，SidebarRoot.tsx:396） | `Vw`（medium 变体，几何同 regular） | `DswIcons.newChatOutlineMedium` | 0.0036 |
| `settingsOutlineMedium` | 设置入口 / 设置页头（SettingsRoot.tsx、AccountMenu.tsx） | `Vw`（medium 变体，几何同 regular） | `DswIcons.settingsOutlineMedium` | 0.0036 |
| `userOutlineMedium` | 账号头像占位（AccountAvatar.tsx:18，无头像时） | `Vw`（medium 变体，几何同 regular） | `DswIcons.userOutlineMedium` | 0.0000 |
| `ellipsisOutlineMedium` | 账号区「更多」横向省略号（AccountMenu.tsx:70） | `Vw`（medium 变体，几何同 regular） | `DswIcons.ellipsisOutlineMedium` | 0.0000 |
| `slidersTwoOutlineRegular` | 工作区标题行「视图选项」推子（WorkspaceBrowser.tsx:198） | `Vw` | `DswIcons.slidersTwoOutlineRegular` | 0.0005 |
| `projectAddOutlineRegular` | 工作区标题行「新建工作区」（WorkspaceBrowser.tsx:1310） | `Vw` | `DswIcons.projectAddOutlineRegular` | 0.0002 |
| `folderCloseRegular` | 工作区文件夹（收起，Rows.tsx:315） | `Vw` | `DswIcons.folderCloseRegular` | 0.0098 |
| `folderOpenRegular` | 工作区文件夹（展开，Rows.tsx:315） | `Vw` | `DswIcons.folderOpenRegular` | 0.0324 |
| `triangleRightFillRegular` | 工作区行展开箭头（Rows.tsx:318） | `Vw` | `DswIcons.triangleRightFillRegular` | 0.0001 |
| `pinFillRegular` | 已固定图钉（SidebarRoot.tsx:109、Rows.tsx:453） | `Vw` | `DswIcons.pinFillRegular` | 0.0012 |
| `pinOutlineRegular` | 未固定图钉（PinSession.tsx:41） | `Vw` | `DswIcons.pinOutlineRegular` | 0.0016 |
| `archiveOutlineRegular` | 归档会话（Rows.tsx:491） | `Vw` | `DswIcons.archiveOutlineRegular` | 0.0000 |
| `unarchiveOutlineRegular` | 取消归档（Rows.tsx:553） | `Vw` | `DswIcons.unarchiveOutlineRegular` | 0.0004 |
| `archiveCheckOutlineRegular` | 视图选项「仅显示已归档」（WorkspaceBrowser.tsx:169） | `Vw` | `DswIcons.archiveCheckOutlineRegular` | 0.0008 |
| `queueOutlineRegular` | 视图选项「显示已归档」（WorkspaceBrowser.tsx:168） | `Vw` | `DswIcons.queueOutlineRegular` | 0.0008 |
| `flatListOutlineRegular` | 分组方式「平铺」（WorkspaceBrowser.tsx:160） | `Vw` | `DswIcons.flatListOutlineRegular` | 0.0000 |
| `workspaceTreeOutlineRegular` | 分组方式「按工作区树」（WorkspaceBrowser.tsx:159） | `Vw` | `DswIcons.workspaceTreeOutlineRegular` | 0.0000 |
| `chevronsUpDownOutlineRegular` | 排序方式「手动」（WorkspaceBrowser.tsx:163） | `Vw` | `DswIcons.chevronsUpDownOutlineRegular` | 0.0000 |
| `closeFillRegular` | 清除搜索（WorkspaceBrowser.tsx:1277） | `Vw` | `DswIcons.closeFillRegular` | 0.0002 |
| `skillOutlineRegular` | 记忆系统「技能」面板图标（dsh-mnemon `Ru`） | `Vw` | `DswIcons.skillOutlineRegular` | 0.0082 |
| `playOutlineRegular` | 恢复自动化任务（TaskDetail.tsx:333） | `Vw` | `DswIcons.playOutlineRegular` | 0.0022 |
| `pauseOutlineRegular` | 暂停自动化任务（TaskDetail.tsx:333） | `Vw` | `DswIcons.pauseOutlineRegular` | 0.0000 |
| `archiveOffOutlineRegular` | 视图选项「隐藏已归档」（WorkspaceBrowser.tsx:167） | `Vw`（含 mask，另存 eraser） | `DswIcons.archiveOffOutlineRegular` | 0.0006 |

### 几处实现细节（改图标时必须一起看）

- **`regular` / `medium` 双变体**：几何相同的只有线宽（1 vs 1.3）。所以 `newChatOutlineMedium`、
  `settingsOutlineMedium`、`userOutlineMedium`、`ellipsisOutlineMedium` 直接复用 regular 的
  Path 函数，线宽由调用方给 `DswIcon(..., strokeWidth: DswIcons.strokeMedium)`。
  对照过 102 个图标，只有 `archive-off-outline` 和 `microphone-outline` 两对几何不同。
- **半透明填充**：`folder-open` 官方在实色 fill 之外还有一层 `opacity="0.16"` 的填充，
  存在 `DswIconData.subtlePath` / `subtleOpacity` 里单独画，不能并进 `filledPath`
  （同色叠加会明显画深）。
- **mask 挖空**：`archive-off-outline` 官方用 `<mask>` 把一条 `stroke-width=4` 的斜线从
  归档箱描边上擦掉，再在遮罩外重画斜线本体。对应 `eraserPath` / `eraserStrokeWidth` /
  `overlayStrokedPath` 三个字段，painter 里用 `saveLayer` + `BlendMode.clear` 实现。
- **evenOdd**：`unarchive-outline` 官方给的是 `fill-rule="evenodd"`，Path 必须设
  `PathFillType.evenOdd`，否则挖空区会被填实。
- **viewBox 不是 16 的**：`unarchiveOutlineRegular`（20，官方 `unarchive-outline` 就是 20）、
  `skillOutlineRegular`（17）。`DswIcon` 按 `size / viewBox` 等比缩放，无需特殊处理。
