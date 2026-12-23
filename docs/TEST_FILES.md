# 测试文件文档

## 登记规则

- 仅保留可复用于回归、数据完整性或性能基线的测试。验证后删除未登记或一次性测试及空测试目录。
- 新增、合并或删除测试时，同步更新路径、用途、覆盖范围、运行方式与维护说明。

## 当前保留测试文件

| 路径 | 用途 | 覆盖范围 |
|---|---|---|
| `test/leaf_statistics_projection_test.dart` | 阅读统计投影、合法行去重、会话折叠与范围缓存回归 | `readingRows` 异常/冲突/重复、两分钟显示阈值与会话断开、跨日期/闰日/夏令时、查询绑定与缓存失效 |
| `test/leaf_stats_archive_ui_test.dart` | 阅读档案（单书）五种时间范围视觉与交互回归 | 日/周/月/年/全部共享编辑式骨架与矢量矩阵、24 小时真实分布、七日与 4/5/6 自然周月度矩阵、十二微型日历、全部仅真实年份与年月下钻、紧凑日期记录与详情/收藏/历史/导出入口、百分位矩阵与小于 1% 进度、320dp 2 倍字号深色及 360/412dp 适配、空档案状态；`LEAF_STATS_CAPTURE_DIR` 设置时输出截图（含仅测试使用的网格辅助线） |
| `test/leaf_statistics_ui_test.dart` | 统计首页、书架式书目网格、阅读日记与筛选/日期选择回归 | 统计标题与日历入口、默认总计与每日/每周/每月/每年/总计周期切换及日期标题、年度/全部 SQLite 聚合复算与选中状态、年度每日热力格展示与图例（仅在每年且有数据时）、周期与阅读时长标签水平对齐、选柱状态槽与当天记录、日 24/月全日期桶与未来桶不可选、三列书架网格直开书籍档案与缺失元数据/空书名、阅读历史按月分组/封面/单书时长、日历底部弹窗星期对应/记录圆点/未来禁用/回到今天/具体日期筛选与年月选择器切换、筛选底部弹窗（不限/年/月模式、起止端点双列、年份与月份循环滚尺双向回绕、跨年月份区间含起止、结束早于起始拒绝提交、原位图书搜索与循环滚尺定位、重置恢复不限与全部图书、具体日期保留至时间编辑）、已移除长期回顾且年度导出与阅读目标保留在统计首页、空态与空书目、320dp/深色/2 倍字号、阅读目标模块实时 SQLite 时长与年度读完数据、调整目标入口与保存失败回滚、目标模块位于读过的书上方、单书档案默认全部、年度 PNG 仍来自年视图、当日阅读页不再提供当日统计入口 |
| `test/leaf_day_page_ui_test.dart` | 当日阅读页编辑式布局、小时矩阵、记录比例条与渐进披露回归 | 日期/星期/累计时长/书籍与次数统计、24 小时真实聚合色阶与回退开始小时口径、单书分组与记录倒序、三列网格与最长记录比例条、明细/收起展开精确起止与毫秒、多书独立展开状态、书籍摘要进入阅读档案、记录进入会话详情、空日零值与全灰矩阵、加载失败重试不显示零值、320dp 深色 2 倍字号长文本无溢出；`LEAF_STATS_CAPTURE_DIR` 设置时输出截图 |
| `test/stats_history_delete_route_test.dart` | 阅读历史详情与删除路由回归 | 每周统计选柱进入当日详情、详情只读、两级确认、取消与事务失败保序、单条与整会话删除互不误删 |
| `test/reader_bookmarks_return_test.dart` | 阅读器书签、批注与阅读生命周期回归 | 分页单指与连续滚动双指添加/取消/再添加、短拉/回撤/取消/保存失败回滚、同页多锚点与其他页保留、Turn 与卷页纹理像素及缓存失效、注释临时浏览与链接逐级返回、页脚/工具栏互斥、窄屏大字号与页边距对齐和命中区；翻页后位置持久化与重开恢复、首尾页边界、动画中重复点击不跳页、取消拖拽恢复、屏幕变化重排保持文本偏移、批注经重排与重开后仍锚定原文、批注面板分类/编辑笔记/删除持久化、后台暂停与恢复阅读会话 |
| `test/leaf_epub_parser_test.dart` | EPUB 2/3 解析、路径安全与快照回归 | 元数据/封面/CSS/插图/中文与特殊字符、EPUB 3 导航与嵌套目录、EPUB 2 NCX、首章与目标章节读取、磁盘索引解析、路径穿越与外部链接忽略、缺失文件/畸形 XML/悬空引用/固定版式/外部实体/超限章节/坏编码拒绝、损坏 NCX 回退、快照往返与损坏快照拒绝 |
| `test/leaf_text_and_session_test.dart` | TXT 文本解析、大文件导入、阅读计时与引擎基础不变量回归 | `plain` 中文/特殊字符/章节识别、大 TXT UTF-8 规范化、空/超限/NUL/坏编码/超长单行拒绝、可控起点 `Session` 的 5 秒阈值/跨午夜切分/连续段合并/非活跃间隔与迟到脉冲/乱序忽略、`coverage` 合并截断、`cluster` 代理对、`Book.pageAt` 首尾边界 |
| `test/leaf_state_and_annotations_test.dart` | 批注锚点、档案结构校验、原子写入与异步检查点回归 | 代理对切片、上下文验证、唯一迁移、`AnnotationIndex` 过滤与重叠顺序、EPUB 旧锚点升级与最近锚点/比例回退、`validateArchive` 合法/越界/重复键/坏日期/书签关联拒绝、`atomic`/`persist` 往返与失败无半成品、`ReadingStateWriter` 成功/新代覆盖旧代/阶段失败保留旧文件/取消/500 条事件分块写入 |
| `test/leaf_reader_engine_test.dart` | 分页几何、布局索引、页码检查点与章节缓存回归 | 页起点严格递增与首尾边界、字号/视口变化页数增长、章节强制分页与块映射、窄视口安全、`ExactLayoutIndex` 往返与损坏拒绝、`FolioCheckpoint` 往返/损坏拒绝/续算、`SectionStore` 缓存命中/并发合并/LRU/权重淘汰/队列上限/invalidate/异常传播 |
| `test/leaf_design_tokens_test.dart` | 设计令牌单一来源与主题映射回归 | 既有 `LeafColors`/`LeafSpacing`/`LeafRadius`/`LeafMotion`/`BookGlassTokens` 等别名与原始令牌数值一致、浅色/深色语义调色板、阅读纸张与墨色/高亮算法、`ThemeExtension` 与 `CupertinoThemeData` 桥接 |
| `test/leaf_sound_test.dart` | 交互音效移植与设置回归 | 4 种风格 × 14 类提示音配方完整性、与 Cuelume 0.2.10 离线参考渲染的逐样本比对、全部音效有限且可听、16-bit PCM 小端量化、上下文（方向/强调/count 时长）与 press/release 分层、控制器音量组合/静音/缓存/主题覆盖/输入节流/按键配对、书库「更多 → 交互音效」开关与风格持久化 |
| `test/leaf_haptics_test.dart` | 交互触觉令牌、适配层与设置回归 | Haptic Tokens 全部语义映射到已安装上游枚举与回退预设、语义事件仅调用 Haptic Feedback、冷却去重、全局关闭取消 Vibration 并阻止后续、能力检测与未修改 Vibration 预设回退、振幅能力门控强度试听、书库「更多 → 交互震动」开关/强度/试听持久化 |
| `test/leaf_custom_font_test.dart` | 思源黑体默认字体与自定义字体导入/管理回归 | 默认 `LeafNotoSansSC` 字体映射与中文渲染、旧键 `pingfang-sc` 迁移、`.ttf`/`.otf` 异步导入与私有目录持久化、`FontLoader` 动态注册、缺字回退链、非法/损坏/不支持文件拒绝且零残留、删除非当前与当前字体自动回退默认、冷启动恢复持久化选择与缺失文件兜底、字体管理页编辑式视觉参数、字体隔离、分类筛选与管理模式移除入口、预览/切换/导入/删除交互、窄屏与 2 倍字号布局稳定、深色主题适配 |
| `test/support/leaf_stats_fixture.dart` | 上述测试共享的统计渠道与临时目录夹具 | 模拟 `leaf/history.v1` 渠道、合成书库与事件数据、保存回执与失败注入、证据模式字体与图标加载、可选可返回路由与开发网格辅助线 |
| `test/support/epub_fixture.dart` | EPUB 2/3 程序化测试语料构造器 | 内存中的中文/特殊字符正文、嵌套目录、插图、封面、CSS、EPUB 3 导航与 EPUB 2 NCX；支持覆盖/移除条目注入异常样本 |
| `tools/tests/test_engineering.py` | 工程自动化工具回归 | 版本解析/递增/冲突校验/同版本复用、发布并发锁、原子归档与 SHA-256/来源清单、归档防覆盖、Flutter/工具/Android 测试登记、leaf 原生契约、增量测试映射 |
| `tools/tests/test_cloud_release.py` | 云端发布与轻量标签发版回归 | 标签格式与 pubspec 严格一致校验、提交必须在 main 且工作区干净、Release 存在性 API 区分 404/错误、签名材料还原/拒绝覆盖/无值输出/清理、来源清单字段与证书/干净状态校验、gh release 命令复用、已存在 Release 阻止上传、版本单调递增与标签防复用、原子推送不带 force、Gradle Wrapper 可执行位契约、quality/release 在线模式与本地离线默认回归 |
| `android/app/src/test/java/cn/kairox/leaf/EpubArchiveTest.java` | Android EPUB 原生导入与资源边界 JVM 回归 | 内容寻址暂存与重复导入复用、临时文件清理、文本/可选用资源落盘、路径穿越/绝对路径/反斜杠/文件目录冲突拒绝、DRM 拒绝与字体混淆跳过、首章预览预算、损坏 ZIP/缺失容器拒绝、`fixtures/*.epub` 真实语料暂存 |
| `android/app/src/test/java/cn/kairox/leaf/LeafBackupArchiveTest.java` | Android 完整备份归档 JVM 回归 | 原文件/自定义封面导出、校验清单验证、暂存与发布、幂等恢复、冲突不覆盖、元数据/资源篡改与截断/缺索引拒绝并清理暂存、非法路径与无效封面拒绝、空元数据/缺失原文件失败 |
| `android/app/src/test/java/cn/kairox/leaf/TxtDecodingTest.java` | Android TXT 编码识别 JVM 回归 | UTF-8/UTF-16LE/BE BOM、无标记 UTF-16 ASCII 猜测、GB18030/Big5、强制编码与 BOM 冲突、UTF-32/空/超 5MB/不支持编码拒绝、NUL 与不可解码二进制拒绝 |
| `android/app/src/test/java/cn/kairox/leaf/BookDocumentTypeTest.java` | Android 文档类型识别 JVM 回归 | 扩展名/大小写/`isBook`/MIME 识别、PDF 魔数 1024 字节窗口、合法 EPUB OCF 首个 stored `mimetype` 识别、普通 ZIP/纯文本/空输入拒绝 |
| `android/app/src/test/java/cn/kairox/leaf/CustomFontFilesTest.java` | Android 自定义字体暂存与 SFNT 校验 JVM 回归 | 合法 `.ttf`/`.otf`（含真实 `NotoSansSC-Regular.otf`）流式暂存、空文件/非字体/TTC/WOFF/截断/越界/缺表/坏魔数/超限拒绝并清理临时文件 |

