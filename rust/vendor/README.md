# rust/vendor —— 移植的 Rust 阅读内核（vendored crates）

这里的 `rrk-*` crate **逐字节移植自** `rust_reader_kernel`（Git 仓库
`https://github.com/yearhe9900/rust_reader_kernel`，本地
`D:/Workspace/personal/rust_reader_kernel`），作为 MReader 的图书解析核心：

| crate | 职责 |
| --- | --- |
| `rrk-model` | 统一书籍数据模型（`BookMeta`/`ChapterEntry`/`ChapterContent`/`TocNode`/`LinkRange`/`flatten_blocks` 唯一降维口径） |
| `rrk-format` | `FormatAdapter`/`BookSource`/`PagedSource` 契约 + 嗅探注册表 + `ContentSource` |
| `rrk-markup` | XHTML/HTML 清洗（标签白名单、锚点 `id→文本偏移`、内链区间） |
| `rrk-zip` | zip 随机读（EPUB/CBZ 共用；只驻留中央目录、条目按需 inflate） |
| `rrk-source` | 内容源按需读取抽象：`ByteSource` trait + `FileSource` / `MemSource`，流式内容指纹 |
| `rrk-txt` | TXT：编码检测 + 分章 + 逻辑块切分 |
| `rrk-epub` | EPUB：OPF/NCX + 目录层级/锚点 + 清洗 + 资源管线 + 封面回退 |
| `rrk-mobi` | MOBI/AZW3：自研 PalmDOC LZ77 + HUFF/CDIC 解压 + 封面回退 |
| `rrk-cbz` | CBZ：数字自然序页索引（页级图库；页表口径与宿主基线对齐 = 上游 issue #10） |
| `rrk-image` | 图像工具（尺寸探测 / PNG 编码；上游 issue #8，供 CBZ 封面 / 页图） |
| `rrk-search` | 全书检索（拉模式分块 + 可取消）与 BM25 索引（上游 issue #9） |
| `rrk-cache` | 内容级解析结果缓存（内存 LRU + 磁盘落盘，三要素 key；上游 issue #12） |
| `rrk-pdf` | PDF：L1 文本抽取/重排 + L2 光栅 |
| `rrk-kernel` | 会话编排（句柄表 + 格式注册 + 生命周期；`BookKind` 分流重排/页级） |

**同步点**：上游 `rust_reader_kernel@1bebdee`（`a1cec29..1bebdee`，
2026-12-15~16「Q2 表格 + Q6 mtime」批次）。要点：

- **Q2 表格全链路（ABI 15）**：`Block::Table`（行主序 `rows[r][c]`）→
  clean.rs `table/tr/td/th` 状态机（thead/tbody 穿过、空表不产出、嵌套表
  文本并入当前格）→ flatten / block_parts → 分页行主序排版 →
  `blocks_json` 出 `"type":"table"` + 格区间二维数组 → 内容缓存 codec 增
  表格标签（旧缓存自动失效重算）。`PlainBlock::Table` = 格文本拼接
  （格间 `\t`、行间 `\n`）+ 每格区间；`search_text` 含格文本（搜得到表
  里的字，命中可回锚点）。
- **Q6 缓存 mtime（rrk-source）**：大文件 `FileSource::fast_fingerprint`
  混入 `mtime_nanos`（size+采样+mtime 同链）；小文件（≤4MiB）保持全流
  哈希，路径源 == 内存源不变。
- **范围**：6 文件——`rrk-model/src/lib.rs`、`rrk-markup/src/clean.rs`、
  `rrk-source/src/lib.rs`、`rrk-epub/src/lib.rs`、`rrk-search/src/lib.rs`、
  `rrk-kernel/src/codec.rs`；fixture 新增 `rust/fixtures/table3x5.epub`
  （Q2 验收样本）。`rrk-ffi`/`rrk-layout`/`bindings` 在 vendored 集合
  之外（ABI 15 五处门禁在内核仓库）；宿主 FRB 面 `RkBlock` 增 `rows`
  字段（codegen 2.13.0 已重新生成）。
- 验证：MReader `cargo test --workspace` 192 绿 + `flutter test`（含
  `table3x5.epub` FRB 全链路行列验收）；内核侧 workspace 233 绿。

