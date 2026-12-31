# 正式发布

[Release](../.github/workflows/release.yml) 在推送到 `main` 时自动运行，版本、标签和 GitHub Release 均由 semantic-release 创建。

## 提交约定

仓库使用 [semantic-release](../.releaserc.json) 解析 Conventional Commits。`fix` 生成 patch 版本，`feat` 生成 minor 版本，包含 `BREAKING CHANGE` 的提交生成 major 版本；没有触发发布的提交不会创建新版本。当前最新版本 `v0.1.77+82` 作为 `0.1.77` 基线，后续版本从更高版本继续。

## Environment Secrets

在 GitHub 仓库的 `release` Environment 中配置以下四个 Secrets，仅构建任务通过 `environment: release` 读取：

- `RELEASE_KEYSTORE_BASE64`：正式签名 keystore 的 Base64 内容。
- `RELEASE_STORE_PASSWORD`：keystore 密码。
- `RELEASE_KEY_ALIAS`：签名密钥别名。
- `RELEASE_KEY_PASSWORD`：签名密钥密码。

## 自动发布流程

1. 合并或推送符合 Conventional Commits 的提交到 `main`，触发 [Release](../.github/workflows/release.yml) 的 `release` job。
2. `release` job 运行 semantic-release，按提交决定下一个 semver，创建新标签和 GitHub Release，并输出新版本、标签及是否发布。该 job 不读取签名 Secrets。
3. 仅在 semantic-release 产生新 Release 时，`build` job 才运行。它检出该标签，解码 keystore 到 `$RUNNER_TEMP` 并写入 `android/key.properties`，执行 `flutter build apk --release --no-pub --target-platform android-arm64`，`versionName` 使用 semantic-release 输出的新版本，`versionCode` 使用 `${{ github.run_number }}`。
4. 构建成功后，`build` job 使用 `gh release upload` 将 `build/app/outputs/flutter-apk/app-release.apk` 上传到 semantic-release 已创建的 GitHub Release。正式分发以该 Release 附件为准。
