# 正式发布

## 适用场景

按 [Agent 授权边界](../AGENTS.md)发布正式 ARM64 APK。正式构建、签名、打标和创建 Release 仅由[发布工作流](../.github/workflows/release.yml)执行。

## 前置条件

- 从仓库根目录使用 PowerShell 7、Git 和已登录的 GitHub CLI。执行 `gh auth status` 和 `gh repo view --json nameWithOwner,defaultBranchRef`，核对目标仓库与默认分支。
- 仓库管理员须核对 Actions 权限、标签保护与 Release 不可变设置，并按工作流“写入临时签名配置”步骤配置四个非空单行 Secrets。密钥库采用 Base64，口令和别名须能按 Java Properties 原样读回。
- 管理员另行核对正式证书与历史发布证书的指纹及覆盖升级能力。工作流的主体名称检查不能证明使用了同一把密钥。

## 执行步骤

1. 获取远端状态，检查当前分支、工作区和提交差异。

   ```powershell
   git fetch origin main
   git status --short --branch
   git rev-list --left-right --count HEAD...origin/main
   git log --oneline origin/main..HEAD
   ```

   仅在本地 `main` 继续。两个计数依次为本地、远端独有提交数。两边均非零、待推送历史含未授权提交或拉取失败时停止。仅远端领先时执行 `git pull --ff-only origin main`，工作区阻止快进时停止。其余情况直接按[协作规则](../AGENTS.md)处理待提交改动。

2. 用户指定级别时直接使用。未指定时，AI 根据以下提交选择 `bump`：不兼容变更用 `major`，兼容功能新增用 `minor`，其余用 `patch`。手动触发器的默认值见[工作流输入](../.github/workflows/release.yml)。

   ```powershell
   $last = gh release list --exclude-drafts --limit 1 --json tagName --jq '.[0].tagName // empty'
   if ($LASTEXITCODE) { throw '无法获取发布记录' }
   if ($last) { git log --oneline "$last..HEAD" } else { git log --oneline }
   ```

3. 推送后查询目标 SHA 的 CI。未成功时报告运行状态并停止本次触发；已推送且无需新提交时可直接重新查询。

   ```powershell
   git push origin main
   if ($LASTEXITCODE) { throw '推送失败' }
   $sha = git rev-parse HEAD
   gh run list --workflow ci.yml --branch main --event push --commit $sha --json headSha,status,conclusion,url
   ```

4. 仅当存在该 SHA 的已完成成功记录时，按选定级别触发。工作流启动时复核远端 `main` 和推送检查，构建、打标与发布说明均绑定该次运行的提交。

   ```powershell
   $bump = 'patch'  # 执行前填入第 2 步选定的级别
   gh workflow run release.yml --ref main -f "bump=$bump"
   if ($LASTEXITCODE) { throw '触发失败' }
   gh run list --workflow release.yml --branch main --commit $sha --json databaseId,createdAt,status,conclusion,url
   ```

5. 从触发结果或列表定位本次运行，核对时间、提交和运行 ID。用 `gh run view` 查看结果。若远端在触发前更新，核对实际运行 SHA，出现非预期提交时停止后续操作并报告。失败时检查日志与已创建的远端记录，修复后重新执行流程。工作流将已有标签计入版本基准；以 `v` 开头但格式非法的记录会阻断发布。

## 完成判据

运行成功且清理步骤通过后，用本次摘要的标签核验远端目标、发布说明和附件：

```powershell
$tag = Read-Host '本次发布标签'
git ls-remote --refs origin "refs/tags/$tag"
gh release view $tag --json tagName,url,assets,body
gh release download $tag --pattern '*.apk' --dir "build/$tag"
Get-FileHash "build/$tag/*.apk" -Algorithm SHA256
```

标签与发布说明的源码提交均等于运行 SHA，唯一 APK 的哈希与摘要及发布说明一致。交付版本、Release 链接、APK 链接和哈希。失败时报告失败步骤、原因与已完成的远端操作。
