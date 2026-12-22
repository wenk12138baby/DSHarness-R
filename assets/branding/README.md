# 官方品牌资源（DSH-R）

来源全部为飞牛 fnOS 上安装的官方 0.2.2-rc.5 包，**只读引用，未修改原件**：

- 矢量：`DeepSeekHarness/dsh/node_modules/@deepseek-ai/dsh-web-frontend/dist/assets/index-Ciz7DZxv.js`
- 位图：`DeepSeekHarness/ui/images/icon_256.png`

**所有者**：子智能体 brand-extract。其他子智能体只读。

## 文件清单

| 文件 | 内容 | 来源 / 生成方式 |
|---|---|---|
| `fish_logo.svg` | 鱼形（鲸鱼）logo，**只有 path，无背景色**，`fill="currentColor"` 以便随主题切换 | 从 `index-Ciz7DZxv.js` 提取常量 `FISH_LOGO_PATH`（压缩变量名 `fb`）。`viewBox="0 0 23.16 17.04"`，与同处常量 `Ca = {width:23.16, height:17.04}`（导出名 `FISH_LOGO_VIEWBOX`）逐字核对一致 |
| `icon_256.png` | 官方 256×256 launcher 位图，作对照与位图源 | 直接从 `ui/images/icon_256.png` 复制（34,065 字节，RGBA，colortype 6） |

### `fish_logo.svg` 提取细节

- path `d` 长度 **3448 字符 / 3448 字节**（纯 ASCII，无换行、无指数记数法）。
- 4 个子路径，命令集仅 `M`(4) / `C`(71) / `L`(1) / `Z`(4) → 可直接翻译成 Android
  VectorDrawable 的 `pathData`（不需要 arc/quadratic 转换）。
- 官方渲染参考（`FishLogo` 组件）：`width = size`，`height = size * 17.04 / 23.16`，
  `viewBox="0 0 23.16 17.04"`，`fill="none"`，内部单个 `<path fill="currentColor">`。
  即：**宽高比约 1.359:1，不是正方形**。

## Launcher 图标

位图来源 `icon_256.png`，用 `ffmpeg -vf scale=N:N:flags=lanczos` 生成（本机无 ImageMagick，
无可用的 Python PIL，故用 ffmpeg；未安装任何软件）。

| 密度 | 尺寸 | 文件 | 字节 |
|---|---|---|---|
| mdpi | 48×48 | `android/app/src/main/res/mipmap-mdpi/ic_launcher.png` | 3,814 |
| hdpi | 72×72 | `android/app/src/main/res/mipmap-hdpi/ic_launcher.png` | 6,732 |
| xhdpi | 96×96 | `android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` | 9,978 |
| xxhdpi | 144×144 | `android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` | 17,880 |
| xxxhdpi | 192×192 | `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` | 27,341 |

五档全部生成并覆盖了模板自带的 Flutter logo，输出为 RGBA（colortype 6，保留透明通道）。

## 自适应图标（Android 8.0+）

模板原本**没有** `mipmap-anydpi-v26/ic_launcher.xml`，本次新建：

| 文件 | 内容 |
|---|---|
| `res/mipmap-anydpi-v26/ic_launcher.xml` | `<adaptive-icon>`：background + foreground + monochrome（复用同一前景矢量） |
| `res/drawable/ic_launcher_foreground.xml` | 108dp VectorDrawable，viewport 108×108；`<group>` 缩放 **2.2954×** + 平移 `(27.42, 34.44)`，实际鱼形占 **53.16×39.11 dp** |
| `res/drawable/ic_launcher_background.xml` | `<shape>` 纯色 `#FBFBFB` |

**安全区计算**：自适应图标安全圆直径 66dp（108dp 画布）。
按 logo 宽高比 23.16/17.04，令 `w*sqrt(1+(1/1.35902)^2) = 66` 解出 `w = 53.16dp`，
`h = 39.11dp`，`scale = 53.16/23.16 = 2.2954`，居中平移 `(108-53.16)/2 = 27.42`、
`(108-39.11)/2 = 34.44`。鱼形完整落在 66dp 安全圆内（约 **0.49×** 画布宽度，
符合任务要求的「约 0.55 倍」量级且不越界）。

**前景墨色 `#2D3139`**：用纯 Python（zlib+struct）解码 `icon_256.png` 后统计不透明暗色像素
得到的众数色（#2D3139 470 次 / #2C3038 306 次……），即官方标记的墨色。

**背景色 `#FBFBFB`**：同一解码统计的不透明像素最高频色（3091 次）。
注意：`icon_256.png` 的**四个角点全部是 `(0,0,0,0)` 全透明**（圆角外留白），
alpha bbox 为 `(7,7)-(248,248)`，角部半径约 43px 处起才是实心——
所以「角点色」在本图上是透明而非品牌底色；品牌底色按其主导不透明色取 `#FBFBFB`（近白），
与官方图标「白底 + 深墨鱼形」的观感一致。

> 说明：任务描述里写「背景色用官方品牌底色（从 icon_256.png 的角点色判断）」。
> 实测角点为全透明（PNG 带圆角遮罩），无法从角点取色；故按不透明像素众数取近白 `#FBFBFB`，
> 若设计侧需要品牌深色底，可改用 `#2D3139` 并将前景改白（当前未采用）。

## 复现命令

```bash
SRC=DeepSeekHarness/dsh/node_modules/@deepseek-ai/dsh-web-frontend/dist/assets/index-Ciz7DZxv.js
grep -oE 'fb="M[^"]+"' "$SRC" | sed -E 's/^fb="//; s/"$//' > /tmp/logo_path.txt
# 再按本文件「提取细节」包成 <svg viewBox="0 0 23.16 17.04"><path d="..." fill="currentColor"/></svg>

for spec in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  d=${spec%%:*}; s=${spec##*:}
  ffmpeg -y -i assets/branding/icon_256.png \
    -vf "scale=${s}:${s}:flags=lanczos" -pix_fmt rgba \
    android/app/src/main/res/mipmap-$d/ic_launcher.png
done
```

## 待确认 / 风险

- `icon_256.png` 自带透明圆角，Android 8.0 以下直接用这张位图会**重复圆角**
  （系统再裁一次可能露出白边）。若要严格贴合，应另出一版无圆角满幅位图。**〔待确认〕**
- 自适应图标前景用了 `#2D3139` 固定墨色，深色模式/主题化（monochrome）下由系统着色，
  已同时挂到 `monochrome`，Android 13+ 主题图标可正常取用。
- `fish_logo.svg` 的 `fill="currentColor"` 在 Flutter 侧需要 `flutter_svg` 的
  `colorFilter` 或 `SvgPicture(..., colorFilter:)` 才能生效；在原生 `<img>` 里
  `currentColor` 不会继承（SVG 作为图片加载时无 CSS 上下文），使用时需内联或显式着色。
