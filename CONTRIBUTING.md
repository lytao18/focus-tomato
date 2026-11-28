# 贡献指南

感谢你愿意改进 FocusTomato。这个项目优先保证“逻辑可测试、数据不出本机、界面在 macOS 与 iPadOS 都可用”。

## 开发环境

1. 安装 Xcode（16 或更新；CI / 作者环境为 Xcode 27.2）。
2. 克隆仓库并打开 `FocusTomato.xcodeproj`。
3. 修改 `project.yml` 时需要 xcodegen：

   ```bash
   brew install xcodegen
   xcodegen generate
   ```

4. 只改 Swift 源码时不需要重新生成工程。

## 提交前检查

```bash
make test
make build-macos
make build-ios
```

- `make test` 当前应有 38 条测试通过。
- `make build-ios` 只验证编译，不涉及签名。
- UI 改动请至少手动跑一遍 macOS；有条件再在 iPad 真机验证。

## 代码结构约定

- 纯业务逻辑放在 `FocusCore`：计时状态机、统计口径、课程周次、解析器。
- SwiftUI 层只做展示、交互和系统集成（SwiftData / EventKit / Vision）。
- 不要在 App 层复制一份业务规则；需要新规则时优先在 FocusCore 增加可测试的 API。
- 日期与周次统一按 `Calendar.current`、周一为第一天处理。

## 测试要求

- 新增解析规则、周次规则、统计规则必须补单元测试。
- OCR 测试使用合成网格或样例文本，不提交真实个人课表。
- 修复 bug 时尽量加一条能复现的测试。

## 提交信息

建议使用简洁的祈使句，例如：

- `fix: 导入窗口关闭后残留文件面板`
- `feat: 课表按单双周过滤`
- `docs: 补充另一台 Mac 部署步骤`

## 不要提交的内容

- `DerivedData/`、`FocusCore/.build/`、`.swiftpm/`、`xcuserdata/`
- `*.p12`、`*.mobileprovision`、`*.cer`、Team ID、证书密码
- 真实课表、个人信息、本机绝对路径
- 本地需求草稿（`.gitignore` 已排除）

## Issue / PR

- Issue 请写明 macOS / iPadOS 版本、Xcode 版本、复现步骤和期望结果。
- PR 请说明改动目的、测试方式和影响范围；界面改动建议附截图或录屏。
- 涉及日历写入的改动，请说明是否会创建新日历、是否影响已有事件。

## 许可证

提交代码即表示同意以 [MIT License](LICENSE) 授权。
