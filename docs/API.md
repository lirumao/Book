# 接口与数据契约

数据归属与运行时限制见[架构](ARCHITECTURE.md)。修改通道时同步维护调用名、参数、返回值和错误分支。下表中 `?` 表示可选字段或可空结果。

## 书籍、排版与状态

| 接口 | 输入、结果与失败处理 |
|---|---|
| [引擎](../lib/engine.dart) `Book.addBlock`、`Book.finish` | 正文最多 32,000,000 个 UTF-16 单元、400,000 个块，超限抛 `FormatException`。正标题级别写入 `toc`；其中一级或匹配 `_chapterHeading` 的标题写入 `chapterStarts`。完成构建后按只读模型共享。 |
| [TXT](../lib/txt_import.dart) `_decodeTxt` | 有 `txtEncoding` 时严格使用指定编码；旧记录走 `preserveLegacy`，先尝试 UTF-8，再调用 `gb`。新导入使用[原生解码](../android/app/src/main/java/cn/kairox/leaf/TxtDecoding.java)提供候选，编码和 BOM 冲突时拒绝。超过 5,000,000 字节的文件由 `openLargeUtf8TxtWorker` 流式读取，仅接受 UTF-8，最大 16 MiB。 |
| [布局](../lib/reader/reading_layout.dart) `Layout`、[阅读器](../lib/reader/reading.dart) `parkReaderLayout` | 暂存前释放测量对象。仅暂存非 PDF、非窗口化、长度不超过 `_maxCachedBookLength` 且仍在打开缓存中的书。`takeReaderLayout` 按书籍实例和布局条件复用。 |
| [搜索](../lib/search_index.dart) `HanSearchIndex` | 查询的每个编码单元都须在 U+3400 至 U+9FFF，长度为 2 至 `segmentUnits`。索引只筛选候选，命中仍以原文为准。 |
| [锚点](../lib/annotation_anchor.dart)与[批注索引](../lib/annotation_index.dart) | 用原文和上下文校验位置；`anchorPending` 表示等待重定位。重排时保留原始偏移和引用；纸张与高亮颜色索引不得重排复用。 |
| [宿主](../lib/main.dart) `atomic`、`persist` | 临时文件刷新后重命名。同步保存成功使旧检查点失效，失败设置 `failure` 并返回 `false`；调用方恢复本次修改前的字段。 |
| [ReadingStateWriter](../lib/reading_state_io.dart) | `request` 合并排队快照，`expedite` 提前调度，`invalidate` 作废旧代。过期写入不得发布到目标文件。 |

档案 `version` 为 1；[EpubSnapshot](../lib/epub_snapshot.dart) 为 2；[布局索引](../lib/layout_index.dart) `ExactLayoutIndex` 为 1、`FolioCheckpoint` 为 2。用户数据格式变更须提供旧版读取与显式迁移，无法迁移时拒绝并保留原件。

## `leaf` 通道

[bridge](../lib/main.dart) 对接 [MainActivity](../android/app/src/main/java/cn/kairox/leaf/MainActivity.java)。窗口与选择器由主线程处理；[NativeWorkQueues](../android/app/src/main/java/cn/kairox/leaf/NativeWorkQueues.java) 的 READ、STAGE、SECTION、FILES 各自串行，队列间可并行。异步队列不可用或选择器已有请求返回 `busy`，异步 I/O 异常返回 `io`，未实现的方法触发 `MissingPluginException`。

