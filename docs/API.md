# Book API 与接口契约

本文件是 Book 核心模块的接口导航与跨层契约说明。**具体签名以源码类型声明和文档注释为准**；本文不复制完整源码、不罗列所有私有函数。模块内 `part` / `part of` 文件的 `_` 符号在 Dart 语义上属于所属库（`main.dart` 或 `engine.dart`）的内部实现，仅供同库模块调用；独立库文件导出下表列出的公开符号。

## 阅读约定与全局约束

- **纯本地、静态内容**：运行时不得引入联网、脚本执行、动态加载或外部链接能力。解析、排版、统计投影与音效合成在 Dart 侧完成；SAF、私有目录、SQLite、PDF 渲染、TXT 解码与音频输出在 Android 原生侧完成。
- **数据权威源**：应用状态 JSON 位于私有目录 `state`，保存书库、设置、目录元数据与数据库分代指针；阅读计时原始事件以私有 SQLite 历史库为权威源。布局、快照、搜索索引与章节缓存均为派生数据，损坏可重建，不得反向覆盖权威数据。
- **错误语义**：解析/校验类错误使用 `FormatException` 并携带用户可读中文消息；异步平台失败使用 `PlatformException(code, message)`；`MethodChannel('leaf')` 未实现方法抛 `MissingPluginException`。原生 `leaf` 通道 I/O 失败统一为 `code="io"`，队列繁忙为 `code="busy"`，EPUB 参数错误为 `code="epub"`，PDF 搜索不支持为 `code="unsupported"`；`leaf/history.v1` 上限错误为 `code="HISTORY_V1_LIMIT"`，其余为 `code="HISTORY"`。
- **异步与并发**：Dart UI 状态变更在主 isolate 同步执行；重计算放 `compute`/Isolate；原生 `leaf` 通道按 `NativeWorkQueues` 的 READ/STAGE/SECTION/FILES 单线程 FIFO lane 串行执行；`leaf/history.v1` 使用独立单线程 lane 与单连接；原生结果可在工作线程回调。不得在不同 isolate 间共享可变 Dart 对象。
- **一致性**：写文件采用临时文件 + `flushSync` + `renameSync` 原子替换；历史写入使用 SQLite 事务与乐观并发 `rev` 校验；失败必须回滚或保留旧数据/脏数据待重试，不得静默丢失。
- **迁移约束**：`RowData` 档案版本固定 `version: 1`；`EpubSnapshot` 版本 2；`ExactLayoutIndex` 版本 1；`FolioCheckpoint` 版本 2；SQLite schema 版本 1 且 `onUpgrade` 直接拒绝。变更磁盘格式必须递增版本并提供迁移/回退，不得原地改写既有语义。
- **持久化顺序**：纸张索引、高亮颜色索引、`rid` 引用与 `generation` 名称属于持久化/协议数据，顺序与格式不可随意改变。

## 公共宿主与数据模型（`lib/main.dart`、`lib/engine.dart`）

| 符号 | 位置 | 契约 |
|---|---|---|
| `const MethodChannel bridge = MethodChannel('leaf')` | `lib/main.dart`（`bridge` 常量） | Dart 侧唯一 `leaf` 通道入口；方法与 `MainActivity.java` 分支同步维护 |
| `late String root`、`File local(String id)` | `lib/main.dart`（`root`、`local`） | `root` 由 `home` 返回的私有目录；`local` 仅拼接受控文件名 |
| `RowData db`、`books/events/settings` | `lib/main.dart`（`db` 与 getter） | v1 状态；初始化含 `version`、`books`、`events`、`settings` |
| `ValueNotifier<String?> failure` | `lib/main.dart`（`failure`） | 全局持久化/历史错误提示通道 |
| `void atomic(File file, List<int> bytes)` | `lib/main.dart`（`atomic`） | 同步写 `file.new` 后 `renameSync`；异常向上抛，不生成半成品最终文件 |
| `bool persist()` | `lib/main.dart`（`persist`） | 同步原子写 `state`，随后失效检查点并递增目录/阅读数据修订；失败设置 `failure` 并返回 `false`，不抛异常 |
| `void queueProgress()` / `readingStateWriter` | `lib/main.dart`（`readingStateWriter`/`queueProgress`） | 将进度/状态检查点异步排队，允许较新快照覆盖旧排队请求 |
| `typedef RowData = Map<String, dynamic>` | `lib/engine.dart:18` | 跨模块 JSON 行/记录类型 |
| `class Book`、`Block`、`InlineRun`、`BookLink`、`BookTarget` | `lib/engine.dart:20-226` | 解析/排版模型；`Book.finish()` 后视为不可变共享，供后台与前台读取 |
| `const int decodedBookUnits = 32000000`、`decodedBookBlocks = 400000` | `lib/engine.dart:133-134` | 单书解码上限；超限 `addBlock`/解析抛 `FormatException` |
| `const List<String> txtEncodings` | `lib/engine.dart:233`、`lib/txt_import.dart:3` | 支持编码白名单，两处分别属于 `engine` 与 `main` 库 |

### `Book` 构建与只读投影

- `void add(String val, [int level = 0, Uint8List? image])` 调 `addBlock(val.trim(), ...)`。
- `bool addBlock(String s, {int level = 0, Uint8List? image, String? imagePath, String role = 'p', double? indentEm, String? alignment, List<InlineRun> runs = const [], List<BookLink> links = const [], Map<String,int> anchors = const {}})`：空白串返回 `false` 不改状态；累计长度 > 32,000,000 或块数 >= 400,000 抛 `FormatException`；`level > 0` 同步追加目录，章节标题写入 `chapterStarts`；非幂等、非并发安全。
- `Book finish()`：空书抛 `FormatException('未找到可读正文')`，拼接 `text`、重算 `length` 并预构建导航；之后应只读。
- `int pageAt(List<int> starts, int pos)`：空 `starts` 返回 0，否则二分找最后一个 `<= pos` 的页索引。

### `Session` 与 `validateArchive`

- `Session(List events, String id, int a, int b, DateTime start, String key, {DateTime Function(int)? localTime})`；`void pulse(int ms, {bool interaction = false})`。要求 `ms >= elapsed`（否则忽略），只累计到 `activeUntil` 的活跃区间；`interaction` 将活跃窗口延长 120000 ms；不足 5 秒不落事件；跨午夜按民事时间与 `tzOffsetMs` 分段并按 `(dateKey, hour, tzOffsetMs)` 追加事件。单线程调用，非幂等。
- `RowData validateArchive(dynamic value)`：仅接受 `version == 1`，逐项校验书库/设置/事件/书签/批注范围与唯一 `k`；失败抛 `FormatException('阅读档案损坏或版本不兼容')`；成功原样返回，无副作用、幂等。

