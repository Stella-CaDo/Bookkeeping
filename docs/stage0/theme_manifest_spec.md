# CAPSULE 账本 — Theme Engine v1.0 换肤协议规范（Stage 0）

> **协议版本**：`1.0.0`（`schemaVersion: "1.0.0"`）  
> **适用范围**：Flutter `lib/theme_engine/` 解析模型、阶段 3 Blender 资产打包、V1.0 浅色/暗黑果冻皮肤及 V1.5 多媒介扩展皮肤  
> **参考实现**：`assets/themes/capsule_light/theme_manifest.json`、`assets/themes/capsule_dark/theme_manifest.json`  
> **关联文档**：[`docs/stage0/blender_export_spec.md`](./blender_export_spec.md)

---

## 1. 架构理念与核心设计目标

CAPSULE 账本的 **Theme Engine（换肤引擎）** 遵循 **“账务领域零感知，舞台媒介全驱动”** 原则：
1. **领域逻辑完全解耦**：`BudgetCalculator`、数据库表结构与 `PhysicsEventBus` 领域事件（`DispenseCapsuleEvent`、`UndoCapsuleEvent`、`UnsealEscrowEvent`、`CommitTrayEvent`、`ResetMonthEvent`）仅表达纯粹的金额（整数“分”）与账务动作，不硬编码任何颜色、像素尺寸或资产路径。
2. **一份 Manifest 驱动完整体验**：每个主题包以独立目录打包，核心入口为 `theme_manifest.json`，统一声明：
   - 色彩令牌（`palette`）
   - 空间与模块几何（`referenceCanvas` + `layout`）
   - 物理与交互媒介参数（`mediumType` + `physics`）
   - 2.5D 五层静态/动态精灵资产映射（`layers`）
   - 拟音 Foley 音效表（`audio`）
3. **跨形态平滑演进（V1.0 → V1.5）**：通过顶层枚举 `mediumType` 区分底层模拟引擎：
   - `discrete_capsule`：V1.0 分体式果冻胶囊（浅色/暗黑）& V1.5 一体式经典扭蛋球机
   - `linear_fader`：V1.5 工业调音台推子（模拟混音台滑轨）
   - `continuous_liquid`：V1.5 玻璃调香瓶（连续液面晃动与滴管记账）
4. **内置与远端主题包同构**：Manifest 中全部路径均为 **主题包内相对路径**，通过 `ThemeManifest.resolveAssetPath(relativePath)` 统一拼装来源前缀（内置 `assets/themes/<id>/` 或 V1.5 远端下载沙盒 `<appSupportDir>/themes/<id>/`），无需修改 JSON 即可实现皮肤商店热下载。

---

## 2. 主题包目录结构与 Flutter 打包约定

### 2.1 标准主题包目录树
```text
assets/themes/<theme_id>/
├── theme_manifest.json          # [必需] 主题声明清单（UTF-8，无 BOM）
├── layers/                      # [阶段 3 导出] L1/L2/L3/L4 结构与遮罩 PNG（@3x）
│   ├── l1_machine_back.png
│   ├── l1_tube_back.png
│   ├── l1_tray_back.png
│   ├── l2_escrow_block.png
│   ├── l2_overspend_tag.png
│   ├── l3_tube_front_glass.png
│   ├── l3_scale_ticks.png
│   ├── l3_tray_front_glass.png
│   └── knob_dial.png
├── sprites/                     # [阶段 3 导出] 动态物理实体精灵图（6 色 × 3 角度）
│   ├── capsule_mint_01.png .. capsule_mint_03.png
│   ├── capsule_peach_01.png .. capsule_peach_03.png
│   ├── capsule_sky_01.png .. capsule_sky_03.png
│   ├── capsule_sage_01.png .. capsule_sage_03.png
│   ├── capsule_rose_01.png .. capsule_rose_03.png
│   └── capsule_lavender_01.png .. capsule_lavender_03.png
└── audio/                       # [阶段 2/3 导出] 拟音 Foley 音效（48kHz 16-bit WAV / OGG）
    ├── knob_click.wav
    ├── capsule_drop.wav
    ├── capsule_collide.wav
    ├── capsule_undo.wav
    ├── tray_commit.wav
    ├── escrow_unseal.wav
    └── receipt_slide.wav
```

