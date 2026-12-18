# 余粒

**余粒** 虽然现在市面上的记账应用没有一万个也有一千个了，但我还是开发了这款APP，这是一款采用 2.5D 物理交互与「分体式果冻胶囊机」隐喻设计的 Flutter 跨平台月度预算记账应用。每个预算分类以透明亚克力管呈现，花钱即扭转旋钮掉落果冻胶囊，未交固定账单以磨砂封存块预扣并支持「已支付」拆封核销，让预算余量具备直观的实体重量与触觉反馈。

## 0.2.0 更新

Android使用「余粒」名称和新图标。并加入了加载动画：

冷启动时，果冻依次吞下三颗胶囊，再展开到记账首页。每次吞咽单独触发音效，跟随应用音效开关。开启系统的减少动态效果选项后，应用直接进入首页。

![余粒启动动画与首页转场](docs/startup-preview/integrated.png)

## 核心特性

- **物理胶囊预算机**：基于 `Forge2D` 实时刚体物理与设备倾角感应，默认月预算 ¥1,500（吃饭 / 水果 / 衣物 / 日用 / 零食 / 其他 6 个分类），支持旋钮快捷记账、托盘暂存与一键撤销。
- **拟物雕塑机械计算器 & 定制中文日历**：长按旋钮打开精确记账计算器，带弹簧按压动效与程序化机械按键音效。
- **固定账单预扣与拆封核销**：未支付账单在对应管内封存预扣，核销时 1:1 转为流水且不重复扣减，跨月自动续期。
- **三材质 × 日夜双模式换肤**：奶油白陶瓷、精密银色、透明水晶，支持墨滴翻转与屏幕中心向外扩散的主题切换动效。
- **流水与统计**：月份 / 分类横向筛选、搜索、编辑删除；消耗节奏、分类占比、每日趋势、环比与固定支出占比分析。
- **精确整数分账务引擎**：全链路 `Money(int minorUnits)`，本地持久化并随系统日历自动切换月份。

## 目录结构

```text
├── assets/
│   ├── audio/        # 三次吞咽的独立音效
│   ├── branding/     # 余粒图标原图
│   ├── fonts/        # HarmonyOS Sans SC + Space Grotesk Bold
│   └── themes/       # 6 套主题包清单（3 材质 × 日/夜）
├── docs/stage0/      # 产品与架构规格文档
├── lib/
│   ├── app/          # 应用根装配、导航壳与全局主题
│   ├── core/money/   # 整数分金额值对象
│   ├── data/storage/ # 跨平台本地存储
│   ├── domain/       # 领域模型、账务计算器与统计分析
│   ├── features/     # 机台 / 流水 / 统计 / 设置
│   ├── shared/       # 导航栏、粘性切换器、日期选择器、主题动效
│   └── theme_engine/ # 主题清单解析与管理
└── test/             # 单元测试、物理测试与 Widget 测试
```

## 本地运行

本次验证使用 Flutter 3.50.3 和 Dart 3.14.3。首次启动时，上月、本月和下月均无流水或固定账单，每月预算为 ¥1,500。已有账本会从本地恢复。

本应用使用 **HarmonyOS Sans SC**（Copyright 2021 Huawei Device Co., Ltd.）。首次构建前，请阅读[字体协议](https://github.com/openharmony/utils_system_resources/blob/master/LICENSE_Fonts)。同意后，在项目根目录运行以下 PowerShell 命令，下载并校验[华为原版字体包](https://developer.huawei.com/images/download/general/HarmonyOS-Sans.zip)，提取三个字重及随附许可。也可手动将压缩包中 HarmonyOS_Sans_SC 目录的 Regular、Medium、Bold 三个 TTF 和 LICENSE.txt 放入 `assets/fonts/`。Space Grotesk 使用 [SIL OFL 1.1](assets/fonts/OFL.txt)。

```powershell
./tool/setup_fonts.ps1
```

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d chrome   # 也可连接 Android 设备运行
```