## EPUB、TXT 与 PDF 解析

### EPUB（`lib/engine.dart`、`lib/epub/`、`lib/epub_snapshot.dart`）

| 接口 | 输入 → 输出 | 前置/后置与错误 |
|---|---|---|
| `Book epub(String name, Map<String,Uint8List> data, {EpubReadMetrics? metrics, bool firstLinearOnly = false, String? sectionPath})` | 内存条目映射 → `Book` | 要求容器/OPF/spine 有效；`metrics` 统计 HTML 解析次数（副作用）；缺失/越界/固定版式/外部实体/超限抛 `FormatException`；同步、不可重入 |
| `Book epubFromFiles(String name, String folder, Map<String,int> entries, {bool firstLinearOnly = false, String? sectionPath})` | 磁盘数字文件名映射 → `Book` | 原文件由原生 `epubTextFiles` 校验并暂存；读取缺失返回 `null` 由上层报错；单资源 > 24 MiB 抛 `FormatException`；异步任务中的同步 I/O |
| `Book plain(String title, String text)` | 文本 → `Book` | 按行切分、忽略空行、标题行识别；空结果由 `finish` 抛 `FormatException`；纯函数 |
| `EpubSnapshot.encode(Book b) → Uint8List` | 仅文件型 EPUB（`pdf == 0` 且无内嵌 `image`） | 超 72 MiB 或非文件型抛 `FormatException`；不包含进度/批注；版本 2 |
| `EpubSnapshot.decode(Uint8List bytes) → Book` | 快照字节 → `Book` | 校验大小、版本、长度、块/链接/目标/导航范围；任何失败抛 `FormatException`；纯函数、返回新对象 |
| `NavigationIndex(List<ChapterEntry> input)` | 目录条目 → 只读索引 | 拷贝输入，预计算父子/子树/偏移排序；`current(offset)`、`rows(expanded)` 只读；上限 `maxChapterEntries = 30000`、`maxChapterDepth = 48` |

安全与资源约束：`MainActivity`/`EpubArchive` 在原生侧流式校验条目数（≤ 50,000）、路径（≤ 2048 字符、无 `..`/反斜杠/控制字符/同名冲突）、声明/总解压大小（1 GiB 上限）、单项大小与 CRC；拒绝不支持的 DRM/非字体加密；字体混淆资源在 `epubResource` 返回 `null`。`epubTextFiles` 产生临时目录，调用方必须在 `finally` 删除；原生 EPUB 缓存由 READ lane 串行持有，最多 2 个 LRU 句柄。XML 解析禁止 `<!DOCTYPE`/`<!ENTITY` 外部实体。

### TXT（`lib/txt_import.dart`、原生 `TxtDecoding`）

- 公开常量 `largeTxtMaxBytes = 16 * 1024 * 1024`。
- `Future<Book> openLargeUtf8TxtWorker((String,String) args)`：在 `compute` 中调用；文件须 1..16 MiB，流式 UTF-8，累计 UTF-16 ≤ 8,000,000、单行 ≤ 8,192 字符、物理行 ≤ 200,000；NUL 或非 UTF-8 抛 `FormatException`；读取前后长度变化抛 `FormatException('TXT 文件读取过程中有变化，请重试')`；失败不留产出。
- 小文件（≤ 5,000,000 字节）经 `_decodeTxt`：优先 UTF-8，失败调用 `leaf` 通道 `txtDecode`；返回 `{text, encoding, alternatives}`；空文件/超限/不支持编码/编码冲突抛 `FormatException`；多候选或 GB18030/GBK/Big5 时 UI 弹编码选择，取消返回 `null`。旧书保留编码走 `gb` 分支，不重新解释文本。
- 原生 `TxtDecoding.decode`：拒绝 UTF-32 BOM；严格解码（malformed/unmappable REPORT，结果含 NUL 视为失败）；自动尝试 UTF-16 猜测、UTF-8、GB18030、GBK、Big5；失败抛带编码建议的 `IOException`（映射为 `PlatformException("io")`）。

### PDF（Dart `reader_pdf_*.dart`、`reading_render.dart`；原生 `MainActivity.pdf*`、`Pdf*Geometry`）

- 页数：`bridge.invokeMethod<int>('pdf', {id, page: -1})`；渲染：`{'id','page','detail'?}` 返回 PNG 字节（默认长边 1800 px，`detail:true` 长边 2400 px）。`id` 必须为 64 位小写十六进制，否则 `io` 错误。原生单文档缓存串行访问，切文件/销毁时在 READ lane 关闭 `PdfRenderer`。
- `pdfTile` 只在缩放 ≥ 1.65 且可见区域有效时按 170 ms 防抖请求裁剪图；区域变化小于中心 `.004`、宽高 `.006` 时跳过；旧请求结果按 revision 丢弃；`PdfTileGeometry` 要求区域 `right-left >= .005`、`bottom-top >= .005`，输出最长边 ≤ 1600 且总像素 ≤ 1,800,000。
- `pdfSearchChunk`：Android 15+ 才支持，否则 `unsupported`；每次最多处理 4 页，`query` 非空且 ≤ 512 字符，`start` 必须有效；返回 `{next, hits: [[page,count],...]}` 且 `next` 必须严格递增且 ≤ 页数；Dart 将查询截断到 128 grapheme，防抖 250 ms，用 ticket/挂载校验淘汰旧结果。
- `pdfSelectText`：Android 15+；归一化坐标，返回 `{text, boxes, start, end}`，无命中/非法返回 `null`；文本 > 64,000 UTF-16 单元或框数 > 512 抛 `IOException`（`PlatformException("io")`）。Dart 校验 boxes 四元组为 0..1 有限数，失败静默降级。
- `pdfGotoAt`：Android 15+；按 contain-fit 把归一化点映射为页面像素点，返回目标页或 `null`（无链接/越界/非法）。
- PDF 解析/渲染失败消息由原生提供中文原因（密码/损坏/越界/尺寸无效/编码失败），Dart 显示对应错误并保留可重试状态。

## 阅读引擎、分页与位置

### 排版与分页（`lib/reader/reading_layout.dart`）

