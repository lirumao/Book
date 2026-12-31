# 正式发布

推送到 `main` 后，[Release](../.github/workflows/release.yml) 自动完成版本计算、打标签、创建 GitHub Release 并上传正式 APK。版本号只由提交历史和标签决定，不写进文档或源码。

## 提交约定

按 [semantic-release](../.releaserc.json) 的 Conventional Commits 规则提交：`fix` 升 patch，`feat` 升 minor，`BREAKING CHANGE` 升 major。无发布类型的提交不产生新版本。

## 签名配置

在 GitHub 仓库的 `release` Environment 中配置：

- `RELEASE_KEYSTORE_BASE64`
- `RELEASE_STORE_PASSWORD`
- `RELEASE_KEY_ALIAS`
- `RELEASE_KEY_PASSWORD`

只有 `build` job 通过 `environment: release` 读取这些 Secrets。

## 发布流程

1. `release` job 运行 semantic-release，生成新版本和标签，创建 GitHub Release，并输出是否发布、版本号和标签。
2. 有新 Release 时，`build` job 检出对应标签，写入 `android/key.properties`，以该版本为 `versionName`、`${{ github.run_number }}` 为 `versionCode` 构建 release APK。
3. 构建成功后用 `gh release upload` 把 `app-release.apk` 附加到该 Release，正式分发以附件为准。
