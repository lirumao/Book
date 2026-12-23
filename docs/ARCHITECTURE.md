# 架构与技术不变量

## 平台与目录结构

- 目标平台：仅支持 Android，最低 Android 8.0，面向 ARM64，应用 ID `cn.kairox.leaf.epub`。
- 技术栈：Flutter / Dart + Android 原生桥接（Java / Kotlin），工具链与依赖版本以工程配置和锁文件为准。

| 路径 | 说明 |
|---|---|
| `lib/` | 业务与阅读引擎：`reader/` 排版翻页、`stats/` 统计与历史、`shelf/` 书架导入与备份、`epub/` 解析、`sound/` 音效、`haptics/` 触觉适配 |
| `android/` | 原生桥接、音频混音与发布签名配置 |
| `assets/`、`typefaces/`、`shaders/` | 运行时资源、字体与着色器 |
| `test/`、`android/app/src/test/` | Flutter 回归与 Android JVM 测试 |
| `tools/` | 质量门禁、构建发布脚本与工程测试 |
| `fixtures/` | 可复用测试语料（见 `fixtures/README.md`） |
| `docs/` | 架构、设计系统、API、测试登记、发布流程、许可证与页面截图 |
| `build/` | 未跟踪生成物。历史 APK 与审计材料归档在仓库外 `../Book-archive/` |

## 模块索引与边界

- `lib/main.dart`、`lib/shelf/`、`lib/shelf_*.dart`：应用入口、书架展示、导入分流、备份恢复、收藏与标注页面；使用 Cupertino 组件族，书籍以 SHA-256 为主键。
- `lib/design_tokens.dart`、`lib/leaf_visual.dart`：设计令牌（原始、语义与组件令牌）及图标系统的唯一数值来源；视觉规则、主题映射与验收标准见 `docs/DESIGN_SYSTEM.md`。
- `lib/engine.dart`、`lib/epub/`、`lib/epub_first_open.dart`、`lib/epub_snapshot.dart`：EPUB 容器/OPF/spine 解析、正文与章节索引、首次打开与快照缓存；ZIP 由原生侧流式校验条目数、单项与总输出大小及 CRC，校验失败不渲染。
- `lib/reader/`、`lib/reader_*.dart`、`lib/layout_index.dart`、`lib/reader_positions.dart`、`lib/reading_rows.dart`：TextPainter 排版、分页、卷页动画、选择、书签与定位；分段让出 UI 线程，按屏幕尺寸重新分页，异步结果按生成号淘汰，缓存释放回收 Image/TextPainter 资源。阅读时长行的合法性、同键同签名去重与异签名冲突隔离规则由 Dart 与原生共用。
- `shaders/turn.frag`、`shaders/dock.frag`：卷页与停靠栏着色器；曲率、阴影与阈值属于需实测验证的工程约束。
- `lib/stats/`、`lib/reading_stats_projection.dart`、`lib/history_store.dart`、`lib/annotation_*.dart`：阅读计时、统计投影与历史页面、标注锚点与高亮绘制；原始事件经 `leaf/history.v1` 写入私有 SQLite 分代数据库，合法层投影与按书/日期汇总同事务维护，删除按物理记录修订校验。状态文件只保留书库、设置、目录元数据与数据库分代指针，通过临时文件刷新重命名写入。
- `lib/sound/`、`lib/sound/leaf_sound.dart`：Cuelume 交互音效移植与本机实时合成播放（14 类提示音、4 种风格），不打包音频资源、不访问网络；音效偏好存入 `settings`，备份恢复后同步刷新音效控制器。
- `lib/haptics/leaf_haptics.dart`：基于 `haptic_feedback`（语义触觉，Android 走 `HapticsUsage.media` 以不被系统触摸触感开关静音）与 `vibration`（能力检测、取消、回退预设与振幅试听）的业务适配层；负责语义映射调用、全局开关、三档强度偏好、重复触发抑制与生命周期，语义触觉不可用或失败时按序回退到未修改预设，不实现震动引擎；`settings` 的 `hapticEnabled`/`hapticStrength` 由音效之外独立持久化，备份恢复与关闭开关时同步取消并阻止后续震动。
- 统一交互语义：翻页动画完成后触发 `pageTurn`，书签下拉首次越过阈值触发 `bookmarkThreshold`，高亮/批注/书签/删除仅在持久化成功后触发确认，音效、动效与触觉共享同一业务事件时机，禁止按帧或手势更新触发。
- `android/app/src/main/java/cn/kairox/leaf/`：`MethodChannel('leaf')` 原生桥接（SAF、应用私有目录、GB18030/UTF-8 TXT 解码、PdfRenderer、窗口外观信号与外部文件入口）、`LeafSoundPlayer` 低延迟 AudioTrack 混音与 `LeafHistoryStore`/`LeafStatsQueries` SQLite 历史库；原生通道任务串行执行，不联网、不执行脚本。
- 组织与跨层契约：`lib/` 各领域目录通过 `part` / `part of` 归属 `main.dart` 或 `engine.dart`；`extension` 不直接调用受保护成员，需变更状态时通过所属 `State` 的私有转发方法完成。`MethodChannel('leaf')` 与 `leaf/history.v1` 的调用名和分支须在 Dart 与原生两端同步维护，`tools/quality.py contracts` 校验 leaf 通道一致性。
- 模块接口、数据流与跨层调用契约见 `docs/API.md`；测试语料与测试范围见 `fixtures/` 与 `docs/TEST_FILES.md`。

## 数据模型与完整性

- 包名固定 `cn.kairox.leaf.epub`，发布证书固定为 `CN=Kairo Book Release`，保证覆盖升级不丢数据。
- 图书与阅读数据仅在应用私有目录和用户选择的本地位置持久化；导入限制与路径校验不可放宽；ZIP/EPUB 拒绝路径穿越、外部实体、畸形或超限容器，阅读内容不加载外部链接。
- 标注锚点使用原文与上下文校验；读写失败必须回滚并保留原数据，不得静默丢失阅读记录。
- 阅读时长事件以私有目录 SQLite 为权威源，状态 JSON 通过 `historyStore` 指针原子切换数据库分代；首次迁移与旧 `.leaf` 恢复先分批封存新代再发布，缺失或损坏数据库不得被空库覆盖。
- 旧版 `.leaf` 备份恢复按 `rid` 顺序重组完整 v1 事件数组；元数据超过 32,000,000 字节必须明确失败而非截断；损坏或未封存的写入不得替换当前世代。

## 运行时安全边界

- 应用运行时仅处理静态文本，不执行脚本、不访问网络、不加载外部文件链接或动态代码；不得向应用、随包资源、原生层或运行流程引入此类能力。
- 该约束仅针对应用运行时；工程开发中的依赖获取、Git 提交与推送、GitHub Release、CI 等网络操作属于合法工程流程，不属于运行时能力。

## 性能与交互不变量

- 排版、分页、动画与性能优化须基于实际测量并验证实际运行效果、关键交互与代表性屏幕尺寸，对照既有性能基线；不得为速度牺牲排版质量、数据准确性或功能完整性。
- 保持统一设计语言、清晰层级、可读性、对比度、触控可达性与无障碍语义；关键动效保持空间连续，支持中断与减少动态效果设置。
