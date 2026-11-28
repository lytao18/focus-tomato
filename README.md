# 专注番茄 FocusTomato

原生 Apple 平台的专注计时 + 待办 + 课表工具。用 SwiftUI、SwiftData 和 EventKit 写成，数据默认只保存在本机，不需要账号，也不会上传任何内容。

- 平台：macOS 14+、iPadOS 17+（iPhone 布局预留，暂未专门适配）
- 技术栈：SwiftUI / SwiftData / EventKit / Vision / Swift Package Manager
- 许可证：[MIT](LICENSE)
- 状态：个人自用项目，功能已覆盖 M1–M5；未上架 App Store，云同步（M3）尚未实现

> 这是一个“本地优先”的专注工具，不是 SaaS。日历只作为课表和专注记录的可视化投影，课表数据本身仍保存在 App 内。

## 目录

- [功能特性](#功能特性)
- [系统要求](#系统要求)
- [快速开始](#快速开始)
- [在另一台 Mac 上完整部署](#在另一台-mac-上完整部署)
- [在 iPad 上安装](#在-ipad-上安装)
- [使用指南](#使用指南)
- [课表导入格式](#课表导入格式)
- [数据、备份与迁移](#数据备份与迁移)
- [项目结构](#项目结构)
- [架构说明](#架构说明)
- [开发与测试](#开发与测试)
- [上传到 GitHub](#上传到-github)
- [已知限制](#已知限制)
- [路线图](#路线图)
- [常见问题](#常见问题)
- [贡献](#贡献)
- [许可证](#许可证)

## 功能特性

### 专注计时

- 倒计时 / 正计时双模式，可绑定具体待办事项。
- 专注、短休息、长休息时长可调；支持每 N 个番茄后长休息。
- 阶段结束通知；可选择自动接续下一阶段。
- macOS 菜单栏常驻，显示当前阶段与剩余时间。
- 会话写入 SwiftData，App 退出后仍可恢复统计。

### 待办事项

- 新建、编辑、完成、删除待办；支持优先级、目标专注时长和截止时间。
- 待办列表与详情页显示“还有 X 天 Y 小时 / 已逾期 X 小时”，每分钟自动刷新，逾期标红。
- 可从待办直接启动专项计时，把专注会话归到该事项。
- 每日总结按事项聚合专注时长与完成次数。

### 日历协同（EventKit）

- 读取用户勾选的日历，展示今天 / 未来 7 天的日程。
- 可开关“把专注记录写入「专注」日历”：仅未中断且满 1 分钟的工作会话会写入。
- 课表可一键写入「课表」日历：按周逐条生成单次事件，不使用 RRULE。
- 事件带 `focustomato://session/<uuid>` 或 `focustomato://course/<courseID>/<yyyyMMdd>` 标记，重复写入不会产生重复事件。
- 删除课程时可同步删除「课表」日历中对应的历史事件，其它日历不受影响。

### 课表

- 三种录入方式：课表截图 OCR、Excel（`.xlsx` / `.xlsm`）、CSV / TSV / TXT，另外支持手动添加。
- 导入后进入复核页：逐条校正课程名、星期、节次、地点、教师、周次后再保存。
- 支持学生 / 教师两种身份：学生显示教师，教师可填“班级”。
- 支持“第几周到第几周”和单双周：
  - **单周** = 奇数周上课（1、3、5…）
  - **双周** = 偶数周上课（2、4、6…）
  - **单双周 / 每周** = 每周都上
- 课表默认只显示当前教学周的课程，可切到“全部”查看整学期。
- 地点 / 教师默认一门课一套；导入时按同名课程同步，后续可在单条课程里单独修改。
- 支持清理旧课表：按勾选时段批量删除、按课程名整门删除、按星期整天删除、整学期全删，并同步清理日历事件。

### 统计

- 今日专注时长、番茄数、完成事项数。
- 近 7 天柱状图。
- 每日按事项汇总。
- 统计口径固定：专注时长 = 工作阶段且未中断（含正计时）；番茄数 = 仅倒计时工作阶段自然到点；总次数 = 已完成的工作会话。

## 系统要求

| 项目 | 要求 |
| --- | --- |
| macOS | 14.0 或更高 |
| iPadOS | 17.0 或更高 |
| Xcode | 16 或更高；已在 Xcode 27.2（Swift 6.4.2）验证 |
| xcodegen | 可选，仅修改 `project.yml` 后重新生成工程时需要；已在 2.48.0 验证 |
| Apple ID | 只跑 macOS 不需要；装 iPad 需要免费 Apple ID（或付费开发者账号） |
| 网络 | 克隆 / 下载依赖时需要；App 运行时不需要 |

工程使用本地 Swift Package `FocusCore`，没有第三方二进制依赖。

## 快速开始

```bash
git clone <你的仓库地址> focus-tomato
cd focus-tomato
open FocusTomato.xcodeproj
```

然后在 Xcode 中：

1. 左侧选择 `FocusTomato` target。
2. 打开 **Signing & Capabilities**。
3. macOS 本机运行可以直接用 ad-hoc 签名（工程已配置 `CODE_SIGN_IDENTITY[sdk=macosx*] = "-"`）；如果 Xcode 要求选择 Team，选自己的 `Personal Team` 即可。
4. 右上角运行目标选 **My Mac**，点 Run。
5. 首次打开到「日历」Tab，按提示授予日历权限；不授权也能使用计时、待办和统计。

命令行构建：

```bash
# macOS
xcodebuild -project FocusTomato.xcodeproj -scheme FocusTomato \
  -configuration Debug -destination 'platform=macOS' build

# iOS，只验证编译，不签名
xcodebuild -project FocusTomato.xcodeproj -scheme FocusTomato \
  -configuration Debug -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

## 在另一台 Mac 上完整部署

以下流程适用于“把项目拷到另一台 Mac，从零跑起来”。不需要拷贝 `DerivedData`、`FocusCore/.build` 或任何本机缓存。

### 1. 准备 Xcode

1. 从 App Store 安装 Xcode（建议与源码作者一致或更新）。
2. 首次启动 Xcode，同意许可协议并安装附加组件。
3. 确认命令行工具指向 Xcode：

   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   xcodebuild -version
   ```

### 2. 拿到源码

二选一：

```bash
# 方式 A：Git
git clone <你的仓库地址> focus-tomato
cd focus-tomato

# 方式 B：源码压缩包
unzip FocusTomato-0.1.0-source.zip
cd focus-tomato
```

如果拿到的是压缩包，解压后应该能看到 `FocusTomato.xcodeproj`、`FocusTomato/`、`FocusCore/`、`project.yml` 和 `README.md`。

### 3. 打开工程并配置签名

```bash
open FocusTomato.xcodeproj
```

在 Xcode：

1. 选中 `FocusTomato` target → **Signing & Capabilities**。
2. 勾选 **Automatically manage signing**。
3. **Team** 选自己的 Apple ID / Personal Team。
4. 把 **Bundle Identifier** 改成全局唯一的 ID，例如 `com.yourname.focustomato`。
   - 默认 `com.ev.focustomato` 是作者本机使用的 ID，别人直接用可能注册失败。
   - Bundle ID 一旦开始录入数据就不要再改，否则会变成另一个 App，读不到原来的本地数据。

### 4. macOS 构建与运行

1. 运行目标选 **My Mac**。
2. 点 Run；首次编译会解析本地 Swift Package，耗时略长。
3. 如果报签名错误，回到第 3 步确认 Team 和 Bundle ID。
4. 打开 App 后按需授予日历权限。

### 5. 跑测试（建议）

```bash
cd FocusCore
swift test
cd ..
```

预期 38 条测试全部通过。测试只覆盖纯逻辑，不需要签名、不需要日历权限。

### 6. 安装到 iPad（可选）

见下一节。只在这台 Mac 上使用的话可以跳过。

### 7. 迁移旧 Mac 的数据（可选）

如果旧 Mac 上已经有待办、专注记录和课表，并且新 Mac 使用**相同的 Bundle ID**，可以复制 SwiftData 存储：

```bash
# 两台 Mac 上都先完全退出 App（包括菜单栏图标）
pkill -x FocusTomato || true

# 在旧 Mac 上备份（示例路径）
mkdir -p ~/Desktop/focustomato-backup
cp ~/Library/Application\ Support/default.store* ~/Desktop/focustomato-backup/

# 把 focustomato-backup 整个目录拷到新 Mac，然后在新 Mac 上：
# 先备份新机器原文件，再把备份放回 Application Support
mkdir -p ~/Desktop/focustomato-new-backup
cp ~/Library/Application\ Support/default.store* ~/Desktop/focustomato-new-backup/ 2>/dev/null || true
cp ~/Desktop/focustomato-backup/default.store* ~/Library/Application\ Support/
```

说明：

- 必须同时复制 `default.store`、`default.store-shm`、`default.store-wal` 三个文件。
- 只迁移 App 数据；日历权限、日历选择需要在新机器上重新授权。
- 偏好设置可以通过 `defaults export com.ev.focustomato` / `defaults import` 迁移，但不是必须。
- 迁移前一定先备份，避免覆盖新机器已有数据。

### 8. 修改工程配置（可选）

工程由 [xcodegen](https://github.com/yonaskolb/XcodeGen) 的 `project.yml` 生成。只改 Swift 源码不需要重新生成；如果改了 `project.yml`：

```bash
brew install xcodegen     # 只需一次
xcodegen generate
```

没有 Homebrew 时，也可以直接下载 xcodegen release 的 zip 解压使用。

### 9. 删除本机构建缓存（可选）

```bash
rm -rf ~/Library/Developer/Xcode/DerivedData/FocusTomato-*
rm -rf FocusCore/.build
```

不要在源码目录里提交这些目录，`.gitignore` 已经排除。

## 在 iPad 上安装

免费 Apple ID 可以通过 Xcode 直接装到 iPad，但描述文件 **7 天过期**。付费开发者账号（中国大陆 ¥688/年）可以延长到 1 年，并支持 CloudKit / TestFlight。

### iPad 准备

1. iPadOS 17 或更高。
2. **设置 → 隐私与安全性 → 开发者模式**，打开后按提示重启 iPad，再确认一次。
3. 用数据线连接 Mac，iPad 弹出“信任此电脑”时选择信任并输入密码。

### Xcode 准备

1. **Xcode → Settings → Accounts** 登录 Apple ID。
2. Target → Signing & Capabilities：
   - 勾选 Automatically manage signing
   - Team 选 `Personal Team`
   - Bundle ID 改成唯一值
3. 运行目标选已连接的 iPad，点 Run。

### 首次打开

1. iPad：**设置 → 通用 → VPN 与设备管理 → 开发者 App**，选择对应 Apple ID 并信任。
2. 回到桌面打开「专注番茄」。
3. 如果提示“无法验证 App”，通常是描述文件未信任或 7 天有效期到了，重新 Run 一次即可。

**到期续签时不要删除 App**：直接重新 Run 会覆盖安装并保留本地数据；删除 App 会连同 SwiftData 数据一起删除。

### 免费账号限制

- 描述文件 7 天有效，到期需重新连接 Mac 构建。
- 一台设备最多同时安装 3 个自签 App。
- 每 7 天最多注册 10 个 App ID。
- 不能使用 CloudKit / iCloud 容器，因此 Mac 与 iPad 的 App 数据不会自动同步。

## 使用指南

### 专注

1. 在「专注」Tab 选择倒计时或正计时。
2. 可绑定一个待办事项，结束后时长会归到该事项。
3. 点开始进入专注；设置里可调整专注 / 短休息 / 长休息时长与自动接续。
4. macOS 菜单栏会显示当前阶段，可快速暂停或继续。

### 待办

1. 「待办」Tab 点右上角加号新建事项。
2. 可设置截止时间、优先级和目标专注时长。
3. 列表行尾显示剩余时间；逾期会变红。
4. 点事项进入详情，可直接启动专项计时。

### 日历

1. 首次进入点「允许访问日历」。
2. 选择需要读取的日历（可多选）。
3. 打开“把专注记录写入「专注」日历”后，满足条件的工作会话会自动生成事件。
4. 课表的日历写入在「课表」Tab 单独触发，不会自动写。

### 课表

1. 第一次使用先建学期：学期名称、第 1 周周一、总周数、身份（学生 / 教师）。
2. 点「导入课表截图」选择图片，或点同区域的文件按钮导入 `.xlsx` / `.csv`。
3. 识别完成后进入复核页：
   - 每行可以改课程名、星期、节次、地点、教师、周次。
   - 「同名课程共用地点/教师」默认开启，改一处会同步同名课程所有时段；关掉后可逐条改。
   - 行底会显示原始识别文本，点教师行尾的「↺」可以按原文重新拆字段。
4. 点「导入」保存到 SwiftData。
5. 需要写进系统日历时，点「写入「课表」日历」；只写当前学期、当前课程列表。
6. 换课表前建议先「清理旧课表」，否则旧事件会留在「课表」日历里。

周次口径：

| 写法 | 含义 |
| --- | --- |
| 每周 / 单双周 | 每周都上 |
| 单周 | 奇数周（1、3、5…） |
| 双周 | 偶数周（2、4、6…） |
| 第 3–9 周 | 只在第 3 到第 9 周上 |
| 第 3–9 周 · 单周 | 第 3、5、7、9 周上 |

### 统计

- 「统计」Tab 展示今日概览、近 7 天柱状图和每日事项总结。
- 统计全部由会话实时聚合，不额外落库；修改或删除会话会立刻反映。

## 课表导入格式

| 格式 | 支持 | 说明 |
| --- | --- | --- |
| `.png` / `.jpg` / `.heic` 等图片 | ✅ | 使用 Vision OCR（简体中文 + 英文）；截图越清晰、格子越规整越好 |
| `.xlsx` / `.xlsm` | ✅ | 自解析 OOXML，不依赖第三方库；支持多工作表、合并单元格 |
| `.csv` / `.tsv` / `.txt` | ✅ | 自动识别逗号、制表符分隔 |
| `.xls` | ❌ | 旧二进制格式；请在 Excel / Numbers 中另存为 `.xlsx` 或 CSV |

### Excel 课表结构建议

解析器会优先找“周一…周日”表头，再根据左侧时间列推断节次：

- 第一行附近有星期表头（周一 / 周二…周日，或“星期一”等）。
- 左侧有上课时间（如 `08:00-08:45`、`8:00`）。
- 每个格子写“课程名 / 教师 / 地点”，或分多行写。
- 合并单元格可以纵向跨多节，解析器会按合并范围拉长节次。
- 周次可以写在格子里，例如 `1-16周`、`第3-9周`、`9-16周单双周`、`(单)`、`(双)`。
- 没有时间锚点时，会按默认 8 节作息推断；导入后请在复核页核对节次。

OCR 和表格解析都不是 100% 准确，复核页就是为此存在的。解析结果不会直接落库，必须点「导入」确认。

## 数据、备份与迁移

### 数据位置

| 内容 | 位置 |
| --- | --- |
| SwiftData（待办、会话、学期、课程、节次） | `~/Library/Application Support/default.store`（含 `-shm` / `-wal`） |
| 偏好设置 | `~/Library/Preferences/com.ev.focustomato.plist` |
| 日历事件 | 系统日历中的「专注」和「课表」日历 |

这些路径只在 **非沙盒** 构建下成立。如果以后启用 App Sandbox，数据会移动到 App 容器内。

### 备份

1. 完全退出 App（包括菜单栏）。
2. 复制 `default.store*` 三个文件到安全位置。
3. 需要恢复时，先退出 App，再覆盖回原路径。

### 迁移到另一台 Mac

见[在另一台 Mac 上完整部署](#在另一台-mac-上完整部署)第 7 步。关键条件：两台机器使用相同 Bundle ID。

### 隐私

- App 不包含账号系统、统计上报，也不会主动发起网络请求。
- 日历数据只在本机通过 EventKit 读取；写入目标固定为 App 自己创建的「专注」/「课表」日历。
- 如果这些日历由 iCloud 托管，事件会由系统日历同步到你的其它设备；这是系统行为，不是 App 上传。
- 删除 App 会删除本地数据库；系统日历中的事件需要手动删除或在 App 内清理。

## 项目结构

```text
focus-tomato/
├── FocusCore/                       # 纯逻辑 Swift Package，可独立测试
│   ├── Sources/FocusCore/
│   │   ├── Models/                 # TaskItem、FocusSession、Semester、Course、PeriodSlot、TimerTypes
│   │   ├── Services/               # FocusTimerEngine、NotificationScheduler
│   │   ├── Stats/                  # StatsAggregator
│   │   ├── Schedule/               # CourseExpander：按周展开课程
│   │   └── Import/                 # TimetableParser、WeekSpecParser、XLSXReader、SpreadsheetTimetableParser
│   └── Tests/FocusCoreTests/       # 38 条单元 / 集成测试
├── FocusTomato/                     # App 层（SwiftUI）
│   ├── FocusTomatoApp.swift        # App 入口、SwiftData 容器、菜单栏、Settings
│   ├── RootView.swift              # 专注 / 待办 / 日历 / 课表 / 统计
│   ├── Shared/                     # 截止时间文案与分钟级刷新
│   ├── Features/
│   │   ├── Timer/                  # TimerViewModel、TimerView、ProgressRing、StartSheet、Settings
│   │   ├── Tasks/                  # 列表、编辑、详情（专项计时）
│   │   ├── Stats/                  # 今日概览、7 天图、每日总结
│   │   ├── Calendar/               # CalendarService（EventKit）、CalendarView
│   │   └── Timetable/              # OCR、导入、复核、学期设置、课程编辑、清理
│   └── MenuBar/                    # macOS 菜单栏
├── FocusTomato.xcodeproj           # 可直接打开的生成工程
├── project.yml                     # xcodegen 配置（工程以此为准）
├── Makefile                        # 常用命令
├── README.md
├── CONTRIBUTING.md
├── CHANGELOG.md
└── LICENSE
```

## 架构说明

### 分层

- **FocusCore**：不依赖 UI 和 EventKit 的纯逻辑。计时引擎、统计聚合、课程按周展开、周次解析、OCR 网格解析、XLSX 解包都在这里，因此可以用 `swift test` 快速验证。
- **FocusTomato**：SwiftUI App 层。负责 SwiftData 容器、界面、EventKit 读写、Vision OCR 和 macOS 窗口管理。

### 关键设计

- **逐周展开，不写 RRULE**：`CourseExpander` 按学期和周次生成单次事件。这样单双周、调课、临时停课都容易处理，日历端也不会出现难改的重复规则。
- **URL 幂等标记**：专注事件和课表事件都带自定义 URL，重复同步时先查已有事件再决定是否新建。
- **课表是源数据，日历是投影**：改课表不会自动改已写入的日历事件；需要重新写入或先清理。
- **解析与保存分离**：OCR / Excel 只生成草稿，用户复核后才写 SwiftData。
- **纯逻辑可测试**：所有解析、周次判断、统计口径都放在 FocusCore，App 层只做展示和系统集成。

### 数据模型

`TaskItem`、`FocusSession`、`Semester`、`Course`、`PeriodSlot` 五个 SwiftData 模型。

- `Semester` 保存首周周一、总周数、身份（学生 / 教师）。
- `Course` 保存星期、起止节次、起止分钟、起止周、单双周模式、地点、教师、班级、颜色和软删除标记。
- `PeriodSlot` 保存学期内每节课的作息时间。

## 开发与测试

### 单元测试

```bash
cd FocusCore
swift test
```

当前覆盖：

- 计时引擎 12 条
- 统计聚合 5 条
- 课程展开 4 条
- OCR 网格解析 4 条
- Excel / CSV 解析 5 条
- 周次解析 7 条
- OCR 集成 1 条

合计 38 条。

### 构建

```bash
make test          # FocusCore 单测
make build-macos   # macOS Debug
make build-ios     # iOS 无签名编译
make generate      # 重新生成 Xcode 工程（需要 xcodegen）
```

或直接使用 `xcodebuild`：

```bash
# macOS
xcodebuild -project FocusTomato.xcodeproj -scheme FocusTomato \
  -configuration Debug -destination 'platform=macOS' build

# iOS
xcodebuild -project FocusTomato.xcodeproj -scheme FocusTomato \
  -configuration Debug -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

### 代码约定

- 业务规则放 `FocusCore`，UI 层不要复制一份逻辑。
- 新增解析规则必须补单元测试；OCR 相关测试使用合成网格，不依赖真实截图。
- 日期计算统一用 `Calendar.current`，周起始按周一处理。
- 不要把本机绝对路径、Team ID、证书、真实课表或个人信息提交到仓库。

## 上传到 GitHub

仓库已经包含 `.gitignore`，本地需求草稿、构建缓存和签名文件不会进入提交。首次上传：

1. 在 GitHub 新建空仓库（不要勾选自动生成 README / .gitignore）。
2. 在项目根目录执行：

   ```bash
   git init
   git add .
   git commit -m "Initial commit: FocusTomato"
   git branch -M main
   git remote add origin git@github.com:<your-name>/focus-tomato.git
   git push -u origin main
   ```

3. 如果使用 HTTPS，把 remote 改成：

   ```bash
   git remote add origin https://github.com/<your-name>/focus-tomato.git
   ```

4. 上传后检查仓库里**没有** `DerivedData/`、`FocusCore/.build/`、`xcuserdata/`、`*.p12`、`*.mobileprovision` 和本地需求文档。

> 如果之后要发布二进制，建议只发布源码，让使用者自己用 Xcode 签名构建；这样不需要处理 Apple 的公证和证书问题。

## 已知限制

- **没有云同步**：M3 CloudKit 依赖付费开发者账号，目前未实现；Mac 与 iPad 数据各存各的。
- **免费 Apple ID 7 天过期**：到期需重新 Run，不能删除 App。
- **iOS 模拟器**：开发机上 CoreSimulator 版本与 Xcode 不匹配，iPad 只能真机验证；这不影响源码本身。
- **OCR 识别率**：只在合成课表图上验证过，真实截图需要人工复核；复杂排版、低分辨率图片可能识别不全。
- **`.xls` 不支持**：请另存为 `.xlsx` 或 CSV。
- **课表写日历是全量投影**：换课表后需要先清理旧课表，再写入新课；不会自动做差异合并。
- **日历权限**：首次使用必须手动授权；终端环境无法代替用户点系统弹窗。
- **未上架**：没有 App Icon、公证、TestFlight 和 App Store 元数据。

## 路线图

- M6：单事项长期统计（时段分布、14 天折线、项目标签 / 子任务）。
- ICS 导入与导出。
- 课表周视图点课程直接开番茄。
- 重导课表的差异合并预览（避免全量重建）。
- CloudKit 同步（需要付费开发者账号）。
- iPad 分栏 / 键盘快捷键等大屏适配。

## 常见问题

### 打开工程后提示无法构建 / 找不到 FocusCore

确认 `FocusCore/` 目录与 `FocusTomato.xcodeproj` 同级；不要只拷贝 `FocusTomato/` 子目录。工程通过本地 Swift Package 引用 `FocusCore`。

### Xcode 报 Bundle ID 已被占用

把 `PRODUCT_BUNDLE_IDENTIFIER` 改成全局唯一值，例如 `com.yourname.focustomato`。不要使用作者的 `com.ev.focustomato`。

### macOS 可以跑，iPad 报签名错误

iPad 必须选一个 Team（Personal Team 即可），并确保 Bundle ID 唯一；只在 macOS 上用的 ad-hoc 签名不适用于 iOS。

### iPad 提示“未受信任的开发者”

设置 → 通用 → VPN 与设备管理 → 开发者 App → 信任对应 Apple ID，然后重新打开。

### App 用了几天突然打不开

免费描述文件 7 天过期。连接 Mac 重新 Run 一次续签，不要删除 App。

### 日历里没有「专注」/「课表」

先到「日历」Tab 授权，再在「课表」Tab 点「写入「课表」日历」。App 会优先复用已有的同名日历，没有则新建。

### 导入课表窗口关不掉

当前 macOS 版本已改为独立 `NSWindow`，文件面板也是非模态。如果仍复现，先完全退出 App 再重开；并确认没有用旧版本二进制。导入窗口支持 Esc / 「关闭导入窗口」。

### 课表识别出来是乱的

先用复核页逐条改；如果是 Excel，确认第一行附近有星期表头、左侧有时间列。图片建议用原始截图而不是压缩过的聊天图片。

### 待办倒计时不刷新

倒计时按分钟刷新，跨分钟时才会变；确认 App 在前台。若显示“已逾期”，颜色会变红。

## 贡献

欢迎 Issue 和 PR。提交前请：

1. 跑 `make test`，确保 38 条测试通过。
2. 新逻辑补测试，尤其是解析、周次和统计口径。
3. 不要提交个人数据、真实课表、证书、Team ID 或本机路径。
4. UI 改动请说明 macOS / iPadOS 各自的表现。

详细约定见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

[MIT](LICENSE)。可自由使用、修改、分发；请保留版权声明。

第三方依赖：无。仅使用 Apple 系统框架（SwiftUI、SwiftData、EventKit、Vision、PhotosUI、UniformTypeIdentifiers）。
