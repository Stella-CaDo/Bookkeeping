# 余粒

**把每月预算装进六根胶囊管，转动旋钮，看见预算还剩多少。**

[**下载 Android APK · v0.2.0（69.3 MB）**](https://github.com/Stella-CaDo/Bookkeeping/releases/download/v0.2.0/yuli-0.2.0.apk)　·　[最新版与更新说明](https://github.com/Stella-CaDo/Bookkeeping/releases/latest)　·　[本地运行](#本地运行)

市面上的记账应用已经很多了，我还是做了余粒。我想在记完一笔钱的时候，能直接看到这个月还剩多少、接下来每天能花多少。于是我把预算做成了一台胶囊机。转一下旋钮，胶囊落进托盘，管里的余量也跟着变了。

> Android 测试包使用调试密钥签名。与上一版 0.1.0 测试包签名一致，可以直接覆盖安装。账本保存在本地，更新前建议备份，别先卸载或清除应用数据。

## 界面预览

下面三张图来自同一个示例账本。12 月预算为 **¥1,500**，记了 **8 笔**，共花 **¥120**。剩下 20 天，平均每天还可以花 **¥69**。

| 机台 · 还剩多少 | 流水 · 花在哪里 | 统计 · 花得快吗 |
| :---: | :---: | :---: |
| ![六分类胶囊机台，本月还可花 1380 元](docs/screenshots/machine.png) | ![按日期分组的支出流水和每日小计](docs/screenshots/ledger.png) | ![月份进度、预算消耗与分类支出图](docs/screenshots/stats.png) |

| 精确记账 | 预算与外观设置 | 深色机台 |
| :---: | :---: | :---: |
| ![长按吃饭旋钮，输入 23.68 元](docs/screenshots/calculator.png) | ![调整月预算、分类金额、材质和音效](docs/screenshots/settings.png) | ![深色模式下的六根彩色胶囊管](docs/screenshots/dark.png) |

## 怎么记一笔

- **午饭正好 20 元**，点一下「吃饭」旋钮。按默认设置，一粒代表 20 元。核对托盘里的金额后点「记下」，记错了可以在 5 秒内撤销。
- **午饭花了 23.68 元**，长按「吃饭」旋钮打开计算器，输入准确金额。可以改日期、写备注，再点「记下」。
- **想查上周的午饭**，在「流水」里切换月份，按分类筛选或搜索备注。点开一笔记录就能编辑或删除。

## 预算怎么管

| 功能 | 用法 |
| --- | --- |
| 月预算与分类 | 在「设置」中调整总预算、分类额度和每次旋钮的金额。新账本默认每月 ¥1,500，流水和固定账单为空。 |
| 固定账单 | 为房租、订阅等预留预算。待交金额以磨砂块显示，标记「已支付」后转入流水，不会重复扣减。 |
| 消费节奏 | 对照月份进度和预算消耗，查看分类占比、每日趋势、按月对比和固定支出占比。 |
| 外观与手感 | 三种材质各有浅色和深色模式。胶囊随设备倾斜滚动，机械音效可单独开关。 |

### 0.2.0 启动动画

冷启动时，果冻依次吞下三颗胶囊，随后展开到记账机台。吞咽声跟随音效开关，开启系统的减少动态效果选项可跳过动画。

![果冻吞下胶囊后展开到机台的连续画面](docs/startup-preview/integrated.png)

## 开发说明

余粒使用 Flutter 和 Riverpod 构建，胶囊的碰撞与滚动由 Forge2D 模拟。金额以整数分保存和计算，账本按自然月切换。

### 目录结构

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

### 本地运行

验证环境为 Flutter 3.50.3 和 Dart 3.14.3。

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