## 核心业务回归矩阵

架构重构前必须确认下表对应测试通过；修改无法精确映射的公共核心（`lib/main.dart`、`lib/engine.dart`、`pubspec.yaml`、Android/资源等）时，`tools/quality.py incremental` 会保守回退到全部 Flutter 测试。

| 风险域 | 核心行为 | 自动化覆盖 | 未覆盖风险与补充验证 |
|---|---|---|---|
| 导入与解析 | EPUB 2/3 容器/OPF/spine/导航、TXT 编码、PDF 入口、损坏/超限/路径穿越拒绝、导入失败清理 | `leaf_epub_parser_test.dart`、`leaf_text_and_session_test.dart`；`EpubArchiveTest`、`TxtDecodingTest`、`BookDocumentTypeTest`；真实 `fixtures/*.epub` 原生暂存；leaf 原生契约 | 尚未覆盖 PDF 实际渲染/文本选择设备行为、原生剪贴板/SAF 外部入口及 ZIP64 极端样本；拆分 `engine.dart`/`epub/` 前先补 PDF 与外部文件入口回归 |
| 阅读、分页与进度 | 页起点/首尾边界、章节映射、字号/视口重排、位置保存与恢复、连续翻页与取消、缓存失效 | `leaf_reader_engine_test.dart`（分页、`ExactLayoutIndex`、`FolioCheckpoint`、`SectionStore`）、`reader_bookmarks_return_test.dart`（翻页持久化/重开、边界、动画中重复点击、取消拖拽、屏幕变化重排） | 连续滚动模式深层滚动、折叠屏/多窗口与高质量插图书重排暂无自动化覆盖；拆分 `reader/` 前补连续滚动位置恢复回归 |
| 书签、批注与导航 | 添加/取消/回滚、锚点绑定与迁移、重排后定位、批注分类/编辑/删除持久化、链接逐级返回 | `reader_bookmarks_return_test.dart`（书签、批注面板、重排/重开锚定、预览返回）、`leaf_state_and_annotations_test.dart`（锚点验证/迁移/索引、旧版升级） | 通过长按拖拽新建选区高亮的手势路径、跨书批注收藏页仍无独立回归；拆分前补选择手柄与新建高亮边界测试 |
| 状态与备份恢复 | JSON 状态原子写入、失败回滚、异步检查点取消/换代、TXT 大文件写入、完整备份导出/校验/发布、损坏拒绝 | `leaf_state_and_annotations_test.dart`（`validateArchive`、`atomic`/`persist`、`ReadingStateWriter`）、`LeafBackupArchiveTest`（导出/暂存/发布/篡改/路径/封面）、`reader_bookmarks_return_test.dart`（保存失败回滚） | Dart 侧书架“恢复完整备份并替换记录”的完整 UI 流程、真实磁盘满/权限故障注入尚未自动化；`.leaf` 旧版 `rid` 重组与原生代际迁移失败路径尚未自动化覆盖 |
| 阅读统计与历史 | 阅读时长计算、重复防护、跨日/闰日/时区、后台恢复、SQLite 原始/合法/汇总一致性、删除回滚、目标、年度导出 | `leaf_text_and_session_test.dart`（`Session` 可控起点/跨午夜/活跃窗口）、`leaf_statistics_projection_test.dart`、统计三页 UI 测试、`stats_history_delete_route_test.dart` | 系统时区变更与真实应用异常退出由 `Session` 本地时间注入/生命周期状态覆盖；真实 SQLite 库的触发器、汇总重算与 prune 清理暂无自动化覆盖 |
| 交互音效 | 14 类提示音 × 4 种风格合成、上下文整形、设置持久化与主题切换 | `leaf_sound_test.dart`（含离线参考逐样本比对） | AudioTrack 低延迟混音与音频焦点/蓝牙切换仍以人工验证为主 |
| 交互触觉 | 上游语义映射、禁用取消、冷却去重、能力降级与设置持久化 | `leaf_haptics_test.dart`（渠道级真实插件调用与设置面板） | 马达手感与不同厂商触觉强度以人工验证为主 |
| 视觉与适配 | 设计令牌单一来源与主题映射、编辑式统计页、320dp/2 倍字号/深色、空态与可读性 | `leaf_design_tokens_test.dart`、`leaf_statistics_ui_test.dart`、`leaf_stats_archive_ui_test.dart`、`leaf_day_page_ui_test.dart` | 动 UI 前运行对应用例并遵循 `docs/DESIGN_SYSTEM.md`，用 `LEAF_STATS_CAPTURE_DIR=build/evidence/...` 留存截图对照；使用黄金快照时注意渲染平台差异 |
| 发布与签名 | 版本单调递增、冲突阻止、并发发布锁、标签与版本一致、ARM64/证书校验、SHA-256、源码提交对应、防覆盖归档、云端 Release 防重复 | `tools/tests/test_engineering.py`（版本/锁/原子归档/来源清单）、`tools/tests/test_cloud_release.py`（标签/在线门禁/签名还原/发布预检）、`quality.py contracts`、`tag_release.py --dry-run` | 真实 APK 签名与产物校验由云端正式构建或本地应急构建执行 |

