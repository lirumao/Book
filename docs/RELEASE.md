# Book 正式交付与发布

仅在用户明确要求打包 APK、发版或全量交付时使用本流程。

## 1. 确认交付范围

| 用户要求 | 验证通过后的操作 |
|---|---|
| 全量验证 | 报告验证结果，到此结束 |
| 本地 APK 或包含 APK 的全量交付 | 用 `tools/build_apk.py` 在本机递增版本、构建并归档，保留在本地 |
| 明确发布到 GitHub | 用 `tools/publish.py` 完成提交、版本递增、构建与 GitHub Release 发布 |

全量交付按用户指定的产物执行。要求优化版或安装包只授权相应的本地交付。
向仓库 `lirumao/Book` 推送、发布或执行 `tools/publish.py` 均须在用户明确授权后进行，本地打包与 GitHub 发布两个入口只选一个。

## 2. 检查源码与版本

1. 运行 `git status` 并核对暂存区和工作区差异。只纳入本次交付的改动。发布时若混有无关改动，暂停并确认范围。
2. 对照当前源码、Git 记录与仓库外的归档目录 `../Book-archive/`（存放历史 APK 与审计材料，不进入 Git 仓库），确认已交付的最高版本与构建号。
3. 检查目标 APK 和清单路径。发布到 GitHub 时再核对本地及远端标签和同名 Release。遇到冲突，停止并报告，保留已有记录。

`pubspec.yaml` 的 `version:` 是唯一版本来源。由 `tools/release.py` 及构建、发布脚本管理版本递增、命名、锁、摘要与归档校验。

| 字段 | 递增时机 |
|---|---|
| MAJOR | 不兼容变更 |
| MINOR | 向后兼容的功能新增 |
| PATCH | 向后兼容的修复或优化，默认采用此级别 |
| BUILD | Android 的 `versionCode`，每次新交付严格递增 |

- 版本格式为 `MAJOR.MINOR.PATCH+BUILD`。新交付同时递增语义版本和 BUILD。
- 回退源码后重新交付，两个值仍须高于已交付记录。历史备份只用于恢复源码。
- 同一版本的多个 ABI 可共用版本号和 BUILD。内部调试、测试和未交付的失败重试无需强制递增。
- 核对 Android `versionName`、`versionCode`、应用内版本与 APK 文件名，确保都与版本声明一致。
- APK 命名为 `Book-<MAJOR.MINOR.PATCH>+<BUILD>-<abi>.apk`。

## 3. 正式验证

在项目根目录运行 `python tools/quality.py check`，覆盖工程契约、工具自测、Android JVM 单元测试、依赖与静态分析及全量 Flutter 测试。验证失败时暂停正式交付。

## 4. 构建或发布

按需使用 `python tools/build_apk.py --dry-run` 预演检查与版本计划。实际交付只选以下一个入口。

**仅本地构建与归档**

```powershell
python tools/build_apk.py
```

**明确授权发布到 GitHub**

```powershell
python tools/publish.py -m "<提交信息>"
```

正式签名只在本机使用。签名缺失时终止构建，保留错误信息，不回退到 debug 证书。
CI（`.github/workflows/ci.yml`）使用临时证书验证可构建性，产物仅供验证，不分发、不创建 Release。

## 5. 核验与交接

核对归档 APK 与对应的 `.manifest.json`，确认文件 SHA-256、签名证书摘要和源码提交一致。
只交付构建成功且校验通过的 APK。保留已有 APK、清单、标签和 Release。

交接时列出版本号与 BUILD、APK 路径、验证结果，以及清单中的 SHA-256、证书摘要和源码提交。
已发布到 GitHub 时附上 Release 链接。
