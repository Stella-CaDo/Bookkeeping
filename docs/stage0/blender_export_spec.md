# CAPSULE 账本 — Blender 2.5D 美术管线与切图导出规范（Stage 0）

> **版本**：`v1.0.0`  
> **适用范围**：阶段 0 视觉基线锁定 / 阶段 3 Blender 建模与 Blender MCP 自动化出图 / Flutter 2.5D 渲染管线集成  
> **视觉基线参考**：[`docs/ui-previews/plan_a_capsule_baseline.jpg`](../ui-previews/plan_a_capsule_baseline.jpg)  
> **关联协议**：[`docs/stage0/theme_manifest_spec.md`](./theme_manifest_spec.md)、`assets/themes/capsule_light/theme_manifest.json`、`assets/themes/capsule_dark/theme_manifest.json`

---

## 1. 设计目标与视觉基线原则

「CAPSULE 账本」（分体式果冻胶囊版）采用 **“工业极简实体硬件 × 2.5D 五层三明治实时物理合成”** 的混合渲染方案：
- **静态高质感光学与工业结构**（悬浮金属翻牌机头、透明 PMMA 亚克力柱管、哑光 ABS 旋钮控制面板、厚壁透明接盘、柔光棚投影）由 **Blender Cycles** 在严格正交视角下离线预渲染导出为高精度透明通道 PNG。
- **动态物理交互元素**（6 色磨砂果冻胶囊、固定账单磨砂封存块、垂挂超支吊牌、旋转扭蛋圆钮）由 **Flutter + Forge2D** 在实时 60–120 FPS 下驱动，穿插于管背与管前玻璃之间，形成“胶囊真实装在透明亚克力管与托盘内”的拟物深度感。
- **文本与原生 UI**（翻牌数字、金额、分类标签、吊牌字样、底部按钮、手势热区）完全由 Flutter 原生矢量排版渲染，保证任意 DPI 下锐利清晰、支持中/日双语与动态主题切换。

---

## 2. 2.5D 五层三明治渲染架构（L0 – L4）

主舞台所有视觉元素严格按从底到顶的 5 层栈（`Stack`）进行合成，任何层间穿插关系均不可颠倒：

```mermaid
flowchart TB
    L4["L4 原生交互控件层<br/>顶栏 / 翻牌数字 / 旋钮手势与圆钮 / 分类标签与数字窗 / 封存与吊牌文字 / 底部 CTA"]
    L3["L3 亚克力前壁高光与刻度遮罩层（IgnorePointer）<br/>管前玻璃高光 l3_tube_front_glass / 刻度线 l3_scale_ticks / 接盘前挡板 l3_tray_front_glass"]
    L2["L2 实时 2D 物理层（Forge2D + CustomPainter）<br/>6色果冻胶囊精灵 / 磨砂固定账单封存块 / 垂挂超支吊牌（钟摆关节）"]
    L1["L1 机台与管背静态层（预渲染 RGBA PNG）<br/>机台底座与悬浮机头 l1_machine_back / 单管背壁 l1_tube_back / 端盖 / 旋钮底座 / 接盘背壁 l1_tray_back"]
    L0["L0 环境底色层（Flutter 原生着色）<br/>纯色/微渐变摄影棚背景 Light #F7F7F9 / Dark #0E0F12"]

    L4 --> L3 --> L2 --> L1 --> L0
```

### 2.1 分层规格详表

| 层级 | 名称 | 渲染方式 | 混合模式 | Alpha 要求 | 交互/裁切规则 | 关键资产 / 组件 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **L0** | 环境底色层 | Flutter 原生 `DecoratedBox`（纯色 + 中心微弱径向柔光） | `SrcOver` | 不透明（100%） | 全屏背景，不拦截手势 | `palette.background`（Light `#F7F7F9` / Dark `#0E0F12`） |
| **L1** | 机台与管背静态层 | Blender 离线预渲染 PNG（含烘焙环境光遮蔽与柔和外投影） | `SrcOver` | Straight RGBA，带软边缘柔和阴影 Alpha | 支撑主舞台结构；管背支持水平滚动复用 | `l1_machine_back.png`（及模块化拆分件）、`l1_tube_back.png`、`l1_rack_cap_left/right.png`、`l1_knob_base.png`、`l1_tray_back.png` |
| **L2** | 实时 2D 物理层 | Flutter `CustomPainter` 驱动 Forge2D 刚体精灵图（静止 `500ms` 自动休眠） | `SrcOver`（单胶囊微动态底影可用 `Multiply` 12% 透明） | Straight RGBA，无背景杂边 | **分区双裁切（Dual ClipRect）**：仅在“管内腔区域”与“托盘内腔区域”可见；穿过旋钮面板内部出料道时自动被裁切遮蔽 | `sprites/capsule_<color>_01..03.png`、`l2_escrow_block.png`、`l2_overspend_tag.png` |
| **L3** | 亚克力管前壁高光/刻度遮罩层 | Blender 离线预渲染 PNG + 丝印刻度图 | `SrcOver`（Dark 轮廓微光可选叠一层 `Screen` 15%） | 管体中央核心区 Alpha 严格 `<= 6%`，仅边缘高光、菲涅尔反射与刻度不透明 | 强制包裹 `IgnorePointer`，绝不阻断 L2/L4 手势；与 L1 管背按同一滚动偏移量同步平移 | `l3_tube_front_glass.png`、`l3_scale_ticks.png`、`l3_tray_front_glass.png` |
| **L4** | 原生交互控件层 | Flutter 原生 Widget + 独立旋转圆钮精灵 | `SrcOver` | 旋钮圆钮 `knob_dial.png` 为 Straight RGBA | 承接全部点击、滑动、旋钮转动、长按、模态抽屉手势；文字始终在最顶层清晰可读 | 顶栏、`TopSplitFlapHeader` 数字窗、`knob_dial.png`、分类与余量框、封存/吊牌实时文案层、底部胶囊按钮 |

