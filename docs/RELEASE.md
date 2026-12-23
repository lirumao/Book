# Book 正式交付与发布

默认发布流程由版本标签触发 GitHub Actions 云端完成：

1. 本地写代码、验证并提交到 `main`。
2. 本地运行轻量发版脚本，递增 `pubspec.yaml` 版本与 BUILD，创建发布提交与不可变标签，原子推送 `main` 和标签。
3. `.github/workflows/release.yml` 在云端完成标签预检、完整质量门禁、正式签名 ARM64 构建、APK 验签、manifest 生成，并把 APK 与 manifest 上传到同名 GitHub Release。

打包或发版仅在用户明确要求时执行；推送 `main`、标签或创建 Release 均须获得授权。

## 1. 版本规则

`pubspec.yaml` 的 `version:` 是唯一版本来源。本地脚本与云端工作流共同遵守：

| 字段 | 递增时机 |
|---|---|
| MAJOR | 不兼容变更 |
| MINOR | 向后兼容的功能新增 |
| PATCH | 向后兼容的修复或优化，默认采用此级别 |
| BUILD | Android 的 `versionCode`，每次新交付严格递增 |

- 版本格式为 `MAJOR.MINOR.PATCH+BUILD`，标签为 `v<MAJOR.MINOR.PATCH+BUILD>`，例如 `v0.1.75+80`。
- 新交付同时递增语义版本和 BUILD；回退源码后重新交付仍须高于已交付记录。
- APK 命名为 `Book-<MAJOR.MINOR.PATCH>+<BUILD>-<abi>.apk`，默认只发布 ARM64 单 APK。
- 核对 Android `versionName`、`versionCode`、应用内版本与 APK 文件名，确保都与版本声明一致。

## 2. 本地轻量发版

在干净且与 `origin/main` 同步的 `main` 上执行：

```powershell
python tools/tag_release.py --bump patch --dry-run
python tools/tag_release.py --bump patch
```

`--bump` 可选 `patch`（默认）、`minor`、`major`。脚本只负责：

- 校验当前分支、工作区、远端同步状态以及目标标签在本地和远端均不存在；
- 递增 `pubspec.yaml` 版本与 BUILD，创建 `chore(release): 发布 <版本>` 提交；
- 创建标签 `v<版本>`，用 `git push --atomic` 同时推送 `main` 与标签，绝不强推或移动已有标签。

本地脚本不重复执行完整门禁；完整门禁、正式签名与 Release 由云端标签流程负责。

## 3. 云端发布工作流

`.github/workflows/release.yml` 仅由 `v*` 标签推送触发，PR 与 fork 不触发也不会接触 Secrets。工作流分为三个任务：

1. **标签预检**：标签必须严格匹配 `v<MAJOR.MINOR.PATCH+BUILD>` 并与 `pubspec.yaml` 版本一致；提交必须在 `main` 历史中且工作区干净；同名 GitHub Release 必须不存在。
2. **完整质量门禁**：使用与 `ci.yml` 相同的入口 `python tools/quality.py check --online`，覆盖工程契约、自动化工具自测、依赖获取、Android JVM 单元测试、`flutter analyze` 与全量 Flutter 测试。门禁任务不接触正式签名 Secrets，只用临时证书满足契约中的签名资产预检。
3. **正式签名构建与发布**：仅在构建任务中从仓库 Secrets 还原正式签名材料，执行 `python tools/release.py release --no-bump --skip-quality --online --abi arm64`，校验包名 `cn.kairox.leaf.epub`、`versionName`、`versionCode`、`arm64-v8a` 架构和证书 SHA-256（必须等于 `tools/release.py` 的 `EXPECTED_CERT_SHA256`），生成与现有 `publish.py` 格式一致的 manifest 和 Release 说明，再把 APK 与 `.manifest.json` 上传到同名 Release。任务结束（含失败）时清理写入 `android/` 的临时签名文件。

工具链版本与 `ci.yml` 一致：Java 21、Flutter 3.47.7、Python 3.13，以及工程所需的 Android SDK/build-tools/NDK。云端归档目录通过 `BOOK_ARCHIVE` 指向 Runner 临时目录，不依赖仓库外的本地 `../Book-archive/`。

仓库 Secrets 仅保存四个发布签名项，值来自本机正式签名材料，禁止写入仓库、日志、命令输出或交付物：

- `RELEASE_KEYSTORE_BASE64`：正式 keystore 的 Base64 内容
- `RELEASE_STORE_PASSWORD`
- `RELEASE_KEY_ALIAS`
- `RELEASE_KEY_PASSWORD`

本地 `android/key.properties` 与 `android/*.keystore` 继续只留在本机并被 `.gitignore` 忽略。

### 失败处理

标签一旦推送即视为不可变：

- 禁止复用、移动、删除后重推或强推已有标签；
- 禁止删除、覆盖已有标签、Release 或 APK 附件；
- 门禁、构建或上传失败时保留现场，修复后必须递增新的 PATCH/MINOR/MAJOR 与 BUILD，重新创建并推送新标签；
- 并发控制按版本标签串行执行且不取消正在进行的正式发布任务。

## 4. 本地验证

本地门禁默认保持离线行为：

```powershell
python tools/quality.py check
```

`--online` 仅用于全新云端 Runner 在线拉取 Flutter/Gradle 依赖；`ci.yml` 与 `release.yml` 共用同一套 `quality.py check` 入口，避免检查项漂移。验证失败时暂停正式交付。

## 5. 应急手动通道

`tools/build_apk.py` 与 `tools/publish.py` 保留为应急手动通道，现有脚本与测试不删除：

- `python tools/build_apk.py`：仅本地递增版本、构建并归档 APK；
- `python tools/publish.py -m "<提交信息>"`：应急在本机完成门禁、构建、推送与 GitHub Release 发布。

日常发版禁止绕过云端标签流程使用上述脚本；只有云端不可用时，经明确授权后才可启用应急通道。正式签名缺失或证书不匹配时必须失败，不得回退到 debug 证书。

CI（`.github/workflows/ci.yml`）在 `main` 推送或手动触发时运行同一套在线质量门禁，并用临时证书验证 Release 可构建性；其产物仅供验证、不可分发、不创建 Release。

## 6. 核验与交接

云端发布完成后核对：

- 标签、提交与 `pubspec.yaml` 版本严格一致；
- GitHub Release 标题、标签与版本一致，附件包含 ARM64 APK 与同名 `.manifest.json`；
- APK 与 manifest 的 SHA-256、大小、包名、版本、架构和证书摘要一致，证书摘要等于正式证书；
- 工作流日志未泄露签名口令或 keystore 内容，仓库未跟踪签名材料；
- 本地工作区干净且没有残留临时签名文件。

交接时列出版本号与 BUILD、标签、GitHub Actions 运行链接与 Release 链接，以及 manifest 中的 SHA-256、证书摘要和源码提交。
