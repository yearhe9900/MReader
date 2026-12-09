# 第三方依赖与许可

阅读M 使用 Flutter 构建，并包含以下主要第三方组件。发布二进制时请随包附带本文件与各组件许可文本。

## Dart / Flutter 依赖

| 组件 | 用途 | 许可 |
|---|---|---|
| Flutter / Dart SDK | UI 与运行时 | BSD-3-Clause |
| flutter_secure_storage | 系统安全存储适配 | BSD-3-Clause（以包内 LICENSE 为准） |
| file_picker | 本地文件选择 | MIT |
| archive | ZIP / EPUB / CBZ 解压 | MIT |
| xml / html / charset / path | XML、HTML、编码与路径解析 | MIT / BSD 系（各自 LICENSE） |
| crypto | SHA-256 内容摘要 | BSD-3-Clause |
| path_provider | 应用数据目录 | BSD-3-Clause |
| liquid_glass_widgets | 玻璃态材质 | 以包内 LICENSE 为准 |
| pdfrx / pdfrx_engine / pdfium | PDF 渲染 | MIT / Apache-2.0（以包内 LICENSE 为准） |
| flutter_tts / audio_service / audio_session / audioplayers | 朗读与后台音频 | MIT / BSD / Apache-2.0（以包内 LICENSE 为准） |
| flutter_rust_bridge | Dart ↔ Rust 桥 | MIT |
| flutter_localizations / intl | 中文本地化 | BSD-3-Clause |

## Rust 内核

`rust/vendor/rrk-*` 为上游 `rust_reader_kernel` 的 vendored 副本，采用
**MIT OR Apache-2.0** 双许可；版权归上游作者。依赖白名单包括
`encoding_rs`、`chardetng`、`flate2`、`image`、`quick-xml` 等，各自许可见
`rust/Cargo.lock` 对应包元数据。

## 字体与图标

- Material Icons：Apache-2.0；
- 系统字体不随应用分发，由各平台提供；
- `cupertino_icons`：MIT。

## 打包检查

- 应用内「关于 → 开源许可」通过 Flutter `showLicensePage` 展示运行时依赖许可；
- 发布包需保留本文件，并确认所使用版本的 LICENSE 文本已随包提供；
- 若替换 / vendored 任何组件，同步更新本表。