### 2.2 出料遮蔽（Drop Chute Occlusion）关键技巧
当用户拧动旋钮触发 `DispenseCapsuleEvent` 时：
1. 管内底部胶囊在管体局部坐标 `Y = dispenseNozzleOffsetY`（`292 pt`，即管底阀口处）被吸入并下移离开管内裁切区（`tubeClipRect: Y ∈ [204, 496]`）。
2. 中间 `Y ∈ [500, 614]` 为不透明哑光旋钮控制面板，**L2 裁切区在此区间断开**（或由不透明面板层盖住内部管道），胶囊仿佛真实穿过机器内部通道。
3. 延迟 `60–90 ms` 后，同色胶囊刚体在接盘上方入口（`Y = 634 pt`，`X = tubeCenterX(i)`）获得初速度 `(vx ∈ [-0.8, 0.8], vy = +4.5 m/s)` 弹入接盘裁切区（`trayClipRect: Y ∈ [632, 704]`），与盘内已有胶囊碰撞回弹并被 `l3_tray_front_glass.png` 包裹在玻璃盘内部。
4. 点击托盘中胶囊撤销（`UndoCapsuleEvent`）时，胶囊脱离 `trayClipRect` 升至全屏临时飞回层（位于 L3 与 L4 之间），沿贝塞尔弧线弹性飞回原分类管口并重入物理堆叠。

---

## 3. Blender Cycles 工程硬参数与坐标换算体系

### 3.1 逻辑画布与标准渲染分辨率

| 参数项 | 数值 | 说明 |
| :--- | :--- | :--- |
| 逻辑参考画布（Logical Canvas） | `390 × 844 pt` | iOS / Flutter 基准逻辑坐标，对应 `theme_manifest.json` 的 `referenceCanvas` |
| 母版渲染倍率（Master Scale） | `@3x`（`scaleFactor = 3.0`） | 所有切图统一按 `@3x` 输出高精度母版，确保超视网膜屏幕边缘零锯齿 |
| 全屏母版像素分辨率 | `1170 × 2532 px` | `390×3 = 1170`，`844×3 = 2532`；像素宽高比 `1:1` |
| 视觉比例说明 | 兼容 `9:19.48` 全屏 | 基线预览图 `plan_a_capsule_baseline.jpg`（`1530×2720`, 9:16）用于材质、配色与光影对标；实际工程切图严格锁定 `390×844` 网格 |
| 导出格式与色彩位深 | PNG, 8-bit RGBA（中间合成用 16-bit OpenEXR） | 色彩空间 `sRGB`，**禁用** PNG 嵌入异构 ICC Profile；Alpha 导出为 Straight（Unassociated）或按 Flutter 规范统一去黑边 |

### 3.2 正交相机（Orthographic Camera）硬参数

为保证 **6 根管体复用同一张单管素材** 且 **水平滑动超过 6 个分类时零透视错位**，Blender 场景**严禁**使用透视相机（Perspective），必须使用 **0° 正面正交相机**：

- **Blender 单位制**：`Metric`，`Unit Scale = 1.0`
- **物理比例锚定**：`1 logical pt = 0.001 m (1.0 mm)`（即 `1 @3x px = 0.3333 mm`）
  - **合理性校验**：在此比例下，管体直径 `54 mm`、亚克力壁厚 `2.5 mm`、管内腔净宽 `49 mm`、胶囊物理直径 `23 mm`（半径 `11.5 mm`），双列错位堆叠宽 `46 mm < 49 mm`（留 `3 mm` 物理间隙），不仅与真实桌面小型扭蛋机尺寸吻合，更让 Cycles 的 `Subsurface Scattering` 与 `Volume Absorption` 物理衰减参数完全符合现实光学规律。
- **主场景全幅相机参数（`Cam_Master_390x844`）**：
  - `camera.data.type = 'ORTHO'`
  - `camera.data.sensor_fit = 'VERTICAL'`
  - `camera.data.ortho_scale = 0.844`（对应 `844 pt = 0.844 m`；水平可视宽度自动为 `0.844 × (390 / 844) = 0.390 m`）
  - `camera.location = (0.0, -2.000, 0.0)`（位于 `-Y` 轴 2 米处正视机台）
  - `camera.rotation_euler = (math.radians(90.0), 0.0, 0.0)`（严格 `0°` 水平正射，无任何俯仰或偏航角）
  - `camera.data.clip_start = 0.1`，`camera.data.clip_end = 10.0`
- **单部件紧裁切子相机规则（`Cam_Slice_*`）**：
  - 导出独立资产（如单管、旋钮、单颗胶囊、吊牌）时，直接新建局部正交相机对准目标部件几何中心 `(X_c, Z_c)`：
  - 若目标切图尺寸为 `W_pt × H_pt`（像素 `W_px = W_pt × 3`，`H_px = H_pt × 3`）：
    - 设置场景渲染分辨率为 `(W_px, H_px)`
    - 设置 `sensor_fit = 'AUTO'`，则 `ortho_scale = max(W_pt, H_pt) * 0.001`
    - 由此保证每个独立资产的 **像素密度与主场景完全锁定为 `3.0 px / mm`**，拼装回 Flutter 时零缩放偏差！

### 3.3 四套坐标系精确换算公式

1. **Flutter 逻辑坐标 `(x_pt, y_pt)` ↔ 母版像素 `(x_px, y_px)`**：
   ```text
   x_px = x_pt * 3.0
   y_px = y_pt * 3.0
   ```
2. **Flutter 逻辑坐标 `(x_pt, y_pt)` ↔ Blender 世界坐标 `(X_b, Y_b, Z_b)`（单位：米 `m`）**：
   ```text
   X_b = (x_pt - 195.0) * 0.001
   Z_b = (422.0 - y_pt) * 0.001
   ```
   - 深度轴 `Y_b` 约定（`-Y` 面向相机，`+Y` 远离相机）：
     - `L4` 旋钮旋脊最前端：`Y_b ∈ [-0.036, -0.024]`
     - `L3` 亚克力管前壁 / 接盘前挡板：`Y_b ∈ [-0.027, -0.001]`
     - `L2` 胶囊 / 封存块 / 吊牌物理中心面：`Y_b = 0.000`（实体前后范围 `[-0.014, +0.014]`）
     - `L1` 亚克力管背壁 / 机身主体壳体：`Y_b ∈ [0.000, +0.054]`
     - `L0` 阴影捕捉/棚拍背景墙参考面：`Y_b = +0.068`（仅用于间接光反弹与 Shadow Catcher，出图时隐藏实墙背景）