- `class Layout`：
  - `Layout(Book book, Size size, RowData style)` 正常分页；`Layout.folios(Book book, Size size, RowData style, {FolioCheckpoint? checkpoint})` 仅计数游标，非法 checkpoint 抛 `ArgumentError`。
  - 状态：`pages`、`starts`、`complete`、`windowed`、`baseOffset`、`foregroundBudgetMicros`（默认 5500）；`bool isSealed(int index)`、`String pageLabel(int index)`、`bool canShowOffset(int offset)`、`String? exactFolioAt(int offset)`。
  - 构建：`Future<void> prepare(int position, int ahead, bool Function() alive)`、`ensurePage(int index, alive)`、`build(alive, {bool background = false, VoidCallback? onProgress})`。协作式异步，每个时间片让出事件循环；`alive()` 返回 false 立即停止，可续传；单实例仅由一个泵驱动；PDF 直接按页数填页起点。
  - 资源：`takeMeasuredPainter`、`discardMeasuredPainters`、`preparePiecePainter(Piece)`（同块分页共享引用计数）、`free(int page)`（释放页内 `Piece` 与 `TextPainter` 租约）。命中/矩形 API（`rects`、`hit`、`dragGlyph`）要求 painter 已准备，否则返回空/`null`。
  - 几何：`origin`、`area`、`end`、`sealedStrips`、`stripAt(offset)` 等只读；`static chapterBlockAt(Book book, int offset)` 只匹配强制章节分页边界，不匹配普通目录锚点。
- `class Piece`、`class RangeDrag` 为排版/选区值对象；`RangeDrag.span` 保持锚点远边不动。
- **不变量**：改变字号/视口/纸张/边距需重新分页；旧异步结果按生成号/epoch 淘汰；释放页资源必须归还 `Image`/`TextPainter`；排版修改不得改变文本偏移与命中语义。

### 持久化布局索引与页码检查点（`lib/layout_index.dart`、`lib/perf_cache.dart`）

- `ExactLayoutIndex.encode(Layout l) → Uint8List?`：仅 `complete && !windowed && !folios && pdf == 0` 且 `pages` 非索引页时可用，否则 `null`；超 24 MiB 返回 `null`。
- `ExactLayoutIndex.encodeInSlices(Layout l, {bool Function()? alive}) → Future<Uint8List?>`：每约 3200 µs 让出；`alive()==false` 返回 `null`。
- `ExactLayoutIndex.install(Layout l, Uint8List bytes) → bool`：要求 `!complete && !windowed && !folios && _cursor == null`；完整校验后才替换 `starts/pages` 并置 `complete`；失败不修改 `Layout` 并返回 `false`。
- `FolioCheckpoint`：不可变值对象；`validFor(Book)`；`encode() → Uint8List?`（超 4 MiB/uint32 长度返回 `null`）；`decode(bytes, expectedLength) → FolioCheckpoint?`（失败返回 `null`）。
- 派生缓存：`PerformanceCacheEnvelope.open(path, maxBytes)` 校验内容 SHA-256 并更新 LRU 修改时间，损坏返回 `null`；`store` 写临时文件后原子替换；`trim` 使 `.cache` 总量 ≤ 128 MiB 且文件数 ≤ 24，并清理超过 24 小时的临时文件。缓存写入串行、按路径去重、写前/写后校验源文件 revision 与书长；缓存失败不得影响阅读。

### 阅读状态与搜索（`lib/reading_state_io.dart`、`lib/reader_search.dart`、`lib/search_index.dart`）

- `class ReadingStateWriter({required void Function(bool) onResult, void Function(int)? onDispatchMicros, StageState? stage})`：`request(destination, snapshot)` 合并排队请求（默认 180 ms 后启动）；`expedite()`；`invalidate()` 递增代际并丢弃排队/定时器，运行中的旧写仅可写自身临时文件、不得发布；`pending`、`settled` 查询状态。单 worker 串行，发布在主 isolate 同步 `renameSync` 完成，临时文件在 `finally` 清理。事件数 > 384 时分块经独立 isolate 写历史暂存并逐批确认。
- `HanSearchIndex`：`supports(query)` 仅接受长度 2..4096 的全 CJK 基本区查询；`build(text)` 超 17 MiB 返回 `null`；`decode(bytes, textLength)` 校验失败返回 `null`；`matches(text, query, {limit = 200})` 惰性生成不重叠起点，`supports` 不满足抛 `ArgumentError`。
- `_ReaderSearchResults`：每次查询至多一个 Isolate，150 ms 防抖；generation/挂载校验淘汰旧结果，旧 worker `kill(priority: immediate)` 并关闭端口；`dispose` 必须取消定时器与端口；索引缓存仅作加速，查询结果仍回原文校验。

### Reader 生命周期（`lib/reader/reading.dart`、`lib/reader_chrome.dart`）

- `const Reader(String id, Book b, {Key? key, int? startAt, bool previewOnly = false, ReaderChromeController? sharedChrome, VoidCallback? onChromeChange, int previewInitialOffset = 0, String? previewSectionPath, ValueChanged<int>? onPreviewAnchor, VoidCallback? onPreviewClose, VoidCallback? onPageReady, VoidCallback? onPreviewRenderError, Future<ui.Image> Function(ui.Picture,int,int)? rasterizeTurnPage})`：非预览模式读写 `books[id]` 并调用 `persist()`/`queueProgress()`；预览模式使用内部临时记录不写回。不拥有传入 `Book`；`dispose` 释放布局、纹理、shader、timer、动画控制器与缓存；首章/章节加载在后台 worker 完成后校验 epoch/mounted。
- `parkReaderLayout(Layout l)` / `takeReaderLayout(Book b, Size size, RowData settings)`：非 PDF 非 windowed 布局可暂存一个，键匹配（同 Book、Size 与纸张/字号/字体等样式）时复用。
- `ReaderChromeController`：`viewport(context)` 跟踪窗口/安全区/键盘变化；`setVisible(bool)` 同步可见性；`sync()` 在非预览、未关闭且键盘未遮挡隐藏状态时发送 `readerChrome`；`close()` 幂等、取消恢复定时器并恢复系统栏。平台异常仅记录/忽略，不阻塞阅读。

### 阅读位置、进度与锚点（`lib/reader_positions.dart`、`lib/reader/bookmarks_model.dart`）