### 2.2 Flutter `pubspec.yaml` 分阶段注册约定
> **工程防坑说明**：Flutter 的 `flutter pub get` 若检测到 `pubspec.yaml` 中声明了尚不存在或为空的子目录路径会直接报错。
- **阶段 0 – 阶段 2（JSON 与矢量占位期）**：`pubspec.yaml` 仅注册已包含 `theme_manifest.json` 的主题根目录：
  ```yaml
  flutter:
    assets:
      - assets/themes/capsule_light/
      - assets/themes/capsule_dark/
  ```
- **阶段 3（Blender 切图与音效落盘后）**：由于 Flutter 资产目录声明 **不自动递归子目录**，待 `layers/`、`sprites/`、`audio/` 文件落盘后需同步补充注册：
  ```yaml
  flutter:
    assets:
      - assets/themes/capsule_light/
      - assets/themes/capsule_light/layers/
      - assets/themes/capsule_light/sprites/
      - assets/themes/capsule_light/audio/
      - assets/themes/capsule_dark/
      - assets/themes/capsule_dark/layers/
      - assets/themes/capsule_dark/sprites/
      - assets/themes/capsule_dark/audio/
  ```

---

## 3. `theme_manifest.json` v1.0 完整字段协议

### 3.1 顶层结构与元数据

| 字段名 | JSON 类型 | 必需 | 约束 / 枚举 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `schemaVersion` | `string` | 是 | SemVer，当前固定 `"1.0.0"` | 主版本号（Major）变更表示破坏性协议升级；次版本号（Minor）仅允许向后兼容新增可选字段 |
| `id` | `string` | 是 | `^[a-z0-9_]+$` | 主题唯一标识符，必须与所在目录名完全一致（如 `"capsule_light"` / `"capsule_dark"`） |
| `name` | `string` | 是 | 非空字符串 | 主题展示名称（如 `"果冻胶囊 · 浅色"` / `"果冻胶囊 · 黑曜石"`） |
| `brightness` | `string` | 是 | `"light"` \| `"dark"` | 决定 Flutter `ThemeData.brightness`、系统状态栏图标反色及底层弹窗底色 |
| `mediumType` | `string` | 是 | `"discrete_capsule"` \| `"linear_fader"` \| `"continuous_liquid"` | 决定渲染管线加载哪一套物理与视觉媒介适配器（`MediumStageAdapter`） |
| `referenceCanvas` | `object` | 是 | 见 §3.2 | 逻辑参考画布尺寸，所有 `layout` 与像素锚点均以此为基准缩放 |
| `palette` | `object` | 是 | 见 §3.3 | 全套色彩令牌与 6 分类媒介色板 |
| `layout` | `object` | 是 | 见 §3.4 | 三段式硬件比例与几何布局参数 |
| `physics` | `object` | 是 | 见 §3.5 | 2D 物理引擎、胶囊映射上限、休眠与陀螺仪参数 |
| `layers` | `object` | 是 | 见 §3.6 | 五层三明治图像资产路径映射表 |
| `audio` | `object` | 是 | 见 §3.7 | 7 类核心交互拟音路径映射表 |

### 3.2 `referenceCanvas`（逻辑参考画布）

| 字段名 | 类型 | v1.0 标准值 | 说明 |
| :--- | :--- | :--- | :--- |
| `width` | `number` | `390` | 基准逻辑宽度（`pt`），对应 `@3x = 1170 px` |
| `height` | `number` | `844` | 基准逻辑高度（`pt`），对应 `@3x = 2532 px` |

> **多屏自适应规则**：运行设备逻辑宽为 `W_dev` 时，等比缩放因子 `s = min(W_dev / 390, H_safe / 844)`（或以宽度锚定 `s = clamp(W_dev / 390, 0.85, 1.35)`），保证 6 管宽比、旋钮间距和物理边界在 iPhone SE、标准全面屏、Android 宽屏及折叠屏上始终严格同步。

### 3.3 `palette`（色彩令牌）

#### Hex 颜色解析规范（与 Flutter 端 100% 对齐）
- **6 位不透明色**：`#RRGGBB`（例如 `#F7F7F9` → `Color(0xFFF7F7F9)`）
- **8 位半透明色**：严格采用 **Flutter ARGB 顺序 `#AARRGGBB`**（例如 `#26FFFFFF` 表示 Alpha `0x26 ≈ 15%` 的纯白 → `Color(0x26FFFFFF)`），**严禁**混用 Web CSS `#RRGGBBAA` 顺序！
- 解析器需忽略大小写并容忍前导 `#`；校验正则：`^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$`。

#### 字段明细