3. **Flutter 逻辑坐标 ↔ Forge2D 物理世界坐标 `(x_phys, y_phys)`（单位：Forge2D 米）**：
   - 定义转换常数 **`PTM = 30.0`（logical pt / physics meter）**：
     ```text
     x_phys = x_pt / 30.0
     y_phys = y_pt / 30.0
     capsuleRadius_phys = physics.capsuleRadius / 30.0  // 11.5 / 30.0 = 0.3833 m
     ```
   - 说明：`theme_manifest.json` 中的 `layout.*` 与 `physics.capsuleRadius` 均采用 **逻辑坐标 `pt`**（相对 `390×844` 画布）；`physics.gravityY = 18.0` 与 `physics.gyroGravityScale = 6.5` 采用 **Forge2D 物理加速度单位 `m/s²`**，在 `PTM = 30.0` 下，胶囊自由下落 `100 pt (3.33 m)` 约耗时 `0.61 s`，从出料口跌入接盘耗时约 `0.35–0.45 s`，重力感扎实不飘浮。

### 3.4 `390 × 844 pt` 主舞台三段式精确布局表

与 `theme_manifest.json` 的 `layout` 契约严格对齐（`visibleTubeCount=6`, `tubeWidth=54`, `tubeHeight=296`, `tubeGap=6`, `knobDiameter=42`, `trayHeight=76`, `headerHeight=78`, `dispenseNozzleOffsetY=292`）：

| 区域 / 部件 | X 区间 (`pt`) | Y 区间 (`pt`) | 宽 × 高 (`pt`) | 宽 × 高 (`@3x px`) | 关键几何说明 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 状态栏安全区 | `0 .. 390` | `0 .. 48` | `390 × 48` | `1170 × 144` | 系统状态栏 |
| 顶栏（标题 + 月份切换） | `12 .. 378` | `48 .. 94` | `366 × 46` | `1098 × 138` | 左 `CAPSULE 账本`，右 `11月 12月 1月` 分段胶囊 |
| **第一段：悬浮翻牌机头** | `12 .. 378` | `108 .. 186` | `366 × 78` | `1098 × 234` | 左右阳极铝金属端盖各宽 `54 pt`，中间哑光机身 `258 pt`，内嵌翻牌窗 `230 × 52 pt` |
| **第二段 A：6 管亚克力架** | `12 .. 378` | `204 .. 500` | `366 × 296` | `1098 × 888` | 6 管净宽 `6×54 + 5×6 = 354 pt`（`X = 18..372`）；左右透明外端盖各 `6 pt` |
| — 单管 `i`（`i = 0..5`） | `18+60i .. 72+60i` | `204 .. 500` | `54 × 296` | `162 × 888` | 管中心 `X_c(i) = 45 + 60i`；内腔宽 `49 pt`；出料阀口局部 `Y = 292 pt`（全局 `Y = 496 pt`） |
| **第二段 B：旋钮与读数面板** | `12 .. 378` | `500 .. 614` | `366 × 114` | `1098 × 342` | 紧接管架下方，含 6 枚旋钮（中心 `Y = 531 pt`，直径 `42 pt`）、分类名（`Y = 562..576`）、凹槽数字框（`Y = 581..603`） |
| **第三段：透明亚克力接盘** | `12 .. 378` | `632 .. 708` | `366 × 76` | `1098 × 228` | 物理内腔 `X ∈ [20, 370]`，`Y ∈ [636, 700]`，底壁光学折射厚 `8 pt` |
| 底部胶囊操作按钮 CTA | `12 .. 378` | `730 .. 786` | `366 × 56` | `1098 × 168` | `玩 500 · 记下`，Flutter 原生绘制软阴影立体药丸按钮 |
| 底部 Home 安全区 | `0 .. 390` | `786 .. 844` | `390 × 58` | `1170 × 174` | 预留 Home Indicator |

> **6 管中心 X 坐标速查表（`pt` / Blender `X_b`）**：  
> - Tube 0（`房租` / `mint`）：`X = 45 pt` (`-0.150 m`)  
> - Tube 1（`吃饭` / `peach`）：`X = 105 pt` (`-0.090 m`)  
> - Tube 2（`旅行` / `sky`）：`X = 165 pt` (`-0.030 m`)  
> - Tube 3（`水电` / `sage`）：`X = 225 pt` (`+0.030 m`)  
> - Tube 4（`衣服` / `rose`）：`X = 285 pt` (`+0.090 m`)  
> - Tube 5（`玩` / `lavender`）：`X = 345 pt` (`+0.150 m`)  
> 对称校验：`45 + 345 = 390`，中心严格落于 `195.0 pt`（`X_b = 0.000 m`）。

### 3.5 Cycles 渲染器与色彩管理硬参数

| 渲染设置项 | Light 模式参数 | Dark 模式参数 | 说明 |
| :--- | :--- | :--- | :--- |
| Render Engine | `CYCLES` | `CYCLES` | GPU Compute（OptiX / Metal / CUDA） |
| Samples（正式出图） | `256`（Adaptive Threshold `0.01`） | `384`（Adaptive Threshold `0.008`） | 暗色透明玻璃与轮廓光噪点敏感，需更高采样 |
| Denoise | OpenImageDenoise（`Albedo + Normal`, `High`） | OpenImageDenoise（`Albedo + Normal`, `High`） | 保持丝印刻度与金属拉丝边缘锐度 |
| Light Paths — Max Bounces | Total `12` / Diffuse `4` / Glossy `6` / Transmission `12` / Volume `2` / Transparent `16` | Total `14` / Diffuse `4` / Glossy `8` / Transmission `14` / Volume `2` / Transparent `16` | 透明亚克力+内部果冻胶囊穿透次数必须 `>= 12`，防发黑 |
| Caustics | `Filter Glossy = 0.8`，关闭 Reflective/Refractive Caustics（防萤火虫噪点） | 同左，靠 Rim Area Light 模拟玻璃边缘焦散亮条 | 兼顾干净画面与出图速度 |
| Film | `Transparent = True`, `Transparent Glass = True`, `Pixel Filter = Blackman-Harris (1.5 px)` | `Transparent = True`, `Transparent Glass = True`, `Pixel Filter = Blackman-Harris (1.5 px)` | **关键**：勾选 `Transparent Glass` 使亚克力管透明区直接输出真实透明通道 |
| Color Management | View Transform: `AgX`，Look: `AgX - Base Contrast`，Exposure: `+0.15`，Gamma: `1.0` | View Transform: `AgX`，Look: `AgX - Medium High Contrast`，Exposure: `0.0`，Gamma: `1.0` | 防止高光色偏，同时保留磨砂果冻通透色彩饱和度 |