- `int? uniqueQuotePosition(String text, String quote, int previous)`：空 quote 返回 `null`；`previous` 处上下文已匹配返回原位；否则仅唯一匹配返回新偏移；无匹配/多次匹配返回 `null`，绝不删除数据。
- `void upgradeEpubAnchors(Book book, RowData data)`：`epubLayout == 2` 幂等早退；先深拷贝旧位置到 `epubLegacy`，逐条重定位批注，失败标 `anchorPending=true`，恢复位置依次尝试唯一引文、已验证锚点平移、长度比例缩放、夹取；原地改 `data`，无 I/O、不抛异常。
- `ReaderBookmark.capture(Book book, String identity, int offset, DateTime now, {String? requiredSection}) → RowData?`：PDF 校验 `0 <= offset < book.pdf`；文本要求 offset 合法（不拆代理对）、定位所属 section、截取 before ≤ 37 / after ≤ 72 上下文；指定 section 不匹配返回 `null`；纯函数、可 JSON 序列化。
- `ReaderBookmark.resolve(Book book, String identity, Map item) → int?`：校验 source 身份、kind 与书类型、范围、必要上下文与 section/local 范围；不一致返回 `null`，不做模糊猜测。
- `ReaderBookmark.insert/remove/rows`：`insert` 同源同 kind 同锚点视为已存在并返回原列表引用（幂等）；否则返回新列表不原地改。`remove` 按对象身份过滤返回新列表。`rows` 返回已存书签或空列表。
- `BookmarkPullCurve`：常量 `activation=12.0`、`threshold=48.0`、`retreat=24.0` 与 `displacement(input)`；仅驱动手势预览，不持久化。

### 高亮、批注与索引（`lib/annotation_anchor.dart`、`lib/annotation_index.dart`、`lib/reading_rows.dart`）

- `AnnotationIndex(List rows)` 为批注行按偏移区间建立只读索引；`overlap(start, end, text)` 只返回与页范围重叠且锚点仍有效的记录，保持稳定顺序。无效/待锚定记录不参与页面绘制但保留在数据中。
- 批注行校验使用原文与上下文锚点（`annotation_anchor.dart`），读取/写入失败必须回滚并保留旧数据；`anchorPending` 表示需重定位而非删除。
- `readingRows(Iterable records, Map books) → ({List<Map> rows, int questionable})`：只读投影；逐条校验 `k/id/day/hour/t/ms/a/b/tzOffsetMs` 类型与范围（书必须存在、日期合法、`ms` 1..7,200,000、`a/b` 0..32,000,001、tz 偏移绝对 ≤ 86,400,000）；非法计入 `questionable` 丢弃；同 `k` 同签名重复计一次并保留首条；同 `k` 异签名计 2 并整组丢弃、后续同 `k` 计 1；不修改输入、不回写。

## 阅读统计与历史

### 投影层（`lib/reading_stats_projection.dart`、`lib/reading_rows.dart`）

- 类型别名：`LedgerQuery = Future<List<Map<String,dynamic>>> Function(String kind, Map<String,Object?> args)`；`LedgerImpact`/`LedgerRemove` 为 `(List<int> refs, {required int expectedRevision, bool includingExactDuplicates})`；`displaySessionGapMs = 120000` 仅用于展示会话断开，不修改真实计时。
- `List<ReadingSessionSummary> foldReadingSessions(Iterable<Map> rows, {String? id})`：输入须已校验/去重并按 `(t, rid)` 排序；按书、day、UTC 偏移或 `t - end > 120000` 断会话；`start` 为首行 `t`，`end` 为最大 `t+ms`，`ms` 为真实累加（重叠不扣）；返回不可变列表，纯函数。
- `class ReadingStatsProjection({required LedgerQuery query, required LedgerImpact impact, required LedgerRemove remove})`；`Future<ReadingScope> loadScope(String? id, int revision, {required Map books, required String today, int metaRevision = 0})`：同 `(id,revision,metaRevision,today)` 复用同一 Future，失败清除缓存供重试；并行查询 `scopeDays/scopeBookIds/questionable`，指定书时另查 `ledgerCoverage`。
- `ReadingScope`：字段 `id, revision, ms, activeBooks, questionable, coverage`、`days`、`dates`、`earliestKey`；方法 `annualFinished(year)`、`dayBookCount(date)`、`dayMillis(date)`、`streaks(today)`、`Future<List<int>> hours(day)`、`summary(low, high)`（LRU 4 项 Future 缓存，失败清理）、`datePage({prefix, low, high, before, limit = 30, where})`（`limit` 1..50 否则 `RangeError`；无效格式抛 `ArgumentError`；左闭右开、分页扫描）、`sessions(date)`（每页 256 行游标分页，游标不前进抛 `StateError`）。结果基于传入 revision 快照语义，不可变。
- `physicalDeleteCount(scope, targets, {includingExactDuplicates = false})`、`deleteSessionRows(scope, targets, {includingExactDuplicates = false})`：从目标行收集正 `rid`，缺失/空抛 `StateError`，以 `scope.revision` 作为 `expectedRevision` 调 `impact/remove`。
- `Stats`（`lib/stats/stats_view.dart`）为统计页宿主组件，注入上述投影与 `historyQuery`/`historyDeleteImpact`/`deleteHistoryRefs`；监听 `readingChanges`/`historyChanges` 刷新。`duration`、`total`、`clock` 为统计格式化工具，`total` 要求输入已校验为整数 `ms`。

### Dart 历史协调层（`lib/history_store.dart`）

- 公开：`final historyChanges = ValueNotifier<int>(0)`；`Future<void> flushHistory()`（单飞行，合并脏行，每次最多 192 行 `pulse`，成功后移除已发脏行并递增修订，失败设置 `failure` 并保留快照重试）；`Future<int> historyRevision()`（先 flush）；`Future<List<Map<String,dynamic>>> historyQuery(String kind, Map<String,Object?> args)`（先 flush 再查询）；`Future<int> historyDeleteImpact(List<int> refs, {required int expectedRevision, bool includingExactDuplicates = false})`；`Future<void> deleteHistoryRefs(List<int> refs, {required int expectedRevision, bool includingExactDuplicates = false})`（成功后递增 `readingChanges`/`historyChanges`）。
- 内部：`_historyWire` 生成原始 `payload`、规范签名 `sig` 与行投影，非法行只保留 `payload` 可导出；`_stageHistoryGeneration` 创建新代 → 分块 `ingest` → `seal`，任一步失败不提交；`_openHistory` 首次启动先暂存新代并原子写状态再切库，已有库要求 `seal` 后以 `revision` 校验；损坏/缺失数据库不得被空库覆盖；`_legacyHistoryMetadata` 在 flush 后导出旧 `.leaf` 事件 JSON。
- 所有调用参数含 `generation`；平台异常向上抛由 UI 捕获；`flushHistory` 与删除操作在单 isolate 内协调，不并发发布同一状态。