前一同步点：上游 `rust_reader_kernel@a1cec29`（`1166e82..a1cec29`，
2026-12-11~14「Q1 内存 + 基线」批次）。要点：

- **Q1 内存（rrk-mobi）**：`assemble_text` 单缓冲 + 预分配 textLength，
  脏书兜底按需；open 期 `scan_segment_index` 流式取 has_text/title/char_len
  （不再整章 decode+clean）；正文持 `Vec<u8>` 而非 `Arc<[u8]>`（消除
  `Arc::from` 二次拷贝）。实测 24MiB 纯文 MOBI 开书峰值 4.53× → ~1×。
- **fuzz 修复（rrk-markup）**：`flush()` 裁段尾空白后回写最后一条 inline
  的 range；`clean_xhtml` 末尾对全部 inline 做与 links 同款钳制——修
  fuzz「inline 区间越界」（`<pre>` 内 flush 误按非 Pre 裁剪）。
- **范围**：仅 `rrk-mobi/src/lib.rs` 与 `rrk-markup/src/clean.rs` 两文件
  （其余 crate 自 1166e82 无内容变更）；`rrk-ffi`/`rrk-layout`/`bindings`
  未动，**桥面不变、无需 codegen**。
- 验证：内核侧 `rrk-mobi` 24+1、`rrk-markup` 20、workspace release 全绿；
  MReader 侧 `cargo test` + `flutter test` 见本 PR CI。

前一同步点：上游 `rust_reader_kernel@1166e82`（`3c61d88..1166e82`，
2026-12-08「ABI 14」批次）。要点：

- **样式扩展**：`StyleFlags` 新增 `UNDERLINE` / `STRIKETHROUGH` /
  `SUPERSCRIPT` / `SUBSCRIPT`；`<pre>` 保留原始空格、缩进与换行；
  EPUB/MOBI 图片块自动补 `size_hint`。
- **大文件指纹稀疏采样**：> 4 MiB 改为「长度 + 头 / 中 / 尾各 64 KiB」，
  RLAY schema 4、内容缓存 RRKM schema 3；旧缓存自动失效重算一次。
- **排版层新能力在 vendored 集合之外**：段落间距 / 字间距 / 页边距 setter、
  字体字节注册、选区矩形（`rrk_rects_for_range`）都落在 `rrk-layout` /
  `rrk-ffi` / `bindings`；宿主走 FRB，**桥面不变、无需 codegen**。
- **依赖边**：`rrk-epub` / `rrk-mobi` 新增 `rrk-image`（图片尺寸探测）；
  `rust/Cargo.lock` 同步两条依赖边。`rrk-kernel` 仅 codec 一处同步调整。
- 验证：`cargo test --workspace` 全绿（14 crate + 桥 + kf8 gate，含
  `pre_preserves_lines_and_indentation` / `inline_extended_style_flags` /
  `fingerprint_sample_ranges_are_in_bounds` 等新回归）。

前一同步点：上游 `rust_reader_kernel@3c61d88`（`281970a..3c61d88` 共 25 提交，
2026-11-04~11-10「独立代码深审」批次 1~5）。要点：

- **批次 5 按需读取**（新增 `rrk-source`）：`ByteSource`（`FileSource` seek+read /
  `MemSource` 零拷贝）+ `ContentSource::to_source()`；zip 只驻留中央目录、条目按需
  inflate；EPUB/CBZ/TXT/MOBI 全迁该 IO 路径，MOBI `MobiContainer` 原始字节不再整包
  驻留。大 CBZ 开书 RSS 增量实测 ≈100% → 0.72%。
- **内容指纹全量化**：`content_hash` 由「只取前 1MB / OPF 前 64KB」改为全量字节 +
  长度前缀，尾部改动必失效缓存（已落盘旧缓存自动重算一次）。
- **段落语义角色**：`Block` / `PlainBlock` / `PartBlock::Paragraph` 的
  `indent: bool` → `ParagraphRole`（7 档）；`flatten_blocks` 口径不变，缩进改由
  `ParagraphRole::indentable()` 判定。⚠️ 宿主 FRB 镜像 `RkBlock.indent` **保留**，
  映射落在 `rust/src/api/kernel.rs::plain_blocks`，Dart 契约与 FRB 生成物不变。
