# 架构与数据归属

平台范围见 [Book](../README.md)。[应用构建配置](../android/app/build.gradle.kts)定义应用 ID、SDK 与 Java 编译目标；[依赖清单](../pubspec.yaml)和[锁文件](../pubspec.lock)定义 Flutter 资源与依赖。应用桥接由 Java 实现，Kotlin DSL 用于 Gradle 配置。

## 依赖方向

| 层 | 入口与边界 |
|---|---|
| 应用宿主 | [main](../lib/main.dart) 持有运行状态；[应用外壳](../lib/shelf/app_shell.dart)提供主题与导航。领域扩展通过所属 State 的方法更新界面。 |
| 导入 | [书架](../lib/shelf/shelf_import.dart)分流选择器与外部输入；[解码器](../lib/shelf/book_decoder.dart)将本地文件交给对应解析路径。 |
| 阅读 | [引擎](../lib/engine.dart)构造正文模型；[排版](../lib/reader/reading_layout.dart)计算页面；[阅读器](../lib/reader/reading.dart)持有视口、选择与纹理。异步结果仅在对应书籍和布局仍有效时发布。 |
| 统计 | [历史协调层](../lib/history_store.dart)管理写入与代际切换；[统计投影](../lib/reading_stats_projection.dart)为[统计页面](../lib/stats/stats_view.dart)提供范围查询和删除预览。 |
| 反馈 | [音效](../lib/sound/leaf_sound.dart)负责合成与播放调度；[触觉](../lib/haptics/leaf_haptics.dart)适配平台插件。交互规范见[设计系统](DESIGN_SYSTEM.md)。 |
| Android | [MainActivity](../android/app/src/main/java/cn/kairox/leaf/MainActivity.java)连接系统文件选择、私有文件、窗口、PDF 与音频；[历史库](../android/app/src/main/java/cn/kairox/leaf/LeafHistoryStore.java)管理 SQLite。 |

## 存储边界

- 原书以内容 SHA-256 标识。应用私有目录保存原书、自定义封面、导入字体与阅读数据；用户选择导出位置。
- 状态 JSON 持有书库、设置、标注与历史库分代指针。阅读事件以该指针指向的 SQLite 数据库为准。
- EPUB 快照、章节、搜索与布局索引是可重建缓存。缓存失败时从原书重新生成，不能覆盖用户记录。
- [接口契约](API.md)定义队列、磁盘格式、通道参数、错误、迁移与失败回滚。

## 运行时安全

应用只处理本地静态内容，不联网、不执行书内脚本或外部动态代码、不加载外部链接。系统传入的文档先校验来源、类型和大小；归档条目须通过路径与资源限制。开发工具和云端工作流不属于应用运行时。