## 图书导入与备份恢复

### 导入（`lib/shelf/shelf_import.dart`、`lib/shelf/book_decoder.dart`、`lib/shelf_covers.dart`）

- `extension _ShelfImport on _Shelf`：
  - `Future<void> open([String? key, RowData? jumpMark, List<dynamic>? incoming, bool bookmarkJump = false])`：由 `busy`/外部导入锁串行化；`key == null` 时取 `incoming` 或 `pick`；接受 `.leaf`/`epub`/`txt`/`pdf`，id 为 64 hex 或内容 SHA-256；暂存书源文件先 `atomic` 写入后校验（TXT ≤ 5 MiB 走内存/大文件走 5 MiB 以上边界，EPUB 大文件首章快速打开并标 `epubIndexPending`），失败清理暂存文件/封面/记录并提示；重复导入只打开或取消隐藏，不重建记录；已有书缺原文件提示重新导入；写 `books[id]` 后 `persist()`，失败回滚记录并抛 `FormatException('保存失败')`；`finally` 复位锁并处理外部队列。
  - `Future<void> manage(String id)`：改名、集合、读完、封面、移除；每项先改 `m` 再 `persist()`，失败按字段快照回滚并播放错误音；移除仅设 `hidden=true`，成功后删除源文件并清理派生索引。
  - `_requestExternal`/`_drainExternal`：消费 `takeExternalBooks`，串行处理提示与导入请求；`MissingPluginException` 忽略，`PlatformException` 显示消息。
- 自定义封面：`pickCover` 读取 ≤ 8 MiB，Dart 解码限制总像素 ≤ 40,000,000，按最长边 540/810 缩放为 PNG，以内容 SHA-256 命名并 `atomic` 保存；失败丢帧释放 `ui.Image`/编解码器。
- `book_decoder.dart` 读取 EPUB 快照或经 `epubTextFiles`/`epubResource` 获取资源；临时目录必须 `finally` 删除；PDF 页数经 `pdf(page:-1)` 获取。

### 恢复与完整备份（`lib/shelf/shelf_backup.dart`、原生 `LeafBackupArchive`）

- `extension _ShelfBackup on _Shelf`：
  - `_restoreReadingBackup(supplied)`：接收旧 `.leaf` 字节或完整备份清单 `{token, files, metadata}`（重复/非法类型抛 `FormatException`）；`validateArchive(jsonDecode(utf8.decode(metadata)))` 校验，核对清单与书库/封面引用；用户确认后先 `flushHistory`，`_stageHistoryGeneration` 暂存新代，`atomic` 写 `before-restore` 回滚根，再调 `publishLeafBackup(token)` 发布原文件；替换 `db` 前保留旧值，`persist()` 失败恢复旧 `db` 并抛 `FormatException`；成功后递增历史修订、清理缓存/章节存储/布局暂存、刷新外观与音效设置；`finally` 未消费 token 时调用 `discardLeafBackup`（失败忽略）。非幂等但失败回滚。
  - `options()`：设置切换后 `persist()`；导出完整备份调用 `saveFullBackup`（附 `_legacyHistoryMetadata` 与现有书/封面文件）；`HISTORY_V1_LIMIT` 提示 32 MB 上限，不截断；失败提示并恢复设置。
- 原生 `LeafBackupArchive`：完整备份格式 `leaf-full-v2\n` 的 ZIP，含 `leaf-format`、`state.json`、`files/*`、`checksums.tsv`；元数据/索引上限 32 MB / 3 MB，文件数 ≤ 10,000，单书 ≤ 384 MiB、封面 ≤ 8 MiB、总量 ≤ 2 GiB；暂存校验 ZIP 条目顺序、路径/哈希/尺寸/清单逐字节一致，任何失败清理 scratch；`publish` 先预检目标哈希一致后用独占硬链接发布，竞态冲突不覆盖，失败删除本次已链接文件并保留现有档案。

## SQLite 持久化与历史库

### 通道 `leaf/history.v1`（`lib/history_store.dart`、`LeafHistoryStore.java`）

- 数据库文件名 `leaf-reading-<generation>.db`，`generation` 必须匹配 `h[0-9a-f]{32}`；单线程 lane 顺序执行；`active` 仅缓存一个 `SQLiteOpenHelper`，generation 变化时关闭旧连接；`onCreate` 版本 1，`onCorrupt` 抛“阅读历史损坏；已停止写入，原数据库未删除”，`onUpgrade` 直接抛不支持。
- 通用错误：入参非 Map → `HISTORY`/`"Bad arguments"`；`ArchiveTooLarge` → `HISTORY_V1_LIMIT`；其余异常 → `HISTORY`（空消息回退 `"History operation failed"`）。`expect` 在入参含 `rev` 且不等于当前 revision 时抛 `History changed; refresh`。
- 状态门禁：`sealed=0` 仅允许 `create/ingest/pulse/seal/prune`；`sealed=1` 拒绝 `ingest`/`seal`（`History not sealed` / `Staging already published`），`revision/query/export/impact/delete` 要求已 sealed（部分读操作按实现校验）。

| 操作 | 参数 → 返回 | 事务/副作用与错误 |
|---|---|---|
| `create` | `{generation}` → `null` | 创建全部表/索引/触发器，`revision` 为随机非负 56 位，`sealed=0`；目标已存在抛 `Duplicate staging id` |
| `ingest` | `{generation, batch: List<Map>}`，每项含 `payload`、可选 `sig`、`row`；批次 ≤ 256（Dart 每批 192）→ 新 `revision` | 单事务插入 `history_raw`，对 dirty `k` 重算 `stats_valid` 并递增 revision；超批抛 `History batch limit`；未封存以外重复/状态错误按门禁 |
| `pulse` | 同上，`row.k` 必填 → 新 `revision` | 事务内按 `live_key` upsert（仅 `ms >= 旧 ms` 更新），再投影 dirty keys 并递增 revision；缺 `row/k` 抛 `Invalid measured event` |
| `seal` | `{generation}` → 新 `revision` | 事务置 `sealed=1` 并递增 revision |
| `revision` | `{generation}` → `int` | 只读；要求已封存，否则 `History not sealed` |
| `query` | `{generation, kind, args, rev?}` → `List<Map>` | 要求已封存，校验 `args.rev`；白名单 `kind` 见下；未知抛 `Unknown statistical query` |
| `impact` | `{generation, refs, allCopies, rev}` → 受影响行数 | 事务内校验每个 ref 在 `stats_valid` 存在，否则 `Selection changed`；只汇总不删除 |
| `delete` | 同上 → 新 `revision` | 事务内按谓词删除 `history_raw`，实际删除行数必须等于预期，否则 `Selection changed`；对 dirty `k` 重新投影并递增 revision |
| `export` | `{generation, prefix}` → `byte[]` | 要求已封存；`prefix` 必须以 `"events":[` 结尾，否则 `Invalid archive header`；按 `rid` 拼接原始 payload，总字节 > 32,000,000 抛 `ArchiveTooLarge` |
| `prune` | `{generation, previous?}` → `null` | 无事务；删除匹配历史命名且非当前/previous 的数据库；删到 active 连接时先关闭；结果为尽力清理，Dart 忽略失败 |

