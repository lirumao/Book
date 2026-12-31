# Book 协作规则

## 日常修改

- 先读仓库根目录的 [README](README.md)。
- 按下表读取相关文档，定位约束和实现，修改对应真源。
- 提交前核对 `git diff` 与 `git diff --cached`，按独立改动单元提交。

| 涉及内容 | 先读 |
|---|---|
| 模块边界、存储归属、安全 | [架构](docs/ARCHITECTURE.md) |
| 接口、数据格式、迁移、原生桥接 | [接口契约](docs/API.md) |
| 界面、主题、交互 | [设计系统](docs/DESIGN_SYSTEM.md) |
| 依赖、字体、语料、图标 | [来源与许可](docs/LICENSES.md) |
| 正式发布 | [发布流程](docs/RELEASE.md) |

## 授权与提交边界

- 开发新功能或新 UI 时使用独立分支；并行开发时使用独立 Worktree。
- 正式发布的授权仅覆盖[发布流程](docs/RELEASE.md)中已确认的 main 提交；出现变化或异常时停止，并报告实际远端状态。