| 字段名 | 类型 | 语义与使用位置 | Light 基准值 | Dark 基准值 |
| :--- | :--- | :--- | :--- | :--- |
| `background` | `string` | L0 全局棚拍背景底色 | `#F7F7F9` | `#0E0F12` |
| `surface` | `string` | 卡片/收银小票/记账抽屉主底色 | `#FFFFFF` | `#17191F` |
| `surfaceElevated` | `string` | 悬浮胶囊按钮、月份选中项、凸起卡片底色 | `#F2F1EC` | `#22252E` |
| `housingPrimary` | `string` | L1 机头主体与旋钮控制面板哑光外壳基色 | `#F1F0EB` | `#181A20` |
| `housingMetallic` | `string` | L1 悬浮机头两侧阳极氧化金属端盖基色 | `#D8DBE0` | `#383D47` |
| `textPrimary` | `string` | 主标题、翻牌数字、金额与分类主文字 | `#16181D` | `#F3F5F8` |
| `textSecondary` | `string` | 副标题（`本月预算余额`）、未选中月份、辅助文案 | `#6E737D` | `#8F96A3` |
| `overspendRed` | `string` | 超支态吊牌文字（`超了 188`）与负数读数红字（`-188`） | `#DC4C4C` | `#F06464` |
| `overspendBg` | `string` | 超支态数字读数凹槽淡红底色（8 位 ARGB 或纯浅红） | `#FCEAEA` | `#382024` |
| `accentBlue` | `string` | 主确认操作蓝（如固定账单详情「交了」主按钮、选中高亮） | `#2F7CF6` | `#4C92FF` |
| `acrylicTint` | `string` | 透明亚克力管/接盘矢量兜底着色（8 位 `#AARRGGBB`） | `#1AFFFFFF` | `#18C8DCFF` |
| `acrylicHighlight` | `string` | 亚克力边缘高光与玻璃反射线条（8 位 `#AARRGGBB`） | `#B8FFFFFF` | `#59DCEBFF` |
| `capsuleColors` | `object` | 6 种分类默认媒介色板（见下表） | — | — |

`capsuleColors` 必需包含以下 6 个固定颜色键（供分类绑定、精灵回退渲染、流水色点与图表着色）：
- `mint`（薄荷果冻绿，如房租）
- `peach`（蜜桃珊瑚橘，如吃饭）
- `sky`（晴空冰蓝，如旅行）
- `sage`（鼠尾草玉绿，如水电）
- `rose`（雾玫瑰粉，如衣服）
- `lavender`（薰衣草紫，如玩）

### 3.4 `layout`（硬件布局几何参数）

全部数值单位均为 **`referenceCanvas` 逻辑像素 `pt`**（相对 `390 × 844`）：

| 字段名 | 类型 | `capsule_*` 标准值 | 几何定义与约束 |
| :--- | :--- | :--- | :--- |
| `visibleTubeCount` | `int` | `6` | 单屏可见槽位数（`>= 1`，超过此数时管架与旋钮栏自动启用横向惯性滚动） |
| `tubeWidth` | `number` | `54` | 单根管体/槽位外轮廓宽度；内部物理腔宽默认 `tubeWidth - 5`（`49 pt`） |
| `tubeHeight` | `number` | `296` | 单根管体总高度（对应全局 `Y = 204 .. 500 pt`） |
| `tubeGap` | `number` | `6` | 相邻管体外沿间距；单管水平步距 `pitch = tubeWidth + tubeGap = 60 pt` |
| `knobDiameter` | `number` | `42` | 独立可旋转旋钮直径（热区扩展至 `60 × 60 pt` 防误触） |
| `trayHeight` | `number` | `76` | 底部透明托盘外轮廓高度 |
| `headerHeight` | `number` | `78` | 顶部悬浮翻牌机头外轮廓高度 |
| `dispenseNozzleOffsetY` | `number` | `292` | **相对管体顶部（`Y_local = 0`）的局部 Y 偏移**，定义管底出料阀口坐标（位于 `tubeHeight = 296` 上方 `4 pt` 处，胶囊从此位置脱离管内腔并进入隐藏出料通道） |

### 3.5 `physics`（物理与交互动力学参数）