- 表/索引/触发器：`history_meta(one, revision, raw_count, valid_count, sealed)` 单行；`history_raw(rid, payload, live_key UNIQUE, sig, k, id, day, hour, t, ms, a, b, tzOffsetMs, visit, segment)`；`stats_valid(rid, k UNIQUE, id, day, hour, t, ms, a, b, tzOffsetMs, visit, segment)`；`stat_day_book(day, id, ms, n, PRIMARY KEY(day,id)) WITHOUT ROWID`；索引 `raw_accepted(k,sig,rid)`、`stat_event_day_t(day,t,rid)`、`stat_event_book_day_t(id,day,t,rid)`、`stat_book_day(id,day)`；触发器维护计数与 `stat_day_book` 汇总，`n=0` 删除汇总行。
- `project(d, k)`：先删 `stats_valid` 该 `k` 行，再从 `history_raw` 选择 `sig IS NOT NULL AND MIN(sig)=MAX(sig)` 且 `rid=MIN(rid)` 的首条写入合法层；签名一致性规则由 Dart `readingRows` 定义并需两端同步维护。
- `query` 白名单：`scopeDays`、`scopeBookIds`、`scopedRank`（必填 `low/high`）、`ledgerHours`（必填 `day`）、`archiveDates`（可选 `low/high/before`，`limit` 1..50）、`historySlices`（必填 `day`，`limit` 1..256，游标 `afterT`/`afterRid` 成对）、`questionable`、`ledgerCoverage`（必填 `id/length`，按 `visit/a/b` 或单独 `ms >= 5000` 合并覆盖区间）；SQL 全部参数化，动态部分仅白名单 kind 与整数上限；结果仅接受 INTEGER/STRING/NULL，否则抛 `Unexpected statistics column type`。

### 状态 JSON 与检查点

- `persist()` 写入的 `state` 只包含书库、设置、目录元数据、`historyStore` 指针与兼容字段；`events` 在迁移后为空数组。状态文件通过 `atomic` 写入，`ReadingStateWriter` 用于频繁进度检查点；两者不得绕过回滚或删除 `before-restore` 保护。
- 生命周期：应用暂停时 `_ReadingDurabilityObserver` 触发 `_tryHistoryFlush()`，若有待写进度则同步 `persist()`；主动退出/销毁时释放布局、并发布关闭原生队列（先 READ lane 关闭 EPUB/PDF，再 shutdown 各 lane，不中断已接受任务）。

## 交互音效（`lib/sound/`）

- `enum Cue`（14 类：`tap,type,select,toggle,open,close,navigate,success,error,warning,loading,ready,attention,count`）、`Emphasis`、`CuelumeTheme`（`warm`/`mech`/`bubble`/`press`，`id` 与 `parse` 兼容旧设置）、`Direction`、`KeyRole`、`InputMethod`、`LayerKind`、`FilterType`。
- `const SoundPlayOptions({double? volume, Emphasis? emphasis, Direction? direction, KeyRole? key, InputMethod? input, double? durationMs, CuelumeTheme? theme})`。
- 全局 `leafSound`（`lib/sound/leaf_sound.dart`，属于 `main` 库）：
  - `bool enabled`（`settings['soundEnabled'] != false`）、`CuelumeTheme theme`（`settings['soundTheme']`）、`double volume`（`soundVolume` 夹取 0..1，非法回退 1）。
  - `void applySettings()`：关闭时立即 `soundSilence`；设置项修改由 UI 回滚持久化失败。
  - `void play(Cue cue, [SoundPlayOptions? options])`、`press(cue, options)`、`release(cue)`：`press`/`release` 成对，未配对 release 无动作；禁用或音量 0 时静默但更新节奏/按住状态；合成结果进 LRU 缓存（上限 96 条 / 12 MiB，超出淘汰最旧）；`soundPlay` 不等待结果并吞掉 `MissingPluginException`/`PlatformException`；release fade 为 0，note 层 400 ms，否则 80 ms。
  - `void typing(String before, String after, {bool multiline = false})`：仅处理单字符增删，40 ms 节流；换行仅 `multiline` 生效。
  - `void warmUp()`：每主题一次后台 `compute` 预热；失败清标记允许重试；`@visibleForTesting` 提供 `warmupEnabled`、`debugCachedTakes`、`debugWarming`。
- 合成库：`CuelumeAudio`（48 kHz 立体声 `Float64List`，`frames`、`peak()`、`toPcm16()` 小端交错 16-bit 量化夹取 `-32768..32767`）；`CuelumeRenderer.sampleRate = 48000`、`fallTime(decay)`、`render(recipe, layers, {Random? random})`（纯函数，显式随机源才可复现；不打包音频资源、不联网）；`cuelumeThemes` 为 4 主题 × 14 Cue 配方表。
- 原生 `LeafSoundPlayer`：独立 `leaf-sound` 守护线程 + `lock`；48 kHz 立体声 16-bit PCM 排队，混合 256 帧、`OUTPUT_BOOST=2.4`、软限幅拐点 0.7；同一 `key` 且 `fadeMs > 0` 时淡出旧声；单流式 `AudioTrack`（USAGE_MEDIA/CONTENT_TYPE_MUSIC，不申请音频焦点，优先低延迟失败重试），空闲 1000 ms 释放 track，写失败丢弃并继续；`soundPlay` 参数非法静默忽略；`soundSilence` 15 ms 淡出；`release` 设停止、清队列、`join(400)` 并释放 track；所有失败仅日志，不向 Dart 报错。

## 交互触觉（`lib/haptics/`）

