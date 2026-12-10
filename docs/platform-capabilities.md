# 平台能力矩阵（阅读M / MReader）

> 目的：把「哪些平台真的能做什么」写成可核对的事实，避免 README / FAQ / 设置页
> 出现「五端完全一致」这类过度承诺。平台能力变化时先改本表，再改对应 UI 文案。

## 1. 阅读与格式

| 能力 | Android | iOS | Windows | macOS | Linux |
|---|---|---|---|---|---|
| EPUB / TXT / MOBI / AZW3 / CBZ | ✅ | ✅ | ✅ | ✅ | ✅ |
| PDF | ✅ 整页渲染 | ✅ 同左 | ✅ 同左 | ✅ 同左 | ✅ 同左 |
| PDF 重排 / 改字号 / 朗读 / AI 摘要正文 | ❌ 一律不支持（见下注） | ❌ | ❌ | ❌ | ❌ |
| CBR | ⚠️ 识别但提示转 CBZ | ⚠️ 同左 | ⚠️ 同左 | ⚠️ 同左 | ⚠️ 同左 |

> **PDF 注**：PDF 按**整页原样渲染**（可缩放、可翻页），**不支持**正文重排、调整字号、TTS 朗读与 AI 摘要所需的可重排文本——扫描版与普通 PDF 皆然。带密码 / 加密的 PDF 出于安全考虑拒绝打开。详见 README 格式说明与 FAQ。
| 文件选择器 | ✅ 任意文件 | ✅ 任意文件 | ✅ 后缀筛选 | ✅ 后缀筛选（需沙盒文件权限） | ✅ 后缀筛选 |
| 后台朗读 / 锁屏 / 耳机键 | ✅ | ✅ | ❌ 仅前台 | ❌ 仅前台 | ❌ 仅前台 |
| 系统安全存储 | Keystore | Keychain | 系统凭据库 | Keychain | libsecret（未安装时明文降级并标注） |

## 2. 网络与安全

| 项目 | 说明 |
|---|---|
| AI / 在线 TTS 出站网络 | 五端均需要网络权限；macOS 还需 `com.apple.security.network.client` |
| 明文 HTTP | Android 当前允许（便于局域网自建服务）；iOS/macOS 仅允许局域网本地网络，公网仍要求 HTTPS |
| 凭据文件 | 迁移完成后删除旧 `credentials.json` 及其 `.bak` / `.corrupt`；Android 关闭系统自动备份 |
| Linux 安全存储 | 依赖 `libsecret` / Secret Service；不可用时回落明文文件，`isSecure=false` 并在 AI / 朗读设置页明确提示 |

## 3. 平台构建注意事项

- **macOS**：`Release.entitlements` / `DebugProfile.entitlements` 必须包含
  `network.client` 与 `files.user-selected.read-only`，否则文件选择器返回 `null`、
  AI/在线朗读无法联网。
- **Windows**：Flutter 构建含原生插件时需要开启 Developer Mode（见 `docs/build-windows.md`）。
- **Linux**：系统朗读依赖 `flutter_tts` 的平台实现；缺失时给出「本机未安装语音引擎」提示。
- **iOS**：后台朗读需要 `UIBackgroundModes: audio`；局域网 AI/TTS 需要本地网络用途说明。

## 4. 维护约定

1. 新增 / 删除平台能力时，本表、README、设置页文案、对应集成测试同批修改；
2. 不允许在 README 中写「功能一致」而不附本表；
3. 平台能力以**真机实测**为准，不以「代码里有分支」为准。

## 5. 本地测试注意

依赖 Rust 内核的 Flutter 测试需要先构建 release 动态库（FRB 的
`ioDirectory` 指向 `rust/target/release/`）：

```bash
cargo build --release --manifest-path rust/Cargo.toml
flutter test
```

只跑纯 Dart 分组可先不构建 Rust；缺库时依赖内核的用例应明确失败/跳过，
不允许静默挂 30 秒（见 `.github/workflows/ci.yml` 与 `test/flutter_test_config.dart`）。