---

## 4. 三段式模块化切图资产清单

所有资产均按主题分别输出至：
- `assets/themes/capsule_light/`
- `assets/themes/capsule_dark/`

> **阴影外扩 Padding 规范**：带有柔和落地/悬浮投影的 L1 部件（机头、控制面板、托盘、单管）在切图画布四边统一预留 **阴影外扩留白（Shadow Bleed Padding）**，并在下表明确标出“含阴影画布尺寸”与“实体几何边界”，确保软阴影绝不被矩形切图硬边截断！

### 4.1 机台结构与静态/遮罩层（`layers/`）

| 文件路径（相对主题根目录） | Manifest 对应字段 | 实体逻辑尺寸 (`pt`) | 含留白画布尺寸 (`pt` / `@3x px`) | Pivot 锚点（归一化 / `@3x px`） | 透明通道 & 混合模式 | 切图与建模要点 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `layers/l1_machine_back.png` | `layers.l1MachineBack` | `366 × 506`（含机头+管架背景+旋钮面板） | `390 × 560 pt` / `1170 × 1680 px` | `(0.5, 0.0)` / `(585, 0)` 对齐 `Y = 94 pt` | Straight RGBA + 烘焙柔和环境投影 / `SrcOver` | 默认 6 管一体化机台静态底板：包含上方悬浮机头（两侧拉丝银端盖+中间哑光壳+内凹翻牌槽）、6 管槽背影、下方哑光控制底座与 6 个旋钮凹槽（不含独立旋转圆钮和文字）。若开启 >6 管横滑模式，改由下方模块化拆件动态拼装。 |
| `layers/l1_header_housing.png` | *（模块化拆件）* | `366 × 78` | `390 × 114 pt` / `1170 × 342 px` | `(0.5, 0.5)` / `(585, 171)` 对齐 `Y = 147 pt` | Straight RGBA + 悬浮底影 / `SrcOver` | 第一段独立悬浮机头：左右 `54 pt` 圆柱倒角阳极银铝端盖 + 中部 `258 pt` 奶白/黑曜石壳体 + 凹槽翻牌窗（窗内留白干净，供 L4 翻牌数字与 `还能花 / 元` 绘制）；支持独立横滑切换月份时的视差位移动画。 |
| `layers/l1_tube_back.png` | `layers.l1TubeBack` | `54 × 296` | `66 × 316 pt` / `198 × 948 px` | `(0.5, 0.5)` / `(99, 474)` 对齐管中心 `(X_c, 352)` | Straight RGBA / `SrcOver` | 可无限横向复用的单根透明亚克力管 **后半壳（`Y_b >= 0`）**：包含顶部哑光白/黑硅胶盖后半圆弧、圆柱内壁后侧暗折射边、管底圆形卡槽内壁与微弱背面投影。单管几何宽 `54 pt`，左右各留 `6 pt` 软阴影与高光溢流区。 |
| `layers/l1_rack_cap_left.png` | *（模块化拆件）* | `10 × 296` | `24 × 316 pt` / `72 × 948 px` | `(1.0, 0.5)` / `(72, 474)` 紧贴首管左沿 | Straight RGBA / `SrcOver` | 透明亚克力机架左侧厚壁端盖（带顶部阶梯倒角与侧面全反射冷亮线），配合 N 管横滑扩展包裹管架左端。 |
| `layers/l1_rack_cap_right.png` | *（模块化拆件）* | `10 × 296` | `24 × 316 pt` / `72 × 948 px` | `(0.0, 0.5)` / `(0, 474)` 紧贴末管右沿 | Straight RGBA / `SrcOver` | 透明亚克力机架右侧厚壁端盖，镜像结构但按真实主光源方向独立渲染（严禁水平镜像贴图导致高光反了！）。 |
| `layers/l1_knob_base.png` | *（模块化拆件）* | `54 × 114`（单列控制槽） | `60 × 126 pt` / `180 × 378 px` | `(0.5, 0.0)` / `(90, 0)` 对齐管底 `Y = 500 pt` | Straight RGBA / `SrcOver` | 可横向拼接的单个控制面板单元：含上部旋钮外凹槽（外径 `48 pt`）与方向投影、下部内凹圆角数字框背槽（`48 × 22 pt`）。**关键工艺**：旋钮投在面板上的右下柔影必须烘焙在此层，保证旋转圆钮时阴影方向固定不穿帮！ |
| `layers/knob_dial.png` | `layers.knobDial` | `42 × 42`（正圆） | `48 × 48 pt` / `144 × 144 px` | `(0.5, 0.5)` / `(72, 72)` 旋转中心 | Straight RGBA（无外投方向影）/ `SrcOver` | 独立可旋转扭蛋圆钮本体：正圆凸台 + 贯穿中心的一字斜脊（默认渲染为 `45°` 左下→右上，与基线图一致）。**布光特例**：导出此件时切换为 **对称顶部环状柔光（Symmetrical Ring Light）**，仅保留脊线对称高光与细微边倒角，确保在 Flutter 中旋转 `0°–360°` 时任意角度光影自然！ |
| `layers/l1_tray_back.png` | `layers.l1TrayBack` | `366 × 76` | `390 × 112 pt` / `1170 × 336 px` | `(0.5, 0.5)` / `(585, 168)` 对齐 `Y = 670 pt` | Straight RGBA + 落地柔影 / `SrcOver` | 第三段透明亚克力托盘 **后壁 + 底板 + 两侧内壁**：含真实厚壁 PMMA 底板双重折射亮线与底部柔和投影。L2 盘内胶囊落在此层之上。 |
| `layers/l2_escrow_block.png` | `layers.l2EscrowBlock` | `46 × 92`（9-Slice 基准） | `54 × 100 pt` / `162 × 300 px` | `(0.5, 1.0)` / `(81, 288)` 底部对齐接触面 | Straight RGBA（磨砂半透 Alpha `72%–85%`）/ `SrcOver` | 固定账单磨砂封存块：宽 `46 pt` 精确适配 `49 pt` 管内径（每侧留 `1.5 pt` 空气折射缝）；圆角柱状磨砂乳白/暗烟玻璃块，上下各 `16 pt`（`48 px`）为圆角保护区，中间 `60 pt` 支持 Flutter `centerSlice` 纵向拉伸以反映封存金额占比。文字 `房租 / 5,400` 由 L4 动态绘制居中叠加。 |
| `layers/l2_overspend_tag.png` | `layers.l2OverspendTag` | 绳 `36 pt` + 牌 `44 × 76 pt` | `54 × 118 pt` / `162 × 354 px` | **`(0.5, 0.0)` / `(81, 0)` 顶部绳结摆动轴心** | Straight RGBA（半透磨砂白/暗烟红边）/ `SrcOver` | 垂挂超支吊牌：顶部为细白/银挂绳（宽 `1.5 pt`）与圆孔穿结，下方为顶部切角/圆角磨砂牌体（`44 × 76 pt`）。**Pivot 严苛对齐画布顶边正中 `(0.5, 0.0)`**，以便 Flutter/Forge2D 绕挂点做钟摆旋转；L4 红字 `超了 / 188` 施加相同旋转矩阵跟随吊牌自然摆动。 |
| `layers/l3_tube_front_glass.png` | `layers.l3TubeFrontGlass` | `54 × 296` | `66 × 316 pt` / `198 × 948 px` | `(0.5, 0.5)` / `(99, 474)` 与 `l1_tube_back` 完全重合 | Straight RGBA（中轴区 Alpha `<= 6%`，双侧边缘高光 `35%–75%`）/ `SrcOver` | 单管 **前半壳（`Y_b < 0`）**：包含顶部白盖前缘、左右两侧笔直柔光箱竖条高光、圆柱菲涅尔边缘反射与底口玻璃折射弧。通过双层夹心把 L2 胶囊真实封入管内。 |
| `layers/l3_scale_ticks.png` | `layers.l3ScaleTicks` | `54 × 296`（有效刻度段高 `240 pt`） | `66 × 316 pt` / `198 × 948 px` | `(0.5, 0.5)` / `(99, 474)` 与单管完全重合 | Straight RGBA（纯丝印透明底）/ `SrcOver` | 管壁前表面丝印刻度线：共 `16` 格（精确对应满管 `16` 颗胶囊高度区间 `Y_local ∈ [36, 276]`，每格 `15 pt`），每 `4` 格为长主刻度（宽 `16 pt`），其余为短副刻度（宽 `10 pt`），线宽 `1.0 pt`（`3 px`），居中排布。Light 为半透暖灰白 `#8E9299`（55%），Dark 为冷银白 `#D6DCE6`（45%）。 |
| `layers/l3_tray_front_glass.png` | `layers.l3TrayFrontGlass` | `366 × 76` | `390 × 112 pt` / `1170 × 336 px` | `(0.5, 0.5)` / `(585, 168)` 与 `l1_tray_back` 完全重合 | Straight RGBA（中央透明 `<= 5%`，上唇与底折射条高光）/ `SrcOver` | 透明托盘 **前挡板与顶沿高光层**：叠于盘中胶囊之上，提供清晰的亚克力前壁反光唇边与左右圆角折射条。 |