- 上游依赖：`haptic_feedback` 1.0.0（BSD-3-Clause，`Haptics.canVibrate/vibrate/prepare`、`HapticsType`、`HapticsUsage`）与 `vibration` 3.3.0（BSD-2-Clause，`Vibration.hasVibrator/hasAmplitudeControl/hasCustomVibrationsSupport/vibrate/cancel`、`VibrationPreset`）；不在本地实现震动引擎或复制波形。
- 令牌：`LeafHapticIntent`（20 个语义事件）、`LeafHapticStrength`（`gentle`/`standard`/`clear`）、`LeafHapticPolicy` 与 `LeafHapticTokens`（`semantics` 映射 `HapticsType`、`fallbackPresets` 映射未修改的 `VibrationPreset`、`policies` 冷却与 `HapticsUsage.media`、`strengthAmplitudes` 与 `strengthPreviewDuration`）位于 `lib/design_tokens.dart`；语义映射：普通按钮 `light`、菜单展开 `soft`、长按 `medium`、选项切换 `selection`、开关开 `light`/关 `soft`、翻页完成 `soft`（取消无反馈）、书签阈值 `rigid`、添加书签 `success`、取消书签 `light`、添加高亮 `light`、添加批注 `success`、选择与手柄拖动 `selection`、滑块刻度 `selection`、章节跳转 `light`、导入成功 `success`、备份恢复成功 `success`、删除确认 `medium`、操作失败 `error`、风险警告 `warning`。
- 全局 `leafHaptics`（`lib/haptics/leaf_haptics.dart`，属于 `main` 库）：`bool enabled`（`settings['hapticEnabled'] != false`）、`LeafHapticStrength strength`（`settings['hapticStrength']`，非法回退 `standard`）、`ValueNotifier<LeafHapticCapabilities?> capabilities`、`applySettings()`（关闭时立即 `stop()`）、`stop()`（递增代际并 `Vibration.cancel()`）、`refreshCapabilities()`（并行读取三项 Vibration 能力与 `Haptics.canVibrate()`，异常安全降级为 `false`）、`play(intent, {preview})`（开关与冷却门禁，默认走 `Haptics.vibrate(type, usage: media)`，避免系统关闭触摸触感时 `USAGE_TOUCH` 被静音；当能力报告 `canUseHaptics=false` 或 Haptic Feedback 抛出平台/插件异常时，刷新必要性能力后调用 `Vibration.vibrate(preset: ...)` 回退，同一操作不同时调用两个库）、`previewStrength(tier)`（仅 `hasAmplitudeControl=true` 时经 Vibration 以对应振幅和 `strengthPreviewDuration` 试听）。
- 持久化与设置：`_storeHapticEnabled` / `_storeHapticStrength` 写入 `settings` 并 `persist()`，失败按原键存在性回滚；书库更多菜单「交互震动」打开 `_hapticOptions`，复用音效面板组件与主题，提供总开关、三档强度（不支持振幅控制时禁用并说明）、语义效果试听列表；书库阅读主题「还原主题」保留 `hapticEnabled`/`hapticStrength`。备份恢复成功后调用 `leafHaptics.applySettings()` 并按恢复后的偏好触发成功反馈；`haptic_feedback` Android 侧自带 `VIBRATE` 权限清单合并。
- Android 构建约束：`haptic_feedback` 1.0.0 要求 AGP 9 内置 Kotlin 与 Java 17，`android/gradle.properties` 不得设置 `android.builtInKotlin=false`（保留 `android.newDsl=false` 兼容 Flutter 3.47.7），应用 `compileOptions` 为 Java 17；升级该插件前先复核上游 Gradle 要求。

## Dart 与 Android MethodChannel

### `MethodChannel('leaf')`（`lib/main.dart`（`bridge` 常量） ↔ `android/app/src/main/java/cn/kairox/leaf/MainActivity.java:346-431`）

主线程同步分支直接操作用户界面/窗口；其余经 `MainActivity.async` 提交到 `NativeWorkQueues` 单线程 lane（`READ` 容量 16、`STAGE` 4、`SECTION` 3、`FILES` 2）。开启失败/饱和返回 `error("busy", "文件操作正在进行，请稍后重试", null)`；`Exception` 转 `error("io", message, null)`；未识别方法 `notImplemented()` → Dart `MissingPluginException`。