| 方法 | 参数 → 结果 | 边界 |
|---|---|---|
| `home` | 无 → 字符串 | 私有文件目录 |
| `performanceHome` | 无 → `{path,fonts}` | 缓存目录与系统构建指纹 |
| `systemAppearance` | 无 → `dark`、`light` 或空 | 变化事件 `systemAppearanceChanged` 传递新外观 |
| `readerChrome`、`light` | 布尔值、亮度浮点值分别传入 → 空 | 前者切换沉浸模式，后者以 `-1.0` 恢复系统亮度 |
| `takeExternalBooks` | 无 → 映射列表 | `externalBooksReady` 通知后取走收件箱，逐项返回结果或错误 |
| `pick` | 无 → `[name,bytes]`、`[name,id,created]` 或 `[name,{token,metadata,files}]` | 文件选择取消返回空；完整备份先暂存 |
| `pickCover`、`pickFont` | 无 → 封面字节或字体 `[name,stagedPath]` | 分别限制 8 MiB、48 MiB，取消返回空 |
| `save`、`saveFullBackup` | `{bytes,name,type}` 或 `{name,metadata,files}` → `true` 或空 | 成功或取消；完整备份缺少清单或元数据返回 `io` |
| `publishLeafBackup`、`discardLeafBackup` | 令牌字符串 → 有效令牌均返回 `true` | FILES 队列使用后释放暂存；令牌失效时发布报 `io`，丢弃返回空 |
| `epubTextFiles` | 书籍 ID → `{entries,folder}` | STAGE 队列，调用方在 `finally` 删除临时目录 |
| `epubFirstChapter`、`epubChapter` | 书籍 ID 或 `{id,path}` → `{entries,spine,folder}` | 首章走 STAGE，指定章走 SECTION；缺少 ID、路径为空或超过 2048 字符返回 `epub` |
| `epubResource` | `{id,path}` → 字节或空 | READ 队列；缺失或混淆字体返回空，超过 32 MiB 或校验失败返回 `io` |
| `txtDecode`、`gb` | `{bytes,encoding?}` → `{text,encoding,alternatives}`；原始字节 → 字符串 | STAGE 队列，`gb` 用于旧记录的宽松 GB18030 解码 |
| `pdf` | `{id,page,detail?,width?,height?}` → 页数或 PNG | 负页号返回页数；正宽高按请求框缩放，否则长边默认 1800，精细模式 2400 像素 |
| `pdfTile` | `{id,page,left,top,right,bottom,width,height}` → PNG 或空 | [局部渲染](../lib/reader_pdf_tile.dart)使用归一化区域；非法区域返回空 |
| `pdfSearchChunk` | `{id,start,query}` → `{next,hits}` | Android 15 起每批最多 4 页，查询非空且不超过 512 字符；低版本返回 `unsupported` |
| `pdfSelectText` | `{id,page,x,y,aspect,endX?,endY?}` → `{text,boxes,start,end}` 或空 | Android 15 以下或无选区返回空 |
| `pdfGotoAt` | `{id,page,x,y,aspect}` → 页号或空 | Android 15 以下或未命中内部链接返回空 |
| `soundPlay`、`soundSilence` | `{pcm,volume,key,fadeMs}` 或无 → 空 | [音频输出](../android/app/src/main/java/cn/kairox/leaf/LeafSoundPlayer.java)异步混音或淡出；返回不保证声音已播放 |

## 导入与恢复

- [外部入口](../android/app/src/main/java/cn/kairox/leaf/ExternalBookIntents.java)接收系统打开、单个或多个分享的 `content://` 文档，每次最多 8 个、合计 512 MiB；`.leaf` 从应用内选择。[书架导入](../lib/shelf/shelf_import.dart)复用相同内容的书，失败回滚新增记录并清理暂存。
- [EpubArchive](../android/app/src/main/java/cn/kairox/leaf/EpubArchive.java)校验路径、同名冲突、大小、CRC 和加密类型。条目最多 50,000，总解压量最多 1 GiB。拒绝路径穿越及不支持的加密。
- [LeafBackupArchive](../android/app/src/main/java/cn/kairox/leaf/LeafBackupArchive.java)使用 ZIP，`leaf-format` 内容为 `leaf-full-v2\n`，随后为 `state.json`、`files/` 下的资源与 `checksums.tsv`。元数据最多 32,000,000 字节，索引最多 3 MiB；资源最多 10,000 个，单书 384 MiB、封面 8 MiB、合计 2 GiB。校验顺序、路径、尺寸与摘要；发布以独占硬链接创建，冲突不覆盖，失败撤销本次链接。
- [恢复入口](../lib/shelf/shelf_backup.dart) `_restoreReadingBackup` 接受旧 `.leaf` 字节或完整清单。`validateArchive` 校验后核对书库与文件引用；用户确认后刷新历史、暂存并封存新代，写入 `before-restore`，发布资源，再切换状态。`persist` 失败恢复旧 `db`；未消费的令牌在 `finally` 释放。成功后清理阅读缓存并刷新设置。