### 4.2 6 色莫兰迪/果冻胶囊与圆珠精灵图（`sprites/`）

为消除运行时查表缩放误差并保证旋转不裁切，**全部 18 张精灵图（6 色 × 3 角度）统一使用 `42 × 42 pt`（`@3x = 126 × 126 px`）正方形画布**，**Pivot 统一为正中心 `(0.5, 0.5)` = `(63, 63) px`**，物理碰撞圆半径严格锚定为 `11.5 pt`（`34.5 px`，直径 `69 px`）：

#### 三角度姿态定义（每种颜色标配 3 帧）
1. **`_01.png`（横向标准双半壳胶囊）**：完整药丸型胶囊，总长 `36 pt`（`108 px`）、直径 `23 pt`（`69 px`），正中带 `0.6 mm` 精细上下半壳拼接微缝（轻微内折射亮线）；主要用于 **接盘展示** 与 **单颗余量**（对应基线图 `房租` 底部及托盘内胶囊）。
2. **`_02.png`（45° 斜倾立体胶囊）**：绕 Z 轴偏转 `35°` + 绕 X 轴微倾 `22°` 的三四分侧透视双半壳胶囊（外接投影约 `33 × 26 pt`）；用于在接盘与管内打散重复感，产生错落立体的 3D 堆叠错觉。
3. **`_03.png`（圆珠/端面正视胶囊）**：端面近正对镜头的圆润果冻胶囊/圆珠（直径 `23 pt` / `69 px`，内部保留细微球心通透高光与微距半壳环影）；作为 **管内双列高密度堆叠主力精灵**（对应基线图 `吃饭 / 旅行 / 水电 / 玩` 管内高密度果冻圆珠簇）。

#### 18 张精灵图完整文件清单

| 颜色键（Key） | 语义分类示例 | 精灵图路径列表（`theme_manifest.json` -> `layers.capsuleSprites.<key>`） | 画布尺寸 (`@3x px`) | Pivot | 混合模式 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mint` | 房租（薄荷果冻绿） | `sprites/capsule_mint_01.png`, `sprites/capsule_mint_02.png`, `sprites/capsule_mint_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |
| `peach` | 吃饭（蜜桃珊瑚果冻） | `sprites/capsule_peach_01.png`, `sprites/capsule_peach_02.png`, `sprites/capsule_peach_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |
| `sky` | 旅行（晴空冰蓝果冻） | `sprites/capsule_sky_01.png`, `sprites/capsule_sky_02.png`, `sprites/capsule_sky_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |
| `sage` | 水电（鼠尾草玉绿果冻） | `sprites/capsule_sage_01.png`, `sprites/capsule_sage_02.png`, `sprites/capsule_sage_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |
| `rose` | 衣服（雾玫瑰粉果冻） | `sprites/capsule_rose_01.png`, `sprites/capsule_rose_02.png`, `sprites/capsule_rose_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |
| `lavender` | 玩（薰衣草紫果冻） | `sprites/capsule_lavender_01.png`, `sprites/capsule_lavender_02.png`, `sprites/capsule_lavender_03.png` | `126 × 126` | `(0.5, 0.5)` | `SrcOver` |