- **正确性与加固**：EPUB/MOBI 正文首行缩进生效（引文/列表/代码不重复缩进）；
  `Inline` / `Block` 增无通配 `variant_name`；全 workspace 取锁统一
  `rrk_model::lock_recover`；`rrk-cache` 增磁盘配额与 open 索引缓存独立开关；
  `rrk-kernel` 增 `configure_open_index_cache`。
- **内核 PDF 能力暂停、入口关闭**：`shared_registry()` 不再注册 `PdfAdapter`（crate
  代码保留），开 PDF 返回「无法识别的格式」。⚠️ 宿主「PDF 用 Rust 内核文字版阅读」
  实验开关、子页与分发路径已一并下线，PDF 恒走 pdfrx 固版式。恢复需回上游重新
  `register` 并重接宿主分发。
- **ABI 11 → 12 → 13 的出口变化全在 `rrk-ffi` / `rrk-layout` / `bindings`**（内存开书、
  缓存出口、排版参数句柄化），**不在 vendored 集合，宿主 FRB 桥面不变、无需 codegen**。

前一同步点 `281970a`（v0.4.0/ABI 11 发布批）；更早链条 `d40f59f` → `46a3010` →
`fa4b4cf` → `d0684b2` → `4856780` → `f88d589`（细节见上游 CHANGELOG / git log）。
上游 `rrk-ffi` / `rrk-layout` / `rrk-inspect` 三 crate 不在 vendored 集合
（宿主走 FRB 不走 C ABI；layout / inspect 无宿主消费方），随同步跳过。
随同步一并带入 `rust/fixtures/`（上游 crate 内测试用的 `sample.{txt,epub,cbz,pdf}`，
路径按 `vendor/rrk-*/../../fixtures/` 解析）；本次上游 fixtures 无变化。

## 纪律

1. **不在此目录做本地改造**。功能缺口回上游 `rust_reader_kernel` 提交，
   再同步进来——保持 vendored 副本可 diff、可回溯。
2. **同步方式**：整体覆盖对应 crate 目录（`src/` + `Cargo.toml`），
   同步后跑 `cargo test --workspace` 再提交；上游 crate 测试引用的顶层
   `fixtures/` 一并同步。
3. 依赖白名单同上游：纯 Rust、可审计、可 fork、许可宽松
   （`encoding_rs` / `chardetng` / `flate2`）。
4. 许可：MIT OR Apache-2.0（上游双许可），版权归上游作者。

## 与宿主的接线

内核经 `rust_lib_mreader` 的 FRB API（`rust/src/api/kernel.rs`）暴露给 Dart；
Dart 侧适配层在 `lib/format/rust_kernel_source.dart`（实现 `BookSource` 契约），
由 `BookRegistry` 分发（EPUB/TXT/MOBI/CBZ 的唯一实现；CBR/PDF 另走 Dart 源，
PDF 恒为 pdfrx 固版式；失败翻译成 `error_messages.dart` 的中文）。

**内容级缓存已接线**（`rrk-cache`，上游 issue #12）：

- 桥：`kernel_toc` / `kernel_chapters` / `kernel_load_chapter` 内部改走 `*_cached`（未配置时行为不变）；另出 `kernel_cache_configure` / `kernel_cache_stats` / `kernel_cache_invalidate`，FRB 绑定已重新生成。
- 宿主：`main()` 启动时把目录配到 App 私有 `kernel_cache/`（内存上限 32MB）；`LibraryRepository.deleteBook` 用驻留源的内容哈希整本失效（不留删后孤儿条目）；契约用例见 `test/format/rust_kernel_source_test.dart` 的「内容级缓存」组。

**本次同步的宿主接线**：

- `rust/Cargo.toml` 的 `[workspace.dependencies]` 注册 `rrk-source`（`members = ["vendor/*"]` 自动纳入）；`rust/Cargo.lock` 补齐 format / zip / txt / mobi 四条新依赖边。
- `rust/src/api/kernel.rs::plain_blocks` 把 `ParagraphRole` 映射回 `RkBlock.indent`（`role.indentable()`）；FRB 镜像、Dart 适配层与生成物**零改动**，无需重新 codegen。
- 真内核测试前置仍是 `cargo build --release` + `RustLib.init()`；PDF 恒走 pdfrx 固版式，内核文字版路径已下线（防回潮契约见 `test/format/book_source_contract_test.dart` 与 `test/ui/settings_page_test.dart`）。
