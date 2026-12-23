# 正式发布

按 [Agent 授权边界](../AGENTS.md)发布已确认的 `main` 提交。[Release](../.github/workflows/release.yml) 手动触发，自动计算版本、构建、签名并核验附件。无需提交版本号或手动推标签。

## 首次切换

1. 先确认远端已使用新版 CI 和 Release，`main` 的 `Book CI` 完整通过。仓库默认 Actions 权限保持只读，无需允许机器人批准 PR。
2. 维护者创建 `production` 环境，只允许 `main` 分支部署，不允许标签。用原始备份将原四个仓库签名 Secret 的 `RELEASE_` 前缀换为 `PROD_`，在环境中重新录入。确认备份可用并停用旧流程后移除仓库级原项。不要将密钥交给 Agent。
3. 用可信历史 APK 核实工作流中的证书 SHA-256。保护 main 和版本标签，允许发布任务新建标签，禁止移动和删除。独立确认后再启用不可变发布。

## 发布一次

在仓库根目录通过 PowerShell 读取目标，确认与批准的提交一致后再触发：

```powershell
$sha = gh api repos/lirumao/Book/commits/main --jq .sha
if ($LASTEXITCODE -or $sha -notmatch '^[0-9a-f]{40}$') { throw '无法确认 main' }
gh run list --workflow ci.yml --event push --branch main --commit $sha --limit 1
```

```powershell
$bump = 'patch' # 按授权选择 patch、minor 或 major
gh workflow run release.yml --ref main -f "expected_sha=$sha" -f "bump=$bump"
if ($LASTEXITCODE) { throw '触发失败，先核对远端状态' }
gh run list --workflow release.yml --commit $sha --limit 3
```

核对本次运行 ID、目标 SHA 和摘要中的发布链接及 APK SHA-256。正式分发以 Release 为准；公开仓库的运行产物可被有读取权限的登录用户下载，中间包只保留一天。

## 失败恢复

- 未生成标签：检查首个失败步骤。已签名或结果不明时先核对运行和附件，禁止直接重跑整个发布。
- 已有标签或草稿：保留现场。确认提交、原始 APK 和摘要后另行授权恢复；无法确认时保留已占用版本，修复后发布新版本。
- 已公开：重新核对标签、APK 和清单。仅摘要失败时无需重发；内容异常时停止分发并人工裁决，禁止覆盖或复用版本。