| 字段名 | 类型 | `capsule_*` 标准值 | 单位 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `gravityY` | `number` | `18.0` | `m/s²`（Forge2D） | 垂直向下默认重力加速度（配合物理比例 `PTM = 30.0 pt/m`） |
| `capsuleRadius` | `number` | `11.5` | `pt`（逻辑参考单位） | 胶囊碰撞圆半径；注入 Forge2D 时换算为 `capsuleRadius / 30.0 = 0.3833 m` |
| `capsuleRestitution` | `number` | `0.28` | 无量纲 `[0, 1]` | 弹性恢复系数；`0.28` 呈现磨砂软糖/树脂“轻脆微弹、不过度乱蹦”的手感 |
| `capsuleFriction` | `number` | `0.35` | 无量纲 `[0, 1]` | 静/动摩擦系数；保证双列胶囊堆叠稳固且拧出底部胶囊时上层自然滑落补位 |
| `maxVisualCapsulesPerTube` | `int` | `16` | 颗 | 单管视觉满管恒定上限；任意配额（无论 `448` 还是 `5,500`）均通过 `BudgetCalculator.calculateCapsuleMetrics` 归一化至此上限 |
| `maxActiveEscrowDropCapsules` | `int` | `16` | 颗 | 固定账单拆封核销（`UnsealEscrowEvent`）时同时活跃刚体对象池上限，超出部分以流式粒子/淡出复用来防止低端机掉帧 |
| `sleepVelocityThreshold` | `number` | `0.08` | `m/s`（Forge2D） | 当所有活动刚体线速度模长低于此阈值时开始休眠倒计时 |
| `sleepDelayMs` | `int` | `500` | `ms` | 静止持续达到 `500 ms` 后自动暂停物理步进（`Sleep Mode`），CPU/GPU 零空转功耗 |
| `gyroGravityScale` | `number` | `6.5` | `m/s²` per `g` | 陀螺仪倾斜耦合重力系数，控制晃动手机时管内与托盘胶囊、超支吊牌的自然倾斜微晃幅度 |

### 3.6 `layers`（五层视觉资产映射表）

所有字符串值均为 **相对当前主题包根目录的 POSIX 路径**（使用正斜杠 `/`）：

| 字段名 | JSON 类型 | 所属层 | 资产职责 |
| :--- | :--- | :--- | :--- |
| `l1MachineBack` | `string` | L1 | 机台静态底板（悬浮机头、6 管背影与下方哑光控制底座） |
| `l1TubeBack` | `string` | L1 | 可复用单管亚克力背壁 |
| `l1TrayBack` | `string` | L1 | 透明接盘背壁与厚壁底板折射层 |
| `l2EscrowBlock` | `string` | L2 | 固定账单磨砂封存块（支持纵向 9-Slice 拉伸） |
| `l2OverspendTag` | `string` | L2 | 超支垂挂半透明吊牌（Pivot 顶中 `(0.5, 0.0)` 摆动） |
| `l3TubeFrontGlass` | `string` | L3 | 可复用单管亚克力前壁高光与菲涅尔反射遮罩 |
| `l3ScaleTicks` | `string` | L3 | 单管前端 16 格丝印刻度线遮罩 |
| `l3TrayFrontGlass` | `string` | L3 | 透明接盘前挡板高光与边缘折射遮罩 |
| `knobDial` | `string` | L4 | 独立可旋转扭蛋圆钮（中心 `(0.5, 0.5)` 旋转） |
| `capsuleSprites` | `Record<ColorKey, List<string>>` | L2 | 6 种颜色的胶囊精灵图数组，每种 3 个角度（`_01` 横向胶囊 / `_02` 45° 倾角 / `_03` 端面圆珠）。**解析器兼容约定**：若某第三方精简主题仅传入单个 `string`，Dart 端 `ThemeLayers.fromJson` 自动包装为长度为 1 的 `List<String>`。 |

> **模块化扩展资产（阶段 3 >6 管横滑模式可选）**：在 v1.0 严格契约外，阶段 3 导出脚本会同步生成 `layers/l1_header_housing.png`、`layers/l1_rack_cap_left.png`、`layers/l1_rack_cap_right.png` 与 `layers/l1_knob_base.png`（详见 `blender_export_spec.md` §4.1）；未来在 `schemaVersion: "1.1.0"` 中可通过可选字段 `modularLayers` 挂载，完全向后兼容 v1.0 解析器。

### 3.7 `audio`（拟音 Foley 映射表）

全部采用主题包内相对路径，推荐编码 **48 kHz / 16-bit Mono WAV（短瞬态 `< 250 ms`）或 OGG Opus** 以消除移动端首次解码延迟：