## `leaf/history.v1` 与统计

[历史协调层](../lib/history_store.dart)调用 [LeafHistoryStore.dispatch](../android/app/src/main/java/cn/kairox/leaf/LeafHistoryStore.java)。每次传入 `generation`，格式为 `h[0-9a-f]{32}`，数据库为 `leaf-reading-<generation>.db`。独立单线程处理，切代关闭旧连接。SQLite 版本 1；损坏、缺库或不支持升级时拒绝打开，禁止用空库覆盖。

| 状态 | 操作与附加参数 | 结果 |
|---|---|---|
| 门禁前 | `create`；`prune(previous?)` | 创建未封存新代，已有同名库则拒绝；清理保留当前与前一代。均返回空。 |
| 未封存 | `ingest(batch)`、`seal` | 批量写入或封存，返回新修订号。其他受门禁操作报 `History not sealed`。 |
| 已封存 | `revision`、`pulse(batch)` | 读取修订号或按实时键更新并返回新修订号。此时 `ingest` 和 `seal` 报 `Staging already published`。 |
| 已封存 | `query(kind,args)` | 返回映射列表，校验 `args.rev`；可用查询见 [LeafStatsQueries](../android/app/src/main/java/cn/kairox/leaf/LeafStatsQueries.java)。 |
| 已封存 | `impact`、`delete`，均传 `{refs,allCopies,rev}` | 分别返回受影响物理行数和删除后修订号；引用变化或计数不符时事务失败。 |
| 已封存 | `export(prefix)` | 前缀以 `"events":[` 结束，按 `rid` 重组完整 v1 事件数组并返回字节。超过备份元数据限制返回 `HISTORY_V1_LIMIT`，不截断。 |

批次项为 `{payload,sig?,row?}`，`pulse` 要求 `row.k`；Dart 每批最多 192 项，原生上限 256。修订冲突或其他历史异常返回 `HISTORY`。[readingRows](../lib/reading_rows.dart) 对同键同签名记录保留首条，异签名冲突整组隔离。原生事务同步更新有效投影与日汇总。

`_stageHistoryGeneration` 将旧事件分批写入并封存，状态发布后 `events` 为空数组。`flushHistory` 失败保留待写记录；成功写入和 `deleteHistoryRefs` 成功后递增 `_readingDataRevision` 与 `historyChanges.value`。

[Stats](../lib/stats/stats_view.dart) 接受 `id`、`key`、`openRecord`、`embedded`，内部用 `historyQuery`、`historyDeleteImpact`、`deleteHistoryRefs` 构造 [ReadingStatsProjection](../lib/reading_stats_projection.dart)。范围缓存区分书籍、数据修订、元数据修订与日期。

## 反馈与构建兼容性

- [音效](../lib/sound/leaf_sound.dart) `_playInContext` 禁用时直接返回；非释放事件先移除旧按住记录，音量为零时在更新节奏前返回。
- [触觉](../lib/haptics/leaf_haptics.dart) `applySettings` 应用 `hapticEnabled` 和 `hapticStrength`，关闭时取消振动；`previewStrength` 需要振幅控制能力。触发与回退见[设计系统](DESIGN_SYSTEM.md)。
- [Gradle 属性](../android/gradle.properties)设置 `android.builtInKotlin=false`、`android.newDsl=false`。[插件声明](../android/settings.gradle.kts)与[应用插件](../android/app/build.gradle.kts)分开配置。锁定的 `haptic_feedback` 使用 Kotlin 编译选项和 Java 17 目标，当前 Flutter、AGP 与 Kotlin 组合仍须在干净 runner 验证。