| 方法 | 参数 → 返回 | Dart 调用位置 | 原生实现/语义 |
|---|---|---|---|
| `readerChrome` | `Boolean` → `null` | `lib/reader_chrome.dart:44` | 主线程；设置沉浸模式/系统栏可见性，失败无错误分支 |
| `home` | 无 → `String` | `lib/main.dart`（`main` 中 `home` 调用） | `getFilesDir()` 绝对路径 |
| `systemAppearance` | 无 → `"dark"`/`"light"`/`null` | `lib/book_appearance.dart:37` | 读取 `UI_MODE_NIGHT_MASK`；无副作用 |
| `takeExternalBooks` | 无 → `List<Map>` | `lib/shelf/shelf_import.dart:17` | 主线程取走进程内收件箱；可能含 `{name,error}` 与溢出提示；按 id 去重合并 `open` |
| `performanceHome` | 无 → `{path, fonts}` | `lib/main.dart`（`main` 中 `performanceHome` 调用） | 缓存目录与字体修订（`Build.FINGERPRINT`）；Dart 失败忽略 |
| `soundPlay` | `{pcm: byte[], volume: Number, key: String, fadeMs: Number}` → `null` | `lib/sound/leaf_sound.dart:258` | 入队音频命令；参数非法静默成功 |
| `soundSilence` | 无 → `null` | `lib/sound/leaf_sound.dart:290` | 对全部 voice 15 ms 淡出 |
| `light` | `Double`（`-1.0` 跟随系统）→ `null` | `lib/reader/reading_panel.dart:280`、`lib/reader/reading.dart`（退出恢复 `light`） | 主线程直接写窗口亮度，无参数校验/异常捕获 |
| `pick` | 无 → `[name, bytes]` / `[name, id, created]` / `[name, {token, metadata, files}]` / `null` | `lib/shelf/shelf_import.dart:66-95` | SAF 打开文档（请求码 71，单 pending）；`.leaf` 旧版 ≤ 32,000,000 字节或 ZIP 暂存；`.epub` 走 `EpubArchive.stage`；`.txt` 暂存 ≤ 16 MiB；其他 ≤ 32,000,000 字节；取消返回 `null`；已有对话框 `busy`，异常 `io` |
| `pickCover` | 无 → `byte[]?` | `lib/shelf_covers.dart:25` | `image/*`，读取上限 8 MiB；超限 `io` |
| `pickFont` | 无 → `[name, stagedPath]?` | `lib/reader_font.dart` | 系统文件选择器（`*/*`），流式暂存至缓存并校验 SFNT 头与系统可解析性（上限 48 MiB），失败清理暂存并报 `io` |
| `save` | `{bytes: byte[], name: String, type: String}` → `bool?` | `lib/stats/stats_annual_print.dart:60` | `ACTION_CREATE_DOCUMENT` 写入；成功 `true`，取消 `null`，异常/容量问题 `io` |
| `saveFullBackup` | `{name, metadata, files}` → `bool?` | `lib/shelf/shelf_backup.dart:121` | FILES lane 生成 `LeafBackupArchive` 临时 ZIP 并复制到目标 URI；缺清单参数 `io`；取消 `null` |
| `publishLeafBackup` | `String token` → `bool` | `lib/shelf/shelf_backup.dart:70` | FILES lane 发布暂存原文件；token 失效/异常 `io`，无论成败关闭暂存并清 token |
| `discardLeafBackup` | `String token` → `null` | `lib/shelf/shelf_backup.dart:95` | 幂等清理暂存；不匹配/空 token 返回 `null` |
| `epubTextFiles` | `String id` → `{entries, folder}` | `lib/shelf/book_decoder.dart:71` | STAGE lane；创建 `cacheDir/leaf-epub-*` 临时目录；失败清理；Dart `finally` 删除 |
| `epubChapter` | `{id, path}` → `{entries, spine, folder}` | `lib/perf_cache.dart:224` | SECTION lane；只写目标章节；id/path 无效或 path > 2048 抛 `epub`；id 非法 `io` |
| `epubFirstChapter` | `String id` → `{entries, spine, folder}` | `lib/epub_first_open.dart:10` | STAGE lane；首线性章快速打开，首章 > 2 MiB 拒绝 |
| `epubResource` | `{id, path}` → `byte[]?` | `lib/shelf/book_decoder.dart:3` | READ lane；缺失或混淆字体返回 `null`；> 32 MiB `io`；CRC/尺寸不符 `io` |
| `txtDecode` | `{bytes, encoding?}` → `{text, encoding, alternatives}` | `lib/txt_import.dart:59` | STAGE lane；`TxtDecoding.decode` 错误经 `io` 返回中文原因 |
| `gb` | 原始 `byte[]` → `String` | `lib/txt_import.dart:48` | STAGE lane；旧记录的宽松 GB18030 回退 |
| `pdf` | `{id, page, detail?}` → `int`（page<0）或 `byte[]` PNG | `lib/shelf/book_decoder.dart:55`、`reading_render.dart:239`、`lib/reader/reading.dart`（放大 `pdf` 请求） | READ lane；页数/越界/尺寸/编码错误经 `io` |
| `pdfTile` | `{id, page, left, top, right, bottom, width, height}` → `byte[]?` | `lib/reader_pdf_tile.dart:102` | READ lane；越界/非法区域返回 `null`；PNG 失败 `io` |
| `pdfSearchChunk` | `{id, start, query}` → `{next, hits}` | `lib/reader_pdf_search.dart:50` | READ lane；Android 15+ 否则 `unsupported`；查询/页码错误 `io`；每批 ≤ 4 页 |
| `pdfSelectText` | `{id, page, x, y, aspect, endX?, endY?}` → `Map?` | `lib/reader_pdf_selection.dart:48` | READ lane；SDK<35 返回 `null`；选区超限/非法 `io` |
| `pdfGotoAt` | `{id, page, x, y, aspect}` → `int?` | `lib/reader/reading_interactions.dart:40` | READ lane；SDK<35 返回 `null`；无链接/非法返回 `null` |

**原生 → Dart 事件（同一通道）**：

- `systemAppearanceChanged`（参数 `"dark"`/`"light"`）：由 `SystemAppearanceSignal` 在 `onResume`、`onWindowFocusChanged(true)`、`onConfigurationChanged` 发布，去重后上报；Dart 在 `lib/shelf/shelf_view.dart:21-25` 注册并转发 `_applySystemAppearance`；`cleanUpFlutterEngine` 重置信号，避免重新挂载漏报。
- `externalBooksReady`（参数 `null`）：外部分享/打开 Intent 入队后通知；Dart `_requestExternal()` 调 `takeExternalBooks`。外部文档限制：仅 `ACTION_VIEW`/`ACTION_SEND`/`ACTION_SEND_MULTIPLE`，`content://` 层级 URI，单次 ≤ 8 个且总量 ≤ 512 MiB；拒绝 `.leaf` 分享；类型由扩展名/MIME/魔数识别；错误按项返回，不中断其他项；`ExternalBookIntents` 在 `leaf-external-files`（并发 2）解析暂存，`ExternalBookFiles.epub` 全局同步避免同 id 竞争。

**线程与生命周期**：`READ` lane 独占 `openEpubs` LRU 与 PDF 句柄，`FILES` lane 独占恢复/导出暂存与 pending 状态校验；主线程负责 SAF 参数校验/启动与 `onActivityResult` 转交；`cleanUpFlutterEngine` 清理通道处理器、收件箱回调与音频；`onDestroy` 经 `NativeWorkQueues.close` 在 READ lane 释放 EPUB/PDF 并关闭队列（幂等）。SAF 旧 `leaf-epub-*`、`.leaf-restore-*`、`leaf-backup-export-*` 临时文件仅在启动时清理超过 24 小时的条目。

### 兼容性与迁移约束

- 两端必须同步维护 `MethodChannel('leaf')` 调用名与 `MainActivity` 分支，以及 `leaf/history.v1` 的操作名/参数/错误码；`tools/quality.py contracts` 校验 `leaf` 通道调用集合一致。
- 修改档案、书签、批注、历史事件或 SQLite 结构时必须保持旧数据可读；不兼容变更需递增版本并提供显式迁移/失败拒绝，不得静默重建空库或丢事件。旧 `.leaf` 恢复只按 `rid` 顺序重组完整 v1 事件数组，元数据超过 32,000,000 字节必须明确失败。
- 修改持久化、导入、恢复或删除路径须补充失败回滚、重复导入、损坏/缺失库拒绝与恢复测试，并执行 `python tools/quality.py check`；跨层字段变化需同时核对 Dart/Java 两端源码与测试。
