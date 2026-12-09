# 参与开发

## 环境

- Flutter **3.47.5** / Dart 3.13；
- Rust **1.88**（解析内核）；
- Linux 额外安装 `libsecret-1-dev`（系统安全存储）；
- Windows 构建需要 Developer Mode 与 VS2022「使用 C++ 的桌面开发」（见 `docs/build-windows.md`）。

## 常用命令

```bash
flutter pub get
flutter analyze lib test --no-fatal-infos --no-fatal-warnings

# 依赖 Rust 内核的 Flutter 测试：先构建 release 动态库
cargo build --release --manifest-path rust/Cargo.toml
flutter test

# 分组测试
bash tool/test.sh fast      # 解析 + 数据层
bash tool/test.sh reader
bash tool/test.sh ui

# Rust 单测
cargo test --workspace --manifest-path rust/Cargo.toml
```

`tool/test.sh` 会自动先构建 Rust release 动态库；无 cargo 时可置
`MREADER_SKIP_RUST_BUILD=1`，依赖内核的用例会失败而不是静默跳过。

## 代码约定

- 状态管理：`StatefulWidget` + `setState` / `ChangeNotifier`，不引入 Riverpod / Provider；
- 落盘一律走 `AtomicFile` / `JsonStore`；
- `lib/format/**` 保持纯 Dart（不 import Flutter / `dart:io`）；
- 平台能力经 `lib/platform/**` 抽象注入，业务层不直接 import 平台插件；
- 新增格式 / 平台能力时同步 `docs/platform-capabilities.md` 与 README；
- 注释写「为什么」，长设计说明放 `docs/`；不要留下无消费者的占位入口。

## 提交前

- 不提交 `build/`、`macos/Pods/`、`rust/target/`、真实书籍样本与凭据；
- 运行 `flutter analyze lib test`；
- 与改动相关的分组测试全绿；
- 平台权限 / 安全存储 / 导入链路改动需附真机验证记录。
