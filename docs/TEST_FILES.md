# 验证矩阵

在仓库根目录使用 PowerShell 7。按改动影响叠加检查，按下表选择测试。未自动覆盖的受影响路径记录人工结果或未验证原因。

## 本地验证

**适用场景**：项目文档、工程配置、功能或数据变更。

**前置条件**：文档检查需要 Git；运行应用测试前按[共享环境](../.github/actions/setup-flutter-android/action.yml)准备工具链，首次运行 `flutter pub get`。直接运行 Gradle 前确认 [Gradle 设置](../android/settings.gradle.kts)读取的本机 `flutter.sdk` 指向 Flutter SDK。

**执行步骤**：

| 范围 | 必做检查与可执行示例 |
|---|---|
| 纯文档 | `git diff --check`；逐一解析文档相对链接，核对符号、配置键和命令。无需运行 Flutter 或 Gradle。 |
| 工作流 | 解析改动的 YAML，核对触发条件、权限、输入输出、本地 Action 路径及 Bash 语法。 |
| 局部修改 | 对改动文件分析或运行对应测试。例如 `flutter analyze --no-pub lib/design_tokens.dart` 或 `flutter test --no-pub test/leaf_design_tokens_test.dart`。 |
| 跨模块、持久化、备份、迁移 | 运行下表受影响的 Flutter 测试。例如 `flutter test --no-pub test/leaf_state_and_annotations_test.dart test/reader_bookmarks_return_test.dart`。 |
| Android 原生或 Gradle | 追加 `.\android\gradlew.bat -p android :app:testDebugUnitTest --no-daemon --console=plain`。通道变更核对 [Dart 和 Java 两端](API.md)，模拟通道只证明调用端行为。 |
| UI | 在浅色、深色、320 dp 窄屏及两倍字号下检查主操作、语义、文字溢出和遮挡。按[设计系统](DESIGN_SYSTEM.md)检查高对比、降低透明度、减少动态效果；令牌提取对照同条件截图。 |
| 性能与着色器调整 | 固定设备、构建模式、样本、视口、操作路径和预热条件，重复测量修改前后耗时与内存，记录数据和视觉结果。 |
| 依赖与资产 | 按[授权索引](LICENSES.md)核验来源及分发声明。 |
| 完整检查与发布 | 完整检查交给 [CI](../.github/workflows/ci.yml)。查看 `Book CI` 中首个失败步骤，按需手动运行全量检查；发布按[发布流程](RELEASE.md)。 |

**完成判据**：选定检查通过，结果对应目标提交或当前改动；失败时记录复现输入及失败步骤。跳过的任务不能作为通过证据。

## 业务风险与证据

| 风险 | 自动检查入口与断言 | 需另行验证 |
|---|---|---|
| 导入与解析 | [EPUB](../test/leaf_epub_parser_test.dart)、[TXT](../test/leaf_text_and_session_test.dart)、[原生归档](../android/app/src/test/java/cn/kairox/leaf/EpubArchiveTest.java)：导航、非法路径、编码、真实容器暂存 | 系统选择、外部分享、重复导入、PDF 真机渲染与选择 |
| 阅读与标注 | [引擎](../test/leaf_reader_engine_test.dart)、[书签与返回](../test/reader_bookmarks_return_test.dart)：分页边界、索引、内存释放、重排定位、取消与回滚 | 连续滚动位置、长按拖选、多窗口与插图书 |
| 状态与恢复 | [状态写入](../test/leaf_state_and_annotations_test.dart)验证失败保留旧文件、500 条事件写入后 JSON 完整性，未断言分块次数；[原生备份](../android/app/src/test/java/cn/kairox/leaf/LeafBackupArchiveTest.java)验证损坏拒绝、冲突与清理 | 旧档升级、完整恢复界面、磁盘满、权限失败与分代切换失败后重开 |
| 统计与删除 | [投影](../test/leaf_statistics_projection_test.dart)、[当日页](../test/leaf_day_page_ui_test.dart)、[删除路由](../test/stats_history_delete_route_test.dart)：去重、时间倒序、比例条宽度和删除回滚。当日页未断言三列几何 | 真实 SQLite 触发器、汇总重算、清理、跨时区与异常退出 |
| 音效与触觉 | [音效](../test/leaf_sound_test.dart)比对参考帧数和六个位置的双声道采样；[触觉](../test/leaf_haptics_test.dart)验证插件调用、冷却、失败回退和关闭 | 真机混音延迟、蓝牙切换、马达强度 |
| 外观与字体 | [令牌](../test/leaf_design_tokens_test.dart)、[字体](../test/leaf_custom_font_test.dart)、[统计界面](../test/leaf_statistics_ui_test.dart)、[单书档案](../test/leaf_stats_archive_ui_test.dart)：主题映射、字体回退、空态和布局 | 动效中断、玻璃降级、设备字体差异 |

[统计夹具](../test/support/leaf_stats_fixture.dart)使用 `LEAF_STATS_CAPTURE_DIR` 指定 PNG 输出目录，默认不输出；`LEAF_STATS_SCREENSHOT_FONT` 指定截图字体文件。`EpubArchiveTest` 枚举[语料目录](../fixtures/)内全部 EPUB，至少需要四本。异常样本由[合成夹具](../test/support/epub_fixture.dart)构造；[TXT](../fixtures/sample.txt)与[PDF](../fixtures/sample.pdf)用于手动导入。

## 工程辅助工具

**适用场景**：检查模块依赖或审计导出状态。

**前置条件**：Python 3；审计使用含完整 `events` 数组的导出 JSON 副本。

**执行步骤**：按任务选择一条命令。

```powershell
python tools/dependency_graph.py --output build/dependency-graph
python tools/book_data_audit/audit_book_state.py (Read-Host '导出 JSON 副本路径')
```

**完成判据**：依赖图生成 JSON、HTML 和 SVG；状态审计核对 `findings`、`duration_rows_included` 和 `recorded_duration_ms`。审计结果仅覆盖导出副本，不能证明活动 SQLite 历史库完整。
