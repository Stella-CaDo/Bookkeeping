# CAPSULE 账本（分体式果冻胶囊版）— 技术架构与数据库设计文档

> **文档版本**：v1.0.0（Stage 0 工程可执行基线）  
> **技术栈**：Flutter 3.24+ / Dart `>=3.5.0 <4.0.0` · Riverpod · Drift (SQLite) · Forge2D · Sensors Plus · Audioplayers  
> **关联文档**：[product_spec.md](file:///e:/Development/Bookkeeping/docs/stage0/product_spec.md) · [blender_export_spec.md](file:///e:/Development/Bookkeeping/docs/stage0/blender_export_spec.md) · [theme_manifest_spec.md](file:///e:/Development/Bookkeeping/docs/stage0/theme_manifest_spec.md)

---

## 1. 总体架构概览

CAPSULE 账本采用 **Clean Architecture（严格单向依赖）** 与 **2.5D 五层三明治渲染架构** 的混合工程体系，核心目标是：

1. **账务绝对纯洁**：所有金额计算（全整数 `minorUnits`）、固定账单封存核销、胶囊归一化映射全部沉淀在零外部依赖的纯 Dart `domain` 层，可在无 Flutter 渲染环境下一键高速跑完单元测试。
2. **数据与物理彻底解耦**：SQLite（Drift）作为唯一账务事实源（Single Source of Truth），通过 Riverpod 响应式流驱动 UI；2D 刚体引擎（Forge2D）绝不反向读写账务数据，仅单向订阅 `PhysicsEventBus` 的离散事件指令。
3. **皮肤与介质可插拔**：通过 `theme_engine` 驱动色彩、布局、物理常量、切图精灵和音效资产，并按 `mediumType` 预留策略扩展口，确保 V1.5 新增「一体式扭蛋 / 调音台推子 / 玻璃调香瓶」时零侵入业务与数据库。

### 1.1 分层依赖关系图

```mermaid
flowchart TD
    APP["app (入口装配 / 路由 / ProviderScope)"]
    FEAT["features (主舞台 / 记一笔 / 固定账单 / 小票 / 流水 / 配额设置)"]
    THEME["theme_engine (ThemeManifest / ThemeLoader / ThemePackRegistry)"]
    DOMAIN["domain (纯 Dart: 实体模型 / BudgetCalculator / Repo 接口 / PhysicsEventBus)"]
    DATA["data (Drift SQLite 表与 DAO / Repo 实现 / 事务编排)"]
    CORE["core (Money 值对象 / 常量 / 日期与格式化工具 / 异常)"]

    APP --> FEAT
    APP --> DATA
    APP --> THEME
    FEAT --> DOMAIN
    FEAT --> THEME
    FEAT --> CORE
    DATA --> DOMAIN
    DATA --> CORE
    THEME --> CORE
    DOMAIN --> CORE
```

### 1.2 2.5D 五层三明治在 Flutter Widget 树中的映射

主舞台 `CapsuleMachineStage` 在一个自适应 `390×844` 比例容器（保持安全区与等比坐标换算）内按 `Stack` 由底向上叠加五层：

| 渲染层 | Flutter 实现形态 | 交互穿透 | 资产/数据来源 |
| --- | --- | --- | --- |
| **L0 环境底色层** | `ColoredBox` / 柔和径向渐变背景 | 不拦截 | `ThemeManifest.palette.background` |
| **L1 机台与管背静态层** | `Image.asset`（机架背板、随 `ScrollController` 联动的单管背壁、接盘背壁） | `IgnorePointer` | `layers.l1MachineBack` / `l1TubeBack` / `l1TrayBack` |
| **L2 实时 2D 物理层** | `RepaintBoundary` 包裹的 `CustomPaint(painter: Forge2DStagePainter)`，绘制刚体胶囊、磨砂封存块与单摆超支吊牌 | `IgnorePointer`（点击命中由 L4 代理转发至物理坐标查询） | `Forge2DSimulationController` + `layers.capsuleSprites` / `l2EscrowBlock` / `l2OverspendTag` |
| **L3 亚克力前壁遮罩层** | 随管架同步横滑的透明前玻璃高光、刻度线、接盘前挡板 | `IgnorePointer` | `layers.l3TubeFrontGlass` / `l3ScaleTicks` / `l3TrayFrontGlass` |
| **L4 原生交互控件层** | 顶部品牌与月份药丸、悬浮翻牌机头、管体点击热区、可旋转扭蛋旋钮、管底余量数字盒、托盘手势热区、底部悬浮胶囊栏 | **全权接管手势仲裁** | Riverpod `monthlyBudgetSnapshotProvider` + `GestureArena` 协议 |

---

## 2. Flutter Clean Architecture 目录结构与模块边界

### 2.1 标准工程目录树

```text
lib/
├── main.dart                                   # 应用启动入口（WidgetsFlutterBinding + ProviderScope）
├── app/
│   ├── app.dart                                # MaterialApp 根容器、ThemeMode 绑定与全局字体配置
│   ├── providers.dart                          # 全局基础设施 Provider（Database、Repositories、PhysicsEventBus）
│   └── router.dart                             # 轻量路由与模态抽屉导航编排
├── core/
│   ├── money/
│   │   ├── money.dart                          # int minorUnits 精确金额值对象（加减/取反/格式化）
│   │   └── fx_converter.dart                   # 整数定点汇率换算（fxRateE4，CNY <-> JPY）
│   ├── time/
│   │   └── year_month.dart                     # YearMonth 值对象（YYYY-MM 解析、前/后月、当月天数）
│   ├── errors/
│   │   └── ledger_exception.dart               # 领域与数据异常定义（如归档约束、外键保护）
│   └── feedback/
│       └── feedback_coordinator.dart           # Audioplayers 音效池 + HapticFeedback 协同调度
├── domain/
│   ├── models/
│   │   ├── budget_category.dart                # 月度分类模型（含 templateKey、colorToken、quotaMinor）
│   │   ├── fixed_bill.dart                     # 固定账单模型（unpaid / paid / cancelled）
│   │   ├── ledger_transaction.dart             # 流水实体（expense / refund、双币快照）
│   │   ├── monthly_budget_snapshot.dart        # 聚合视图模型（分类余额、总可用、日均、胶囊指标）
│   │   ├── pending_capsule_item.dart           # 暂存托盘胶囊项
│   │   └── app_preferences.dart                # 领域侧设置模型
│   ├── services/
│   │   └── budget_calculator.dart              # 纯函数核心计算器（余额、汇总、日均、胶囊归一化）
│   ├── events/
│   │   └── physics_event_bus.dart              # PhysicsEventBus 与 5 类 sealed 物理指令事件
│   └── repositories/
│       ├── ledger_repository.dart              # 月度账本/分类/账单/流水抽象仓储接口
│       └── settings_repository.dart            # 设置与暂存草稿仓储接口
├── data/
│   ├── db/
│   │   ├── app_database.dart                   # Drift Database 定义、PRAGMA 配置与 MigrationStrategy
│   │   ├── app_database.g.dart                 # drift_dev 生成代码（阶段 1 执行 build_runner 生成）
│   │   ├── tables/
│   │   │   ├── monthly_ledgers_table.dart      # monthly_ledgers 表定义
│   │   │   ├── budget_categories_table.dart    # budget_categories 表定义
│   │   │   ├── fixed_bills_table.dart          # fixed_bills 表定义
│   │   │   ├── transactions_table.dart         # transactions 表定义
│   │   │   └── app_settings_table.dart         # app_settings 表定义
│   │   └── daos/
│   │       ├── ledger_dao.dart                 # 账本/分类/账单/流水聚合查询与事务 DAO
│   │       └── settings_dao.dart               # 全局配置与托盘草稿 DAO
│   └── repositories/
│       ├── drift_ledger_repository.dart        # LedgerRepository 的 Drift 实现
│       └── drift_settings_repository.dart      # SettingsRepository 的 Drift 实现
├── theme_engine/
│   ├── theme_manifest.dart                     # 强类型 ThemeManifest / Palette / Layout / Physics / Layers / Audio 模型
│   ├── theme_loader.dart                       # AssetBundle JSON 加载、#RRGGBB/#AARRGGBB 解析与 ThemePackRegistry
│   └── medium_stage_adapter.dart               # MediumStageAdapter 策略接口（按 mediumType 分派）
└── features/
    ├── capsule_machine/
    │   ├── capsule_machine_shell.dart          # 阶段 0 入口壳页面 -> 阶段 1 升级为主舞台容器
    │   ├── controllers/
    │   │   ├── active_month_controller.dart    # 当前查看月份与切月协调
    │   │   ├── pending_tray_controller.dart    # 暂存托盘增删、草稿持久化与提交编排
    │   │   └── forge2d_stage_controller.dart   # Forge2D 世界、对象池、陀螺仪与 0.5s Sleep 状态机
    │   ├── physics/
    │   │   ├── capsule_world.dart              # Box2D 刚体边界、碰撞掩码、单管堆叠与托盘物理
    │   │   ├── escrow_drop_pool.dart           # 固定 16 槽拆封倾泻刚体对象池
    │   │   └── overspend_pendulum.dart         # 超支红字吊牌阻尼单摆解算器
    │   └── widgets/
    │       ├── split_flap_header.dart          # 顶部悬浮翻牌机头（横滑切月 + 下拉/点击小票）
    │       ├── tube_rack_viewport.dart         # 6 管 + 横滑吸附亚克力管架（L1/L2/L3 同步）
    │       ├── rotary_knob_panel.dart          # 扭蛋旋钮角速度识别器 + 分类余量盒
    │       ├── catch_tray_overlay.dart         # 托盘点击撤销命中 + 翻盘划动手势层
    │       └── bottom_action_pill.dart         # 底部悬浮胶囊 CTA + 上滑记一笔手势层
    ├── quick_entry/
    │   └── manual_entry_drawer.dart            # 精确「记一笔」半屏抽屉（含双币切换与实时管架预览）
    ├── fixed_bills/
    │   ├── category_detail_card.dart           # 分类详情卡（6 月柱状图 + 固定账单「交了」核销）
    │   └── fixed_bill_editor_sheet.dart        # 「记单子」新增/编辑固定账单表单
    ├── receipt_summary/
    │   └── receipt_summary_sheet.dart          # 从机头滑出的极简收银小票总览
    ├── ledger_list/
    │   └── ledger_list_page.dart               # 按日分组的极简「每一笔」消费流水页与编辑删除
    └── quota_settings/
        ├── quota_management_page.dart          # 「改配额」分类配额、排序、色系与旋钮步长管理
        └── app_settings_page.dart              # 明暗皮肤切换、双币汇率、音效/触觉/陀螺仪开关

test/
├── core/money_test.dart
├── domain/budget_calculator_test.dart          # 核心账务公式与胶囊归一化单元测试
├── data/drift_ledger_repository_test.dart      # 内存 SQLite 事务一致性与外键回滚测试
└── theme_engine/theme_manifest_test.dart       # capsule_light / capsule_dark JSON 契约反序列化测试
```

### 2.2 模块依赖边界纪律（静态检查约束）

| 模块 | 允许依赖 | 严禁依赖 |
| --- | --- | --- |
| `core` | 仅 Dart SDK / `intl`（`feedback` 子模块允许 `audioplayers` 与 Flutter `services.dart`） | `domain`, `data`, `theme_engine`, `features` |
| `domain` | 仅 `core` 与 Dart SDK | `package:flutter/*`, `package:drift/*`, `package:forge2d/*`, `data`, `features`, `theme_engine` |
| `theme_engine` | `core`, `package:flutter/services.dart`, `package:flutter/painting.dart` | `data`, `features`, `domain/repositories` |
| `data` | `core`, `domain`, `package:drift/*`, `sqlite3_flutter_libs`, `path_provider` | `package:flutter/widgets.dart`, `features`, `theme_engine` |
| `features` | `core`, `domain`, `theme_engine`, `flutter_riverpod`, `forge2d`, `sensors_plus` | **禁止直接导入 `data/db/**` 或直接操作 SQLite Table**（一律通过 `domain/repositories` Provider 间接访问） |

---

## 3. Drift (SQLite) 数据库与表结构设计

### 3.1 数据库引擎参数配置

在 `AppDatabase.migration.beforeOpen` 中强制执行以下 SQLite PRAGMA：

```sql
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA temp_store = MEMORY;
```

- **`WAL` 模式**：支持 Riverpod 响应式只读流与写入事务并发无阻塞。
- **`foreign_keys = ON`**：由 SQLite 底层强制保障外键完整性（包括防止误删含流水分类的 `ON DELETE RESTRICT`）。
- **金额字段规范**：所有金额字段统一命名以 `_minor` 结尾，类型固定为 SQLite `INTEGER`（64 位有符号整型），严禁使用 `REAL`。

### 3.2 实体关系图（ER Diagram）

```mermaid
erDiagram
    monthly_ledgers ||--o{ budget_categories : "contains"
    monthly_ledgers ||--o{ fixed_bills : "escrows"
    monthly_ledgers ||--o{ transactions : "records"
    budget_categories ||--o{ fixed_bills : "classifies"
    budget_categories ||--o{ transactions : "classifies"
    fixed_bills |o--o| transactions : "settled_by"

    monthly_ledgers {
        TEXT id PK
        TEXT year_month UK
        TEXT base_currency
        INTEGER total_budget_minor
        INTEGER is_cloned_from_prev
        INTEGER created_at
        INTEGER updated_at
    }

    budget_categories {
        TEXT id PK
        TEXT ledger_id FK
        TEXT template_key
        TEXT name
        TEXT color_token
        TEXT icon_key
        INTEGER quota_minor
        INTEGER custom_knob_step_minor
        INTEGER sort_order
        INTEGER is_archived
        INTEGER created_at
        INTEGER updated_at
    }

    fixed_bills {
        TEXT id PK
        TEXT ledger_id FK
        TEXT category_id FK
        TEXT title
        INTEGER amount_minor
        INTEGER due_day
        INTEGER is_recurring
        TEXT status
        INTEGER paid_at
        TEXT settled_transaction_id FK
        TEXT note
        INTEGER created_at
        INTEGER updated_at
    }

    transactions {
        TEXT id PK
        TEXT ledger_id FK
        TEXT category_id FK
        TEXT type
        TEXT source
        INTEGER amount_minor
        TEXT original_currency
        INTEGER original_amount_minor
        INTEGER fx_rate_e4_snapshot
        INTEGER occurred_at
        TEXT occurred_date
        TEXT note
        INTEGER capsule_count_hint
        TEXT fixed_bill_id FK
        INTEGER created_at
        INTEGER updated_at
    }

    app_settings {
        INTEGER id PK
        TEXT active_theme_id
        INTEGER follow_system_brightness
        TEXT base_currency
        TEXT secondary_currency
        INTEGER show_secondary_currency
        INTEGER fx_rate_e4
        INTEGER fx_updated_at
        INTEGER sound_enabled
        INTEGER haptics_enabled
        INTEGER gyro_gravity_enabled
        INTEGER month_start_day
        TEXT pending_tray_draft_json
        INTEGER onboarding_completed
        INTEGER updated_at
    }
```

### 3.3 五张核心表详细规格

#### 表 1：`monthly_ledgers`（月度总账本 / 机台）

| 字段名 | SQLite 类型 | 约束 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4，月度账本主键 |
| `year_month` | `TEXT` | `NOT NULL UNIQUE CHECK(length(year_month) = 7)` | 归属自然月，格式 `YYYY-MM`（如 `'2026-12'`），字典序即时间序 |
| `base_currency` | `TEXT` | `NOT NULL DEFAULT 'CNY'` | 本月主记账币种代码（ISO 4217） |
| `total_budget_minor` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(total_budget_minor >= 0)` | 本月预算总额（分），事务内严格等于该月所有分类 `quota_minor` 之和 |
| `is_cloned_from_prev` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(is_cloned_from_prev IN (0,1))` | 是否由上一月模板自动克隆生成 |
| `created_at` | `INTEGER` | `NOT NULL` | 创建时间戳（UTC Epoch ms） |
| `updated_at` | `INTEGER` | `NOT NULL` | 最近更新时间戳（UTC Epoch ms） |

- **索引**：`UNIQUE INDEX idx_monthly_ledgers_ym ON monthly_ledgers(year_month);`

#### 表 2：`budget_categories`（月度分类配额 / 亚克力管槽）

> 采用**按月独立行 + 跨月 `template_key` 逻辑标识**设计：修改 1 月配额或删除分类绝不污染 12 月历史账本，同时可通过 `template_key` 毫秒级查询同一分类近 6 个月柱状图趋势。

| 字段名 | SQLite 类型 | 约束 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4，当月分类实例主键 |
| `ledger_id` | `TEXT` | `NOT NULL REFERENCES monthly_ledgers(id) ON DELETE CASCADE` | 所属月度账本 |
| `template_key` | `TEXT` | `NOT NULL` | 跨月稳定逻辑键（预置 `'rent'`/`'food'`/`'travel'`/`'utilities'`/`'clothing'`/`'fun'`，自定义为 UUID） |
| `name` | `TEXT` | `NOT NULL CHECK(length(name) BETWEEN 1 AND 16)` | 分类显示名（UI 建议 `1–8` 字符） |
| `color_token` | `TEXT` | `NOT NULL CHECK(color_token IN ('mint','peach','sky','sage','rose','lavender'))` | 绑定 `ThemeManifest.palette.capsuleColors` 与 `capsuleSprites` 键名 |
| `icon_key` | `TEXT` | `NULL` | 可选语义图标键（小票/芯片辅助展示） |
| `quota_minor` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(quota_minor >= 0)` | 该分类当月预算配额（分） |
| `custom_knob_step_minor` | `INTEGER` | `NULL CHECK(custom_knob_step_minor IS NULL OR custom_knob_step_minor > 0)` | 用户自定义旋钮步长（分）；`NULL` 表示采用自动 Nice Step 算法 |
| `sort_order` | `INTEGER` | `NOT NULL DEFAULT 0` | 管架从左至右排序序号（0 起） |
| `is_archived` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(is_archived IN (0,1))` | 软归档标记（保护历史流水外键完整性） |
| `created_at` | `INTEGER` | `NOT NULL` | 创建时间戳（ms） |
| `updated_at` | `INTEGER` | `NOT NULL` | 更新时间戳（ms） |

- **约束与索引**：
  - `UNIQUE(ledger_id, template_key)`（同一月份不允许重复逻辑分类）
  - `INDEX idx_budget_categories_ledger_sort ON budget_categories(ledger_id, is_archived, sort_order);`（主舞台管架加载）
  - `INDEX idx_budget_categories_template ON budget_categories(template_key, ledger_id);`（详情卡近 6 个月趋势聚合）

#### 表 3：`fixed_bills`（固定账单封存单）

| 字段名 | SQLite 类型 | 约束 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `ledger_id` | `TEXT` | `NOT NULL REFERENCES monthly_ledgers(id) ON DELETE CASCADE` | 所属月度账本 |
| `category_id` | `TEXT` | `NOT NULL REFERENCES budget_categories(id) ON DELETE RESTRICT` | 归属预算分类（禁止硬删有账单的分类） |
| `title` | `TEXT` | `NOT NULL CHECK(length(title) BETWEEN 1 AND 32)` | 账单名称（如 `'房租'`、`'电费'`） |
| `amount_minor` | `INTEGER` | `NOT NULL CHECK(amount_minor > 0)` | 封存预扣金额（分） |
| `due_day` | `INTEGER` | `NULL CHECK(due_day IS NULL OR (due_day BETWEEN 1 AND 31))` | 每月预计到期日（仅展示提示） |
| `is_recurring` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(is_recurring IN (0,1))` | 新月自动克隆时是否延续生成 `'unpaid'` 封存单 |
| `status` | `TEXT` | `NOT NULL DEFAULT 'unpaid' CHECK(status IN ('unpaid','paid','cancelled'))` | 状态：未交封存 / 已核销 / 已取消 |
| `paid_at` | `INTEGER` | `NULL` | 点击「交了」核销的时间戳（ms）；仅 `status = 'paid'` 非空 |
| `settled_transaction_id` | `TEXT` | `NULL REFERENCES transactions(id) ON DELETE SET NULL` | 核销生成的对应流水 ID |
| `note` | `TEXT` | `NOT NULL DEFAULT ''` | 账单备注 |
| `created_at` | `INTEGER` | `NOT NULL` | 创建时间戳（ms） |
| `updated_at` | `INTEGER` | `NOT NULL` | 更新时间戳（ms） |

- **索引**：
  - `INDEX idx_fixed_bills_ledger_status ON fixed_bills(ledger_id, status);`（计算 `totalUnpaidEscrow`）
  - `INDEX idx_fixed_bills_category_status ON fixed_bills(category_id, status);`（单管封存块与详情卡查询）

#### 表 4：`transactions`（每一笔消费与核销流水）

| 字段名 | SQLite 类型 | 约束 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `ledger_id` | `TEXT` | `NOT NULL REFERENCES monthly_ledgers(id) ON DELETE CASCADE` | 所属月度账本 |
| `category_id` | `TEXT` | `NOT NULL REFERENCES budget_categories(id) ON DELETE RESTRICT` | 归属预算分类 |
| `type` | `TEXT` | `NOT NULL DEFAULT 'expense' CHECK(type IN ('expense','refund'))` | `expense` 增加 `spent`；`refund` 冲减 `spent` |
| `source` | `TEXT` | `NOT NULL CHECK(source IN ('knob_quick','manual_drawer','fixed_bill_settlement'))` | 来源：旋钮快记 / 精确记一笔 / 固定账单核销 |
| `amount_minor` | `INTEGER` | `NOT NULL CHECK(amount_minor > 0)` | 换算后主币金额绝对值（分）；方向由 `type` 决定 |
| `original_currency` | `TEXT` | `NOT NULL DEFAULT 'CNY'` | 用户录入时的原始币种（`'CNY'` / `'JPY'`） |
| `original_amount_minor` | `INTEGER` | `NOT NULL CHECK(original_amount_minor > 0)` | 原始币种金额（`CNY` 为分，`JPY` 为整円） |
| `fx_rate_e4_snapshot` | `INTEGER` | `NOT NULL DEFAULT 10000 CHECK(fx_rate_e4_snapshot > 0)` | 记账时刻汇率快照（定点 `×10000`，主币为 `10000`，如 `1 CNY = 24.15 JPY` 记为 `241500`） |
| `occurred_at` | `INTEGER` | `NOT NULL` | 消费发生时间戳（ms） |
| `occurred_date` | `TEXT` | `NOT NULL CHECK(length(occurred_date) = 10)` | 冗余日维度 `'YYYY-MM-DD'`，加速「每一笔」按日分组 |
| `note` | `TEXT` | `NOT NULL DEFAULT ''` | 消费备注（如 `'和朋友吃火锅'`） |
| `capsule_count_hint` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(capsule_count_hint >= 1)` | 旋钮合并提交时的胶囊颗数提示 |
| `fixed_bill_id` | `TEXT` | `NULL REFERENCES fixed_bills(id) ON DELETE SET NULL` | 若由固定账单核销生成，指向源账单 ID |
| `created_at` | `INTEGER` | `NOT NULL` | 创建时间戳（ms） |
| `updated_at` | `INTEGER` | `NOT NULL` | 更新时间戳（ms） |

- **索引**：
  - `INDEX idx_transactions_ledger_date ON transactions(ledger_id, occurred_date DESC, occurred_at DESC);`（「每一笔」列表分页与按日分组）
  - `INDEX idx_transactions_category_type ON transactions(category_id, type);`（分类 `spent` 聚合）
  - `INDEX idx_transactions_fixed_bill ON transactions(fixed_bill_id);`（删账回滚反查）

#### 表字段 ↔ Domain 实体映射约定（`DriftLedgerRepository`）

为保持 SQLite 严格约束（正整数金额 + 显式枚举）与纯 Dart 领域层（`lib/domain/models/*.dart`）的简洁性，Repository 映射层执行如下无损双向转换：

| SQLite 列 / 值 | Domain 模型属性 / 枚举 | 映射规则 |
| --- | --- | --- |
| `budget_categories.color_token` | `BudgetCategory.colorKey` (`CapsuleColorKey`) | 精确按枚举名映射（`mint`/`peach`/`sky`/`sage`/`rose`/`lavender`） |
| `budget_categories.custom_knob_step_minor` | `BudgetCategory.quickDispenseStep` (`Money?`) | `null` ↔ `null`，正整数 ↔ `Money(v)` |
| `fixed_bills.status` (`'unpaid'`/`'paid'`/`'cancelled'`) | `FixedBill.isPaid` | 查询活跃未取消账单时过滤 `status != 'cancelled'`，`'paid'` → `isPaid = true`，`'unpaid'` → `isPaid = false` |
| `fixed_bills.settled_transaction_id` | `FixedBill.linkedTransactionId` | 1:1 可空外键字符串 |
| `transactions.type` + `amount_minor` (`> 0`) | `LedgerTransaction.amount` (`Money`) | `type == 'expense'` → `+Money(amountMinor)`；`type == 'refund'` → `-Money(amountMinor)` |
| `transactions.source` | `LedgerTransactionSource` | `'knob_quick'` ↔ `knobDispense` · `'manual_drawer'` ↔ `manualEntry` · `'fixed_bill_settlement'` ↔ `fixedBillSettlement` |
| `transactions.fixed_bill_id` | `LedgerTransaction.linkedFixedBillId` | 1:1 可空外键字符串 |
| `transactions.original_currency` / `original_amount_minor` | `LedgerTransaction.currencyCode` / `originalAmount` | 主币记账时 `originalAmount` 可省略或与 `amount` 等值，外币记账保留原币 `Money` 与汇率快照 `fx_rate_e4_snapshot` |

#### 表 5：`app_settings`（单行强类型全局配置表）

> 采用 `id = 1` 单行强类型表而非自由 KV 字符串表，让 Drift 编译期校验所有配置字段类型并自动支持表结构迁移。

| 字段名 | SQLite 类型 | 约束 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `id` | `INTEGER` | `PRIMARY KEY CHECK(id = 1)` | 强制全局唯一配置行 |
| `active_theme_id` | `TEXT` | `NOT NULL DEFAULT 'capsule_light'` | 当前生效主题包 ID（`capsule_light` / `capsule_dark` / 未来皮肤） |
| `follow_system_brightness` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(follow_system_brightness IN (0,1))` | 是否跟随系统深浅色自动在 light/dark 变体间切换 |
| `base_currency` | `TEXT` | `NOT NULL DEFAULT 'CNY'` | 主记账币种 |
| `secondary_currency` | `TEXT` | `NOT NULL DEFAULT 'JPY'` | 副参考币种 |
| `show_secondary_currency` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(show_secondary_currency IN (0,1))` | 小票与抽屉是否显示副币参考 |
| `fx_rate_e4` | `INTEGER` | `NOT NULL DEFAULT 241500 CHECK(fx_rate_e4 > 0)` | 参考汇率定点值（`241500` = `1 CNY ≈ 24.1500 JPY`） |
| `fx_updated_at` | `INTEGER` | `NULL` | 汇率最近手动校准时间（ms） |
| `sound_enabled` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(sound_enabled IN (0,1))` | 机械音效开关 |
| `haptics_enabled` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(haptics_enabled IN (0,1))` | 触觉振动开关 |
| `gyro_gravity_enabled` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(gyro_gravity_enabled IN (0,1))` | 陀螺仪微重力联动开关 |
| `month_start_day` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK(month_start_day BETWEEN 1 AND 28)` | 账期起始日（V1.0 固定为 `1`，预留发薪日周期扩展） |
| `pending_tray_draft_json` | `TEXT` | `NULL` | 未提交接盘胶囊 JSON 草稿（含 `yearMonth` 与 `items[]`，冷启动恢复防丢账） |
| `onboarding_completed` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK(onboarding_completed IN (0,1))` | 首次引导完成状态 |
| `updated_at` | `INTEGER` | `NOT NULL` | 更新时间戳（ms） |

### 3.4 关键 ACID 事务一致性规则

所有写操作必须经由 `AppDatabase.transaction(() async { ... })` 原子提交，杜绝中间态脏数据：

1. **`ensureMonthLedger(YearMonth target)`（月度账本懒加载与模板克隆）**：
   - 在单一写事务内先按 `year_month` 查询；若已存在直接返回。
   - 若不存在：查询 `year_month < target` 的最近一个 `monthly_ledgers` 作为模板；插入新 `monthly_ledgers`；复制模板中 `is_archived = 0` 的全部 `budget_categories`（生成新 UUID、保留 `template_key` 与 `quota_minor`）；按新旧分类 ID 映射表复制模板中 `is_recurring = 1 AND status != 'cancelled'` 的 `fixed_bills`（重置 `status = 'unpaid'`、`paid_at = NULL`、`settled_transaction_id = NULL`）；重算并写入新月 `total_budget_minor = SUM(quota_minor)`。
2. **`commitTrayItems(String ledgerId, List<PendingCapsuleItem> items)`（托盘合并提交）**：
   - 按 `categoryId` 分组汇总 `amountMinor` 与 `capsuleCount`。
   - 事务内批量插入分组后的 `transactions`（`source = 'knob_quick'`），并清空 `app_settings.pending_tray_draft_json = NULL`。
   - 返回新生成的 `List<String> transactionIds` 供 3 秒撤销条使用（点击撤销即在单事务内按该 ID 列表删除）。
3. **`settleFixedBill(String billId, {int? actualPaidMinor})`（固定账单「交了」核销）**：
   - 事务内校验目标账单存在且 `status == 'unpaid'`（防止并发双击重复核销！若已为 `'paid'` 则幂等返回错误/忽略）。
   - 确定 `paidAmount = actualPaidMinor ?? bill.amountMinor`（校验 `> 0`）。
   - **严格外键写入顺序**：① 先 `INSERT INTO transactions`（设置 `fixed_bill_id = bill.id`，`source = 'fixed_bill_settlement'`，`amount_minor = paidAmount`）；② 再 `UPDATE fixed_bills SET status = 'paid', paid_at = now, settled_transaction_id = tx.id WHERE id = bill.id`。
4. **`deleteTransaction(String txId, {FixedBillDeletePolicy? policy})`（删账与固定账单回滚）**：
   - 事务内查询 `tx`：
     - 若 `tx.fixed_bill_id == null`：直接 `DELETE FROM transactions WHERE id = txId`。
     - 若 `tx.fixed_bill_id != null`：必须携带显式 `policy`（`revertToUnpaid` 或 `cancelBill`）：
       ① 先 `UPDATE fixed_bills SET status = ('unpaid' | 'cancelled'), paid_at = NULL, settled_transaction_id = NULL WHERE id = tx.fixed_bill_id`（先解除循环外键指向）；
       ② 再 `DELETE FROM transactions WHERE id = txId`。
5. **`saveCategoryQuotas(String ledgerId, List<CategoryDraft> drafts)`（配额管理与总额同步）**：
   - 事务内依次执行新增、更新、排序、软归档校验（欲归档分类存在 `'unpaid'` 固定账单时抛出 `HasUnpaidBillsException` 阻断）。
   - 执行聚合校验 `SELECT COALESCE(SUM(quota_minor), 0) FROM budget_categories WHERE ledger_id = ?` 并同步更新 `monthly_ledgers.total_budget_minor`，严格维持 $B_{\text{total}} \equiv \sum Q_i$。
6. **`recordManualTransaction(...)`（精确记一笔与双币快照）**：
   - 事务内按 `originalCurrency` 决定是否读取当前 `app_settings.fx_rate_e4` 换算 `amountMinor` 并固化 `fx_rate_e4_snapshot`；若由带入托盘草稿触发，同事务清空 `pending_tray_draft_json`。

---

## 4. Riverpod 状态流与 `PhysicsEventBus` 解耦设计

### 4.1 单向数据流与物理指令流架构

```mermaid
flowchart LR
    DB[("Drift SQLite\n(watchStreams)")] --> REPO["DriftLedgerRepository"]
    REPO --> SNAP["monthlyBudgetSnapshotProvider\n(派生 Provider: 纯 BudgetCalculator)"]
    TRAY["pendingTrayControllerProvider\n(暂存胶囊状态 + 草稿防丢)"] --> SNAP
    MONTH["activeMonthProvider\n(当前查看 YearMonth)"] --> SNAP
    TODAY["currentLocalDateProvider\n(本地日历日期)"] --> SNAP

    SNAP --> UI_HEADER["L4 悬浮翻牌机头"]
    SNAP --> UI_TUBES["L4 管底数字盒 / 详情卡 / 小票 / 流水"]
    SNAP --> UI_CTA["L4 底部胶囊栏"]

    TRAY -- "emit" --> BUS["PhysicsEventBus\n(Broadcast Stream)"]
    ACTIONS["LedgerActionController\n(核销 / 记一笔 / 删改 / 切月)"] -- "emit" --> BUS
    BUS --> FORGE["Forge2DStageController\n(L2 刚体引擎 + Sleep 休眠控制)"]
    BUS --> AUDIO["FeedbackCoordinator\n(音效 + 触觉反馈)"]
```

### 4.2 核心 Riverpod Providers 定义

| Provider 名称 | 类型 | 生命周期 | 职责 |
| --- | --- | --- | --- |
| `appDatabaseProvider` | `Provider<AppDatabase>` | `keepAlive` | 单例 Drift 数据库实例，应用退出释放 |
| `ledgerRepositoryProvider` | `Provider<LedgerRepository>` | `keepAlive` | 注入 `DriftLedgerRepository` |
| `physicsEventBusProvider` | `Provider<PhysicsEventBus>` | `keepAlive` | 广播物理与反馈事件总线，`onDispose` 关闭流 |
| `themeControllerProvider` | `AsyncNotifierProvider<ThemeController, ThemeManifest>` | `keepAlive` | 加载当前 `ThemeManifest`（浅色/暗黑/跟随系统）并缓存预解码资产索引 |
| `activeMonthProvider` | `NotifierProvider<ActiveMonthController, YearMonth>` | `keepAlive` | 维护当前展示的机台月份 |
| `pendingTrayProvider` | `NotifierProvider<PendingTrayController, PendingTrayState>` | `keepAlive` | 维护当前透明接盘中的待提交胶囊队列，同步异步写入草稿 JSON |
| `rawMonthBundleProvider(YearMonth)` | `StreamProvider.autoDispose.family` | `autoDispose` | 合并订阅 Drift 的 `ledger`、`categories`、`fixedBills`、`transactions` 四路实时流 |
| `monthlyBudgetSnapshotProvider(YearMonth)` | `Provider.autoDispose.family<AsyncValue<MonthlyBudgetSnapshot>>` | `autoDispose` | 纯派生：将 `rawMonthBundle` + `pendingTray` + `today` 交由 `BudgetCalculator` 计算出全套 `committed` 与 `effective` 账务快照和 `CapsuleMetrics` |

### 4.3 `PhysicsEventBus` 事件契约（5 大 Sealed Events）

所有发往 L2 物理引擎与音频系统的指令全部收敛为 `lib/domain/events/physics_event_bus.dart` 中的不可变 `sealed class PhysicsEvent`：

```dart
sealed class PhysicsEvent {
  const PhysicsEvent({required this.eventId, required this.timestampMs});
  final String eventId;
  final int timestampMs;
}

enum DispenseDestination {
  /// 旋钮快记：落入透明接盘并保持可点击撤销
  catchTray,
  /// 精确记一笔：落经出料口与接盘后淡出消散（直接落账）
  dischargeFade,
}

/// 1. 掉落胶囊事件（旋钮快记 / 精确记一笔）
final class DispenseCapsuleEvent extends PhysicsEvent {
  const DispenseCapsuleEvent({
    required super.eventId,
    required super.timestampMs,
    required this.categoryId,
    required this.colorToken,
    required this.capsuleCount,
    required this.destination,
    this.pendingItemId,
    this.isFractionalMicro = false,
    this.isOverspendMarker = false,
  });

  final String categoryId;
  final String colorToken;
  /// 实际需要生成的胶囊数（上限 16，小数未跨格时为 1 且 isFractionalMicro=true）
  final int capsuleCount;
  final DispenseDestination destination;
  /// 仅当 destination == catchTray 时非空，用于点击托盘胶囊精准反查撤销
  final String? pendingItemId;
  /// 小数记账未减少整颗数时发射 0.55x 缩微果冻珠反馈
  final bool isFractionalMicro;
  /// 分类已超支时吐出红圈描边标记胶囊，同时触发顶部超支吊牌微摆
  final bool isOverspendMarker;
}

/// 2. 点击托盘胶囊撤销飞回事件
final class UndoCapsuleEvent extends PhysicsEvent {
  const UndoCapsuleEvent({
    required super.eventId,
    required super.timestampMs,
    required this.pendingItemId,
    required this.categoryId,
    required this.colorToken,
  });

  final String pendingItemId;
  final String categoryId;
  final String colorToken;
}

/// 3. 固定账单「交了」拆封倾泻核销事件
final class UnsealEscrowEvent extends PhysicsEvent {
  const UnsealEscrowEvent({
    required super.eventId,
    required super.timestampMs,
    required this.fixedBillId,
    required this.categoryId,
    required this.colorToken,
    required this.dropCapsuleCount,
  });

  final String fixedBillId;
  final String categoryId;
  final String colorToken;
  /// 严格钳位在 1..16，由 EscrowDropPool 对象池承接倾泻淡出
  final int dropCapsuleCount;
}

/// 4. 托盘翻盘 / 点击底部栏提交事件
final class CommitTrayEvent extends PhysicsEvent {
  const CommitTrayEvent({
    required super.eventId,
    required super.timestampMs,
    required this.committedPendingItemIds,
    required this.totalCommittedMinor,
  });

  final List<String> committedPendingItemIds;
  final int totalCommittedMinor;
}

/// 5. 切月 / 初始化 / 全量重算复位事件
final class ResetMonthEvent extends PhysicsEvent {
  const ResetMonthEvent({
    required super.eventId,
    required super.timestampMs,
    required this.targetYearMonth,
    required this.slideDirection,
    required this.tubeSnapshots,
  });

  /// 'YYYY-MM'
  final String targetYearMonth;
  /// -1 向左切上月，0 首次加载/修改历史后同步，+1 向右切下月
  final int slideDirection;
  /// 各分类目标物理状态快照（目标颗数、是否封存、是否超支）
  final Map<String, TubePhysicsSnapshot> tubeSnapshots;
}
```

> **对账兜底机制（State Reconciler）**：当用户在「每一笔」修改/删除流水或在「改配额」更改预算后返回主舞台，`CapsuleMachineStage` 对比最新 `MonthlyBudgetSnapshot` 与物理世界各管当前颗数：若有偏差，静默派发一次 `ResetMonthEvent(slideDirection: 0)` 或逐管差量同步，确保 2D 刚体颗数永不偏离账务真相。

### 4.4 核心交互端到端时序图

```mermaid
sequenceDiagram
    participant User as 用户手势 (L4)
    participant Tray as PendingTrayController
    participant Repo as DriftLedgerRepository
    participant Bus as PhysicsEventBus
    participant Physics as Forge2DStageController (L2)
    participant UI as 翻牌机头 & 数字盒

    Note over User,UI: 场景 A：旋钮快记 100 元 -> 点盘中胶囊撤销飞回
    User->>Tray: 点击「玩」旋钮 (+100 元)
    Tray->>Tray: 追加 PendingCapsuleItem & 异步存草稿
    Tray-->>UI: Riverpod 派生刷新 effectiveRemaining (-100)
    Tray->>Bus: emit DispenseCapsuleEvent(catchTray, pendingItemId)
    Bus->>Physics: 唤醒 Ticker -> 管底出料口生成刚体落入托盘
    User->>Physics: 点击托盘中紫色胶囊 (命中半径 22pt)
    Physics-->>Tray: 返回命中的 pendingItemId
    Tray->>Tray: 移除暂存项 & 更新草稿
    Tray-->>UI: Riverpod 派生恢复 effectiveRemaining (+100)
    Tray->>Bus: emit UndoCapsuleEvent(pendingItemId)
    Bus->>Physics: 唤醒 Ticker -> 贝塞尔弧线飞回「玩」管口消失

    Note over User,UI: 场景 B：固定账单「房租 5,400」点击「交了」核销
    User->>Repo: 点击「交了」settleFixedBill(billId)
    Repo->>Repo: ACID 事务: INSERT tx(5400) + UPDATE bill(paid)
    Repo-->>UI: Riverpod 流刷新: unpaidEscrow -5400, spent +5400 (还能花 Δ=0!)
    Repo->>Bus: emit UnsealEscrowEvent(dropCapsuleCount: 16)
    Bus->>Physics: 唤醒 Ticker -> 封存块消融 + EscrowDropPool 16颗分波倾泻淡出
```

---

## 5. 2D 物理引擎（Forge2D）与 0.5s 自动休眠策略

### 5.1 像素—物理世界换算与刚体参数

- **比例系数**：固定 `PPM = 30.0`（`1.0 meter = 30.0 logical px`，基于 `referenceCanvas = 390×844`）。
- 全部物理常数直接读取当前激活的 `ThemeManifest.physics` 与 `ThemeManifest.layout`，禁止硬编码：
  - 重力：`gravityY = 18.0 m/s²`；陀螺仪水平分量 `gravityX = clamp(accelX * gyroGravityScale, -9.0, 9.0)`（`gyroGravityScale = 6.5`）。
  - 胶囊刚体：圆形/短胶囊碰撞体半径 `r = capsuleRadius / PPM = 11.5 / 30.0 ≈ 0.383 m`，弹性 `restitution = 0.28`，摩擦 `friction = 0.35`，线性阻尼 `linearDamping = 0.25`，角阻尼 `angularDamping = 0.35`。
  - 管壁碰撞盒：每根管槽宽度 `tubeWidth = 54 px (1.80 m)`，高度 `tubeHeight = 296 px (9.87 m)`，管底出料口位于管顶向下 `dispenseNozzleOffsetY = 292 px (9.73 m)`；单管内壁有效宽度略收窄 `4px` 留出亚克力壁厚视觉边距。
- **固定时间步长**：`dtFixed = 1 / 60.0 s`，单帧最大消费 `frameDt <= 0.05 s`，`maxSubSteps = 3`，`velocityIterations = 6`，`positionIterations = 2`。

### 5.2 碰撞过滤掩码（Collision Category Bits）

为防止相邻管内胶囊、托盘胶囊与倾泻淡出对象池胶囊发生跨区干扰，在 Forge2D `Filter` 中划分 5 组位掩码：

| 掩码常量 | 位值 | 可碰撞目标 | 说明 |
| --- | :---: | --- | --- |
| `CAT_TUBE_WALL` | `0x0001` | `CAT_TUBE_CAPSULE` | 每根管槽独立静态 U 形内壁与底阀 |
| `CAT_TUBE_CAPSULE` | `0x0002` | `CAT_TUBE_WALL \| CAT_TUBE_CAPSULE` | 管内常驻余量胶囊（单管上限 16 颗） |
| `CAT_TRAY_WALL` | `0x0004` | `CAT_TRAY_CAPSULE` | 透明接盘底壁与左右挡板 |
| `CAT_TRAY_CAPSULE` | `0x0008` | `CAT_TRAY_WALL \| CAT_TRAY_CAPSULE` | 旋钮掉落的待提交胶囊（全托盘上限 16 颗） |
| `CAT_ESCROW_POOL` | `0x0010` | `CAT_TRAY_WALL`（仅轻碰托盘侧壁后滑落淡出，不与暂存胶囊互撞） | 固定账单拆封 & 精确记账倾泻对象池（上限 16 颗） |

### 5.3 `EscrowDropPool` 对象池防卡顿机制

- 引擎初始化时一次性预创建 `16` 个 `Body`（初始 `setActive(false)`），运行期零 `world.createBody` 峰值分配。
- 收到 `UnsealEscrowEvent(dropCapsuleCount: N)`（$1 \le N \le 16$）时，调度器按每波 `2` 颗、间隔 `45ms` 从池中取出刚体，定位至目标管 `dispenseNozzleOffsetY` 赋予微小随机水平初速 `vx ∈ [-0.8, 0.8] m/s` 下落。
- 当刚体满足 `y > trayBottomY + 24px` 或活跃时长 `> 1200ms` 时，进入 `200ms` 淡出阶段（alpha `1.0 -> 0.0`），完成后立即 `body.setActive(false)` 归还对象池。

### 5.4 0.5s 静止自动休眠策略（Sleep Mode State Machine）

```mermaid
stateDiagram-v2
    [*] --> awake : 页面挂载 / ResetMonthEvent
    awake --> settling : 全部刚体线速度 < 0.08 m/s 且无活跃瞬态动画
    settling --> awake : 任意速度超阈值 / 新事件到达 / 陀螺仪倾斜触发
    settling --> sleeping : 连续静止时长 >= 500ms (sleepDelayMs)
    sleeping --> awake : PhysicsEventBus 新事件 / 有效倾斜脉冲 / 前台恢复
    awake --> sleeping : AppLifecycleState.paused 或 inactive
    settling --> sleeping : AppLifecycleState.paused 或 inactive
```

#### 精确休眠判定与能耗收益
1. **静止检测条件（`isSystemCalm`）**：每物理帧校验以下 4 项同时为真：
   - 所有 `body.isActive == true` 的刚体满足 `linearVelocity.length < sleepVelocityThreshold`（`0.08 m/s`）且 `angularVelocity.abs() < 0.15 rad/s`；
   - 无进行中的撤销飞回贝塞尔曲线动画（`activeUndoFlights.isEmpty`）；
   - 无活跃的拆封/记账倾泻对象池胶囊（`escrowPool.activeCount == 0`）与翻盘提交动画；
   - 所有超支吊牌单摆满足 `|angle| < 0.01 rad` 且 `|angularVelocity| < 0.02 rad/s`。
2. **进入休眠（`calmElapsedMs >= 500`）**：
   - 强制将所有常驻刚体速度归零（`setLinearVelocity(Vector2.zero())`）并调用 `ticker.stop()`，**L2 物理层帧率降至 0 FPS**；
   - 依赖 `RepaintBoundary` 复用 GPU 合成层缓存静帧，无任何重绘开销；
   - 陀螺仪采样从 `60Hz` 降频为 `10Hz` 低功耗监听模式（若设置关闭陀螺仪，则完全取消订阅）。
3. **瞬时唤醒条件（`< 1 帧 / 16ms` 延迟）**：
   - `PhysicsEventBus` 推送任意 5 类事件之一；
   - 低频陀螺仪检测到横向倾斜加速度变化超过死区阈值 `|Δg_x| > 1.2 m/s²` 且当前主舞台处于可见顶层路由；
   - 用户执行管架横滑结束或从后台恢复且存在待同步状态变更。
4. **生命周期安全**：当主舞台被全屏路由（如「每一笔」「改配额」）遮挡或应用切入后台（`paused` / `inactive`）时，立即强制进入 `sleeping` 并释放传感器监听，杜绝后台偷跑电量。

---

## 6. Theme Engine 与未来多形态介质扩展

### 6.1 `ThemeManifest` v1.0 对接契约

`lib/theme_engine/theme_manifest.dart` 与 `assets/themes/<id>/theme_manifest.json` 严格执行以下 4 项跨模块硬约定：

1. **颜色编码**：不透明色为 6 位 `#RRGGBB`，半透明色统一采用 Flutter 惯例 8 位 `#AARRGGBB`（如 `#26FFFFFF`）。
2. **多角度精灵数组**：`layers.capsuleSprites.<color>` 强类型解析为 `List<String>`（每色 2–3 张不同旋转角度渲染图，同时解析器兼容单字符串自动包装为单元素列表）。
3. **包内相对路径**：`layers.*` 与 `audio.*` 均只存主题包内相对路径（如 `layers/l1_machine_back.png`、`sprites/capsule_mint_01.png`、`audio/knob_click.wav`），运行时统一由 `ThemeManifest.resolveAssetPath(relativePath)` 拼装 `assets/themes/<id>/`（V1.5 扩展远端下载主题时仅替换前缀为本地缓存目录，业务代码零改动）。
4. **局部坐标锚点**：`layout.dispenseNozzleOffsetY = 292` 表示相对单根亚克力管顶部（`tubeHeight = 296`）的局部纵向偏移，即管底胶囊出料口中心坐标。

### 6.2 多介质渲染策略扩展（V1.5 就绪）

```dart
enum BudgetMediumType {
  discreteCapsule,   // V1.0: 分体式果冻胶囊 / V1.5 一体式扭蛋球
  linearFader,       // V1.5: 工业调音台推子（机械滑槽）
  continuousLiquid,  // V1.5: 玻璃调香瓶（连续液面晃动）
}
```

主舞台容器根据 `themeManifest.mediumType` 从 `MediumStageAdapterRegistry` 解析对应的 `MediumStageAdapter` 实现（与 `theme_manifest_spec.md` §1/§3.1 命名完全一致）：
- 所有介质共享同一套 `MonthlyBudgetSnapshot`、`BudgetCalculator`、`DriftLedgerRepository` 与 `PhysicsEventBus`；
- 仅替换 L1/L2/L3 的可视化表现与 L4 控件形态（例如 `linearFader` 将扭蛋旋钮替换为滑动推子并禁用离散掉落，而账务公式与数据库表结构 100% 保持不变）。

---

## 7. 音效池与触觉反馈协调器（`FeedbackCoordinator`）

为确保密集操作（如连续旋转旋钮或 16 颗房租胶囊倾泻）音效清脆不爆音、低延迟无卡顿，`lib/core/feedback/feedback_coordinator.dart` 遵循以下规格：

1. **主题切换预加载**：每当 `themeControllerProvider` 切换到新主题时，预加载 `ThemeManifest.audio` 中的全部 7 条短音频（`knobClick`, `capsuleDrop`, `capsuleCollide`, `capsuleUndo`, `trayCommit`, `escrowUnseal`, `receiptSlide`）至低延迟播放池（`PlayerMode.lowLatency`，并发声道上限 `4`）。
2. **物理碰撞音节流**：`capsuleCollide` 设置 `55ms` 冷却窗口且按碰撞法向冲量映射音量 `volume = clamp(impulse / 6.0, 0.12, 0.75)`，防止 16 颗胶囊同时落地产生破音。
3. **权限与静音尊重**：统一读取 `app_settings.sound_enabled` 与 `haptics_enabled`，并遵循 iOS 硬件静音开关（`AVAudioSessionCategory.ambient`，不打断用户正在播放的背景音乐）。