> **Blender 精灵导出防穿帮规则**：  
> - 渲染单颗精灵时，胶囊仍应放置于虚拟亚克力环境的柔和光场中（使表面反射包含正确的左右双竖条柔光箱高光），但管壁模型设为 `visible_camera = False`（不遮挡胶囊本身），背景 `Film -> Transparent = True`。  
> - 精灵边缘严禁自带硬方向落地投影（因为刚体在物理引擎中会任意旋转，旋转阴影会严重穿帮）；统一在 Flutter L2 绘制层于胶囊中心正下方 `(0, +3 pt)` 叠一层轻量椭圆软影。

---

## 5. 材质与布光配方（Light & Dark 双主题）

以下节点参数基于 **Blender 4.2+ Principled BSDF** 编写，可直接由 Blender MCP 脚本通过 `bpy.data.materials` 与 `node_tree` 一键构建。

### 5.1 核心材质 Shader 配方

#### A. PMMA 透明光学亚克力（`MAT_PMMA_Acrylic` — 管背、端盖、托盘背壁）
- **物理模型**：必须给管壁与托盘建模 **真实壁厚**（`Solidify Modifier`, 管壁厚 `2.5 mm`，托盘壁厚 `3.0 mm`，底板厚 `6.0 mm`，所有棱角施加 `Bevel 0.8–1.5 mm, Segments = 4` 以捕捉锐利边缘高光）。
- **Principled BSDF 参数**：
  - `IOR`: **`1.49`**（光学级聚甲基丙烯酸甲酯标准折射率）
  - `Transmission Weight`: `1.0`
  - `Roughness`: Light `0.025` / Dark `0.020`（镜面通透带极细微抛光柔度）
  - `Specular IOR Level`: `0.55`
  - `Coat Weight`: `0.35`，`Coat Roughness`: `0.01`，`Coat IOR`: `1.50`
  - `Base Color`:
    - Light：`#F4F7FA`（Linear `(0.905, 0.930, 0.956)`，极微冷白透亮）
    - Dark：`#C8D6E8`（Linear `(0.578, 0.672, 0.807)`，带冷蓝玻璃边缘折射感）
- **Volume Absorption（接 Volume 插槽，模拟厚壁切面淡色）**：
  - Light：`Color = #EEF4F8`，`Density = 4.0`
  - Dark：`Color = #7AA6D8`，`Density = 8.5`（让厚壁接盘底沿与端盖边缘产生黑曜石蓝玻璃质感）

#### A-2. 前壁高光分离专用 Shader（`MAT_PMMA_FrontOverlay` — `l3_tube_front_glass` / `l3_tray_front_glass`）
> **为什么要独立 Shader？** 若直接用全实体 `Glass BSDF` 单独导出前半壳，由于缺乏完整闭合背壁折射，透明背景上容易出现折射黑边。采用 **Fresnel 驱动的 `Mix Shader (Transparent BSDF, Glossy BSDF)`** 可得到 100% 干净、中央全透、边缘高光逼真的前玻璃遮罩！
- 节点结构：
  1. `Layer Weight (Facing / Fresnel IOR = 1.49)` → 经 `ColorRamp` 映射（`0.0..0.55 → 0.03`，`0.78..1.0 → 0.72`）得到 `Factor`
  2. `Shader 1`：`Transparent BSDF`（Color `#FFFFFF`）
  3. `Shader 2`：`Principled BSDF`（`Roughness = 0.03`, `Coat Weight = 0.5`, `Base Color = Light #FFFFFF / Dark #DCEBFF`）
  4. `Mix Shader(Factor, Shader 1, Shader 2)` → Output `Surface`
  5. 额外将 `Light Path -> Is Shadow Ray` 混入纯白 `Transparent BSDF`，防止前壳在自身上产生脏灰阴影。

#### B. 磨砂果冻树脂（`MAT_Jelly_Capsule_<color>` — 6 色胶囊与圆珠）
- **建模细节**：每个胶囊由“上壳 + 下壳”两个 `Solidify = 1.8 mm` 薄壁半圆胶囊壳拼合而成（中缝处设 `0.3 mm` 极细倒角凹槽），内部留空气腔或半透内核，才能复现基线图中 **“外壳微磨砂 + 内部通透果冻感 + 中缝亮线”** 的真实光学层次！
- **Principled BSDF 参数**：
  - `Roughness`: **Light `0.24` / Dark `0.18`**（严格落在规范区间 `0.18–0.28`，Dark 略光滑以增强轮廓光通透感）
  - `IOR`: `1.46`（半透硅胶/磨砂聚碳酸酯树脂折射率）
  - `Transmission Weight`: Light `0.76` / Dark `0.82`
  - `Subsurface Weight`: Light `0.42` / Dark `0.35`
  - `Subsurface Method`: `RANDOM_WALK`
  - `Subsurface Scale`: `0.008 m`（`8 mm`，匹配 `11.5 mm` 胶囊半径）
  - `Subsurface Radius`: `(1.0, 0.85, 0.78)`
  - `Coat Weight`: Light `0.22` / Dark `0.38`（表层清漆微光，防止磨砂发灰发闷）
  - `Coat Roughness`: `0.06`
  - `Emission Strength`: Light `0.0` / **Dark `0.08`**（Dark 模式下在 `Base Color` 上施加极克制的自发光内透，防止黑曜石背景中半透胶囊发黑失去果冻通透感）

- **6 色莫兰迪/果冻色精准色板配方（Light vs Dark）**：

| 颜色键 | Light `Base Color` (sRGB Hex) | Light UI 对应色 (`palette.capsuleColors`) | Dark `Base Color` (sRGB Hex) | Dark UI 对应色 (`palette.capsuleColors`) | 视觉气质对标 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mint` | `#A7DFC1` | `#9ED8B8` | `#6EE7B7` | `#5EDBA8` | 清透薄荷果冻绿（房租） |
| `peach` | `#F49D84` | `#F09379` | `#FF9678` | `#F9886A` | 暖调蜜桃珊瑚果冻（吃饭） |
| `sky` | `#74B6E8` | `#69AEE3` | `#60BDFC` | `#52B2F5` | 冰爽晴空天蓝果冻（旅行） |
| `sage` | `#84C99E` | `#78BF93` | `#5FD190` | `#52C784` | 柔和鼠尾草碧玉绿（水电） |
| `rose` | `#EBA1B0` | `#E595A6` | `#FA8DA6` | `#F27F9A` | 柔雾玫瑰粉果冻（衣服） |
| `lavender` | `#B898DF` | `#AF8CD9` | `#BE96FA` | `#B388F5` | 梦幻薰衣草淡紫果冻（玩） |

