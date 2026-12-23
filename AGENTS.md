# Book 开发指引

Book 是面向 Android ARM64（最低 Android 8.0，仅支持 Android）的离线阅读器，包名为 `cn.kairox.leaf.epub`。
技术栈为 Flutter / Dart 与 Android 原生桥接（Java / Kotlin），工具链与依赖版本以工程配置和锁文件为准。
图书与阅读数据仅保存在本机；应用运行时仅处理静态文本，不执行脚本、不访问网络、不加载外部文件链接。

## 验证分级

先看改动影响，再选对应的验证范围。表中各行独立使用。
日常任务完成对应检查后即可结束。只有用户明确要求正式交付时才进入最后一行。

| 场景 | 验证范围 | 完成条件 |
|---|---|---|
| 纯文档 | 核对改动段落、命令和相对链接 | 内容与引用一致 |
| 局部小改动，包括文案、样式、小 UI、单模块小功能 | 对改动文件执行 `flutter analyze --no-pub <改动文件>`，或运行对应单测 | 相关检查通过 |
| 跨模块、数据读写、备份、迁移、原生桥接 | 运行 `python tools/quality.py incremental` 和相关单测。涉及 Android 原生实现或通道时加跑 `python tools/quality.py android-jvm` | 受影响的逻辑和接口验证通过 |
| 明确要求打包 APK、发版或全量交付 | 运行 `python tools/quality.py check`，再按授权使用云端标签发布或应急本地脚本 | 全量验证通过，按要求核验交付物 |

按实际行为判断影响范围。单个文件也可能改变数据格式或通道契约。
日常任务默认跳过全量检查、APK 构建和设备启动。

### 日常命令速查

首次准备依赖时，若本地缓存齐全，可运行 `flutter pub get --offline`。

```bash
flutter analyze --no-pub <改动文件>       # 局部静态检查
flutter test --no-pub <测试文件>          # 指定单测
python tools/quality.py incremental      # 跨模块、数据读写或原生桥接
python tools/quality.py android-jvm      # 涉及 Android 原生实现或通道
python tools/quality.py contracts        # 工程契约变更或排查
```

## 任务路由

从改动位置开始，只查阅与当前任务相关的资料。

| 任务 | 优先查看 |
|---|---|
| 目录结构、模块拆分、阅读引擎、性能 | [架构说明](docs/ARCHITECTURE.md) |
| UI、主题、组件、动效 | [设计系统](docs/DESIGN_SYSTEM.md)、`lib/design_tokens.dart` |
| 数据流、模块接口、原生桥接 | [接口说明](docs/API.md)、调用端与实现端 |
| 测试与工具 | [测试登记](docs/TEST_FILES.md)、`tools/quality.py` |
| 版本、签名、打包与发布 | [发布流程](docs/RELEASE.md) |
| 字体、语料与第三方资产 | [许可证](docs/LICENSES.md)、`fixtures/README.md`、`typefaces/NotoSansSC-SOURCE.txt` |

模块边界、迁移策略、运行时安全和阅读体验约束以 [架构说明](docs/ARCHITECTURE.md) 为准。

## 日常改动

- 优先复用已有实现，将改动限制在当前需求涉及的代码和资源内。
- 修改行为时，用最贴近该行为的测试验证结果。
- 修复缺陷时，尽量先复现，再用同一场景检查修复结果。
- 增删或合并测试文件时，同步更新测试登记。
- 更换依赖或资产时，核对兼容性、许可证和来源声明。

### 按需检查

任务开始时直接定位相关代码。仅在修改工程契约或需要排查契约问题时运行
`python tools/quality.py contracts`。

修改自动化工具时，运行 `tools/tests/test_engineering.py` 中相关用例。
调整发布逻辑时，用回归测试或脚本预演验证受影响的步骤。

### 分级示例

- 调整书架标题间距，分析改动的 Dart 文件即可。
- 修改单个组件的点击行为，运行对应的组件测试。
- 修改备份恢复逻辑，运行增量检查和恢复相关测试。
- 修改历史记录通道，运行增量检查、相关 Dart 测试和 Android JVM 测试。

## 数据与接口

- 保护阅读进度、统计、批注、书签、收藏和 `.leaf` 备份的完整性。
- 修改导入或恢复逻辑时，保留路径校验和导入限制，覆盖重复导入、失败回滚与恢复。
- 修改迁移逻辑时，用旧版数据验证升级结果和失败后的可恢复性。
- 变更 `MethodChannel('leaf')` 或 `leaf/history.v1` 时，同步更新 Dart 与 Android 两端。
- 核对方法名、参数、返回值和错误处理。Flutter 模拟通道测试只覆盖调用端。

## 隐私、签名与提交

- 保持包名和发布签名稳定，使用测试样本验证读写，保护用户图书和阅读记录。
- `android/key.properties`、`android/*.keystore` 和归档密钥仅留在本机；正式签名材料仅通过仓库 Secrets 提供给受信任的标签发布工作流，不写入仓库、日志、命令输出或交付物。
- 提交、日志、命令和交付物中排除密钥与口令。云端临时签名文件必须在任务结束时清理。
- 保留用户已有修改和 Git 历史。提交前核对差异，只暂存本次相关改动。
- 临时截图、日志和生成物放在已忽略的 `build/` 下；历史 APK 与审计材料归档在仓库外 `../Book-archive/`。

## 结果说明

简述改动和实际执行的检查。相关检查失败或未运行时，说明原因和影响范围。
验证范围以所选层级为准，日常任务无需逐项列出范围外的发布步骤。

## 交付边界

日常改动只做本地验证与提交。

默认正式发布由云端完成：获明确授权后，本地运行轻量脚本 `python tools/tag_release.py --bump patch`（可选 `--bump minor|major`、`--dry-run`）递增版本、提交、创建标签并原子推送 `main` 与标签；`.github/workflows/release.yml` 随后在云端执行完整质量门禁、正式签名 ARM64 构建、验签并创建 GitHub Release。标签不可复用或移动，失败后必须修复并升新版本重发。

本地 `tools/build_apk.py` 与 `tools/publish.py` 保留为应急手动通道，现有脚本与测试不删除；日常发版禁止绕过云端标签流程使用它们，仅在云端不可用且获明确授权时启用。打包或发版的完整规则见 [docs/RELEASE.md](docs/RELEASE.md)。