## 运行与验证

- 静态检查规则：`analysis_options.yaml`；命令：`flutter analyze --no-pub`
- 单个 Flutter 测试文件：`flutter test --no-pub <测试文件>`，将 `<测试文件>` 替换为表中的 `*_test.dart` 路径。
- 全部 Flutter 测试：`flutter test --no-pub --reporter expanded`
- `test/support/` 下的夹具由测试文件导入，不单独运行。修改统计查询或删除协议时同步维护 `leaf_stats_fixture.dart`；修改 EPUB 解析契约时同步维护 `epub_fixture.dart`。
- 工具自测：`python -m unittest discover -s tools/tests -p "test_*.py" -v`
- Android JVM 测试：`python tools/quality.py android-jvm`（离线 Gradle `:app:testDebugUnitTest`）
- 工程门禁：`python tools/quality.py check`（本地默认离线：契约、工具自测、依赖、Android JVM、静态分析、全量 Flutter）；云端 CI/发布使用同一入口加 `--online`
- 增量门禁：`python tools/quality.py incremental [--base REV]`（按变更运行工具自测、Android JVM 与相关 Flutter 测试，公共核心回退全量）
- 图形测试仅在设置 `LEAF_STATS_CAPTURE_DIR` 时输出截图到该目录；默认不产生文件。