#### C. 磨砂固定账单封存块 & 吊牌（`MAT_Frosted_Polycarbonate`）
- 用于 `l2_escrow_block.png` 与 `l2_overspend_tag.png`：
  - `IOR`: `1.49`
  - `Roughness`: Light `0.42` / Dark `0.38`（高度雾面磨砂，与透明管壁形成材质反差）
  - `Transmission Weight`: Light `0.55` / Dark `0.48`
  - `Subsurface Weight`: `0.30`，`Subsurface Scale`: `0.005 m`
  - `Base Color`: Light `#F2F4F7` / Dark `#2A2E38`（超支吊牌 Dark 下外描边加 `0.5 mm` 微红高光边 `#E05A5A`）

#### D. 阳极氧化银色金属（`MAT_Anodized_Aluminum` — 悬浮机头左右端盖）
- **Principled BSDF 参数**：
  - `Metallic`: `0.98`
  - `Roughness`: Light `0.24` / Dark `0.22`
  - `Anisotropic`: `0.60`，`Anisotropic Rotation`: `0.25`（沿竖直圆柱弧面形成细腻横向/柱面金属拉丝高光，复现基线图机头银色端盖上下明暗过渡）
  - `Base Color`:
    - Light：`#D8DBE0`（柔和浅银铝）
    - Dark：`#383D47`（阳极深空钛灰，配合冷白轮廓灯拉出锐利金属边缘）
  - 微距纹理：`Noise Texture (Scale = 650, Detail = 8)` → `Bump (Strength = 0.015, Distance = 0.0005)` 模拟阳极氧化喷砂颗粒。

#### E. 哑光机身工程塑料（`MAT_Matte_Housing_ABS` — 机头中框、旋钮底座、圆钮、管顶盖）
- **Principled BSDF 参数**：
  - `Metallic`: `0.0`
  - `Roughness`: Light `0.36` / Dark `0.32`
  - `Specular IOR Level`: `0.45`
  - `Subsurface Weight`: Light `0.06` / Dark `0.02`（Light 奶白塑料微弱次表面柔化暗部，消除廉价 CG 死灰感）
  - `Base Color`:
    - Light：`#F1F0EB`（温润象牙白 / Braun 工业暖白，严格呼应基线图）
    - Dark：`#181A20`（哑光黑曜石碳黑，旋钮脊线与顶盖略提亮至 `#252832` 以区分体块层次）

---

### 5.2 两套布光方案（Light 柔光摄影棚 vs Dark 黑曜石轮廓光）

> 所有灯位坐标均在 Blender 世界系 `(X_b, Y_b, Z_b)`（米）中定义，面向机台中心 `(0.0, 0.0, 0.0)`。

#### 方案一：Light 模式 — `#F7F7F9` 柔光商业静物摄影棚（Soft Studio Box）
目标视觉：明亮洁净、无硬阴影、双侧通透竖直玻璃反光、温润柔白漫反射，完全对标 `plan_a_capsule_baseline.jpg`。

| 灯具名称 | 类型 | 位置 `(X, Y, Z)` m | 旋转 / 朝向 | 尺寸 (`Size X × Y`) m | 能量 (`Power`) | 色温 / RGB | 核心作用 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Key_Softbox_TopLeft` | `AREA` (Rect) | `(-0.65, -0.95, +0.75)` | 指向 `(0, 0, 0)` | `1.10 × 0.85` | `85 W` | `5800 K` (`#FFFBF6`) | 主柔光箱，建立柔和左上→右下体块体积与机头/面板软底影 |
| `Fill_Softbox_Right` | `AREA` (Rect) | `(+0.85, -0.75, +0.10)` | 指向 `(0, 0, 0)` | `1.20 × 1.20` | `42 W` | `6400 K` (`#F5F9FF`) | 补光箱，拉亮暗部并确保哑光白壳阴影呈干净冷浅灰 |
| `Strip_Acrylic_Left` | `AREA` (Rect) | `(-0.42, -0.55, 0.00)` | 垂直长条斜照管壁 | `0.06 × 0.90` | `55 W` | `6500 K` (`#FFFFFF`) | **标志性左侧笔直亚克力高光灯条** |
| `Strip_Acrylic_Right` | `AREA` (Rect) | `(+0.42, -0.55, 0.00)` | 垂直长条斜照管壁 | `0.06 × 0.90` | `48 W` | `6500 K` (`#F8FBFF`) | **标志性右侧笔直亚克力高光灯条** |
| `Back_Rim_Translucency` | `AREA` (Rect) | `(0.00, +0.55, +0.05)` | 面向 `-Y`（逆光透射） | `0.60 × 0.70` | `60 W` | `6000 K` (`#FFFFFF`) | 穿过管背与果冻胶囊，激发 SSS 内部通透微光（仅开启 Glossy/Transmission，不对实墙投脏影） |
| `World_Studio_Env` | World Background | — | — | 均匀纯白柔棚穹顶 | `Strength = 0.65` | `#F7F7F9` | 提供全域柔和环境漫反射与金属铝高光底色 |

#### 方案二：Dark 模式 — `#0E0F12` 黑曜石轮廓光棚拍（Obsidian Rim Studio）
目标视觉：深邃黑曜石哑光工业质感、极克制冷白玻璃轮廓线、内透饱满高饱和果冻宝石光泽，不脏不糊。