| 字段名 | 触发事件 / 场景 | 听感设计要求 | 播放策略 |
| :--- | :--- | :--- | :--- |
| `knobClick` | 拧动/点击扭蛋旋钮每格（`45°` Detent） | 清脆机械棘轮咔哒声，干脆无拖尾 | 立即触发，配合 `HapticFeedback.selectionClick()` |
| `capsuleDrop` | `DispenseCapsuleEvent` 胶囊出管滑落 | 轻柔中空亚克力管壁滑落声 | 与旋钮声错峰 `35 ms` |
| `capsuleCollide` | 胶囊撞击管壁/托盘/彼此碰撞 | 柔和磨砂树脂轻敲声 | 按碰撞相对速度缩放音量，随机微调音高 `±6%`（防机械重复感），同一 `40 ms` 窗口最多并发 3 路 |
| `capsuleUndo` | `UndoCapsuleEvent` 点击盘中胶囊飞回 | 轻微气动倒吸 + 上行音高波普声 | 伴随飞行弧线播放 |
| `trayCommit` | `CommitTrayEvent` 点击 `玩 500 · 记下` | 机械落锁确认音 + 微弱翻牌哒声 | 配合 `HapticFeedback.mediumImpact()` |
| `escrowUnseal` | `UnsealEscrowEvent` 固定账单「交了」拆封 | 磨砂玻璃封壳开启 + 胶囊倾泻串响 | 配合 `HapticFeedback.heavyImpact()` |
| `receiptSlide` | 点击顶部机头拉出/收起收银小票 | 热敏打印机纸张轻快滑出沙沙声 | 随抽屉动画时长匹配 |

---

## 4. `mediumType` 多媒介扩展架构（V1.0 → V1.5 平滑演进）

Theme Engine 在渲染层采用 **策略模式（Strategy Pattern）**，根据 `manifest.mediumType` 工厂分发对应的 `StageMediumController` 与 `StageMediumPainter`，而上层账务模型、导航、收银小票、记一笔抽屉、月度切换均 **100% 复用**：

```mermaid
flowchart LR
    M["theme_manifest.json"] --> Loader["ThemeLoader & Registry"]
    Loader --> Dispatch{"mediumType 分发"}
    Dispatch -->|"discrete_capsule"| A["DiscreteCapsuleMedium<br/>Forge2D 刚体精灵<br/>V1.0 果冻胶囊 / V1.5 一体扭蛋机"]
    Dispatch -->|"linear_fader"| B["LinearFaderMedium<br/>1D 阻尼弹簧推子<br/>V1.5 工业调音台"]
    Dispatch -->|"continuous_liquid"| C["ContinuousLiquidMedium<br/>弹簧波列 / Fragment Shader 液面<br/>V1.5 玻璃调香瓶"]
    Bus["PhysicsEventBus<br/>(Dispense / Undo / Unseal / Commit)"] --> A
    Bus --> B
    Bus --> C
```

### 4.1 三种核心媒介类型能力对照表

| 维度 | `discrete_capsule`（离散刚体） | `linear_fader`（线性推子） | `continuous_liquid`（连续流体） |
| :--- | :--- | :--- | :--- |
| **代表皮肤** | V1.0 分体式果冻胶囊（Light / Dark）<br/>V1.5 一体式圆顶扭蛋机（`gachapon_retro`） | V1.5 工业调音台推子（`mixer_console`） | V1.5 复古玻璃调香瓶（`perfume_apothecary`） |
| **预算余量可视化** | 管内离散刚体颗数（归一化满管 `16` 颗）+ 小数余量 | 垂直滑槽中机械金属推帽的连续高度百分比（`0%–100%`）+ 旁侧 VU 刻度灯条 | 玻璃瓶内半透精油液面高度（`0%–100%`）+ 弯月面反光与微气泡 |
| **底部快记操作映射** | 拧动/点击旋钮 → 掉落 1 颗胶囊至托盘 | 下拉推子或点按步进键 → 推帽下移并暂存“待提交滑差指示条” | 按压瓶顶喷头/滴管 → 滴落液滴汇聚至底部试香杯 |
| **撤销（Undo）映射** | 点按托盘中胶囊 → 弹飞回管 | 点按待提交滑差条 → 推帽带弹性阻尼回弹至原刻度 | 点按试香杯 → 液体逆向虹吸回原香瓶 |
| **固定账单封存态** | 管内磨砂封存块（`l2EscrowBlock`）；点击「交了」拆封倾泻 | 滑轨金属机械限位锁扣（锁住预扣区间）；点击「交了」弹开解锁 | 瓶内独立双层封蜡/冰晶隔离层；点击「交了」融化抽离 |
| **超支态（`< 0`）** | 空管 + 顶部垂挂摇摆红字吊牌（`l2OverspendTag`） | 推帽落入底部红色过载区 + 顶部红色 `PEAK` 指示灯亮起 | 空瓶底微干涸 + 瓶颈悬挂红色手写香笺吊牌 |
| **陀螺仪响应** | `gyroGravityScale` 驱动刚体轻晃与吊牌摆动 | 可选微弱光影高光偏移（`gyroGravityScale = 0` 时关闭物理晃动） | `gyroGravityScale` 实时驱动液面倾斜角与阻尼晃波 |
| **复用字段与扩展字段** | 完全使用 v1.0 核心字段；V1.5 一体扭蛋机仅改 `capsuleRadius`/`capsuleRestitution`/`layers` 即可零代码上线 | 复用 `palette`/`layout`/`audio`；v1.1 可选追加 `mediumParams`（`detentSteps`, `springStiffness`, `dampingRatio`, `peakLedColor`） | 复用 `palette`/`layout`/`audio`；v1.1 可选追加 `mediumParams`（`viscosity`, `surfaceTension`, `waveDamping`, `meniscusHeight`） |