| 灯具名称 | 类型 | 位置 `(X, Y, Z)` m | 旋转 / 朝向 | 尺寸 (`Size X × Y`) m | 能量 (`Power`) | 色温 / RGB | 核心作用 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Key_Grazing_Top` | `AREA` (Rect) | `(-0.35, -0.60, +0.95)` | 陡峭顶侧掠射 | `0.90 × 0.25` | `48 W` | `6800 K` (`#EDF4FF`) | 顶掠光，勾勒机头金属端盖、管顶盖、旋钮凸缘与托盘上沿的精致亮线 |
| `Rim_Strip_Left` | `AREA` (Rect) | `(-0.46, -0.35, 0.00)` | 垂直窄条轮廓光 | `0.035 × 0.95` | `72 W` | `7200 K` (`#DCEBFF`) | 锐利冷银左边缘高光，让暗背景下的透明 PMMA 管与托盘轮廓分明 |
| `Rim_Strip_Right` | `AREA` (Rect) | `(+0.46, -0.35, 0.00)` | 垂直窄条轮廓光 | `0.035 × 0.95` | `58 W` | `6500 K` (`#FFFFFF`) | 锐利右边缘高光，形成精致金属与亚克力双侧轮廓线 |
| `Back_Jelly_Glow` | `AREA` (Rect) | `(0.00, +0.42, -0.05)` | 面向 `-Y` 弱透射背光 | `0.48 × 0.65` | `38 W` | `6200 K` (`#F5FAFF`) | 专用于点亮 6 色果冻胶囊与磨砂封存块的透射核心，使胶囊如黑曜石展柜中的发光软糖 |
| `Fill_Soft_Front` | `AREA` (Rect) | `(0.00, -1.30, -0.20)` | 正面极低柔补 | `1.40 × 1.00` | `8 W` | `6500 K` (`#D5DFEE`) | 防止黑曜石机壳死黑成 `#000000`，保留 `#181A20` 细腻暗部灰阶 |
| `World_Dark_Env` | World Background | — | — | 极暗冷灰环境 | `Strength = 0.08` | `#12151C` | 维持纯净 `#0E0F12` 暗调氛围同时给阳极深钛金属提供微弱环境反射 |

---

## 6. 阶段 3 Blender MCP / Python 自动化出图流程规范

为了在阶段 3 通过 Blender MCP 或无头命令行（`blender -b scene.blend -P export_theme.py`）一键产出 Light/Dark 两套完整资产，`.blend` 工程必须严格遵循以下场景组织规范：

### 6.1 强制 Collection 层级树
```text
Scene_Capsule_Machine
├── 00_Cameras
│   ├── Cam_Master_390x844
│   ├── Cam_Slice_Header
│   ├── Cam_Slice_SingleTube
│   ├── Cam_Slice_RackCapLeft
│   ├── Cam_Slice_RackCapRight
│   ├── Cam_Slice_KnobBase
│   ├── Cam_Slice_KnobDial
│   ├── Cam_Slice_Tray
│   ├── Cam_Slice_EscrowBlock
│   ├── Cam_Slice_OverspendTag
│   └── Cam_Slice_CapsuleSprite
├── 01_Lighting_Light          # 导出 capsule_light 时启用
├── 02_Lighting_Dark           # 导出 capsule_dark 时启用
├── 03_Lighting_KnobSymmetry   # 仅导出 knob_dial.png 时启用的对称环光
├── 10_L1_MachineChassis       # 悬浮机头 + 控制底座 + 旋钮凹槽 + 端盖
├── 11_L1_TubeBack             # 单管后半壳（Y_b >= 0）
├── 12_L1_TrayBack             # 托盘后壁 + 底板 + 阴影捕捉平面
├── 20_L2_Capsules             # 胶囊标准母模（3 姿态子物体：Pose_01 / Pose_02 / Pose_03）
├── 21_L2_EscrowBlock          # 磨砂固定账单块
├── 22_L2_OverspendTag         # 垂挂吊牌（绳结原点强制设于世界 Pivot (0, 0, Z_top)）
├── 30_L3_TubeFrontGlass       # 单管前半壳（Y_b < 0，绑定 MAT_PMMA_FrontOverlay）
├── 31_L3_ScaleTicks           # 16 格刻度丝印平面（或由矢量脚本直接生成无锯齿 PNG）
├── 32_L3_TrayFrontGlass       # 托盘前挡板（绑定 MAT_PMMA_FrontOverlay）
└── 40_L4_KnobDial             # 独立可旋转圆钮（轴心与几何中心严格重合）
```

### 6.2 自动化导出脚本关键逻辑清单
1. **双主题切换**：通过脚本切换 `01_Lighting_Light` / `02_Lighting_Dark` 的 `hide_render` 状态，并批量替换材质表（`Light_Mat_Map` / `Dark_Mat_Map`），确保 Light 与 Dark 的几何像素边界 **100% 逐像素对齐**（切换主题无任何 1 px 抖动）。
2. **6 色 × 3 姿态批量渲染**：循环 `color in ['mint', 'peach', 'sky', 'sage', 'rose', 'lavender']` 与 `pose in ['01', '02', '03']`，自动替换 `MAT_Jelly_Capsule_<color>` 并渲染输出 `sprites/capsule_<color>_<pose>.png`。
3. **透明通道后期校验（Compositor）**：
   - 使用 `CompositorNodeAlphaConvert` 确保输出 PNG 为标准 Straight Alpha（防止在浅色 `#F7F7F9` 背景下产生暗边晕圈）。
   - 使用 `oxipng -o 4 --strip safe` 无损压缩 PNG 体积（目标单套主题图包总大小 `<= 3.5 MB`）。

### 6.3 视觉验收 Checklist（出图必检）
- [ ] **零透视校验**：将 `l1_tube_back.png` 水平复制 6 份拼于 `390×844` 画布，左右两侧相邻管壁间距严格 `6 pt`（`18 px`）且完全垂直无倾斜。
- [ ] **三明治透光校验**：将 `l1_tube_back` + `capsule_peach_03` + `l3_tube_front_glass` + `l3_scale_ticks` 叠放于 `#F7F7F9` 和 `#0E0F12` 背景上，胶囊颜色清透无灰雾，中央玻璃区无浑浊发白。
- [ ] **旋转无穿帮校验**：将 `knob_dial.png` 绕 `(0.5, 0.5)` 连续旋转 `0° → 360°`，高光过渡平滑、无外部阴影随钮旋转。
- [ ] **钟摆轴心校验**：将 `l2_overspend_tag.png` 绕 `(0.5, 0.0)` 摆动 `±12°`，顶部挂绳固定在管顶正中无偏移脱落。
- [ ] **阴影无裁切校验**：所有切图四条边缘最外圈 1 px 的 Alpha 值均为 `0`（零硬边截断）。