### 4.2 v1.1 向后兼容扩展约定（Forward Compatibility）
为避免 V1.5 新增媒介参数破坏 v1.0 解析器，协议明确规定：
1. **未知字段宽容忽略**：`ThemeManifest.fromJson` 仅强校验当前 `schemaVersion` 必需字段，对未来的可选扩展块（例如 `mediumParams`、`modularLayers`、`metadata`）在 v1.0 中可安全透传为 `Map<String, dynamic>?` 或忽略，绝不抛异常崩溃。
2. **语义映射守恒**：任何未来新增皮肤，只要正确提供 `palette`、`layout`、`audio` 与对应 `mediumType` 所需 `layers`，均能无缝接入同一套记账数据库、预算计算与小票统计页面。

---

## 5. 运行时加载、校验、降级与热切换协议

### 5.1 主题注册表（`ThemePackRegistry`）加载流程
1. 启动时从 `rootBundle` 加载内置主题列表：`['capsule_light', 'capsule_dark']`。
2. 解析 `theme_manifest.json`，执行基础合法性校验：
   - `schemaVersion` 主版本等于 `1`
   - `layout.visibleTubeCount >= 1`，`tubeWidth > 0`，`tubeHeight > 0`
   - `physics.maxVisualCapsulesPerTube >= 1`，`capsuleRadius > 0`，`0 <= capsuleRestitution <= 1`
   - `palette.capsuleColors` 至少包含 6 个标准颜色键且全部通过 Hex 校验
3. 若用户启用了 V1.5 远端主题包且校验失败或文件损坏，自动回退（Fallback）至默认内置 `capsule_light`（暗色系统回退至 `capsule_dark`）并记录诊断日志，绝不白屏。

### 5.2 缺图优雅降级（Stage 0 – Stage 2 程序化兜底渲染）
在阶段 3 Blender 切图尚未全部生成前（或某张可选切图加载失败时），渲染引擎按如下规则自动降级：
- **L1 机台/管背/托盘**：用 `palette.housingPrimary`、`palette.housingMetallic` 与 `palette.acrylicTint` 绘制带圆角阴影的程序化 Canvas 矢量骨架。
- **L2 胶囊**：以 `palette.capsuleColors[key]` 绘制带径向高光与内阴影的半透明矢量果冻胶囊/圆珠（严格遵循 `physics.capsuleRadius`）。
- **L3 管前高光与刻度**：以 `palette.acrylicHighlight` 绘制双侧竖直线性渐变高光条与 16 格程序化刻度线。
- **Audio**：文件不存在时静默跳过并保留系统 `HapticFeedback`，不抛出未捕获异常。

### 5.3 浅色 / 暗黑热切换协议
当用户或系统触发 `capsule_light` ↔ `capsule_dark` 切换时：
1. **物理世界零重置**：Forge2D 刚体位置、速度、托盘暂存胶囊与固定账单状态 **保持原地不动**。
2. **视觉平滑过渡**：L0 背景色与 L4 原生 UI 令牌执行 `240 ms` `Curves.easeOutCubic` 色彩插值；预加载完成的新主题 PNG 纹理在同一帧原子替换，避免明暗混搭闪烁。
3. **几何不变约束**：`capsule_light` 与 `capsule_dark` 的 `referenceCanvas`、`layout` 和 `physics` 参数必须 **100% 一致**，保证切换瞬间任何管壁、旋钮或胶囊均无 1 px 跳动。
