# Book

[![Release](https://img.shields.io/github/v/release/lirumao/Book?label=release&color=2451c6)](https://github.com/lirumao/Book/releases/latest)
[![CI](https://github.com/lirumao/Book/actions/workflows/ci.yml/badge.svg)](https://github.com/lirumao/Book/actions/workflows/ci.yml)
[![Website](https://img.shields.io/badge/website-GitHub%20Pages-2451c6)](https://lirumao.github.io/Book/)
[![Platform](https://img.shields.io/badge/Android-8.0%2B%20ARM64-3c3c43)](https://github.com/lirumao/Book/releases/latest)
[![License](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-64646a)](LICENSE)

Book 是 Android 本地阅读器，支持 EPUB、TXT 和 PDF。正式版面向 Android 8.0 及以上的 ARM64 设备，无网络权限，无需账号。

[产品官网](https://lirumao.github.io/Book/) · [下载正式版 APK](https://github.com/lirumao/Book/releases/latest) · [使用许可](LICENSE) · [第三方声明](docs/LICENSES.md)

<table>
  <tr>
    <td><img src="docs/screenshots/shelf.png" width="240" alt="书库与封面"></td>
    <td><img src="docs/screenshots/reader.png" width="240" alt="正文、书签与高亮"></td>
    <td><img src="docs/screenshots/stats.png" width="240" alt="阅读统计与目标"></td>
  </tr>
</table>

## 导入与阅读

- **适用场景**：在本机阅读已有文件。
- **前置条件**：安装 APK，准备可读的本地书籍文件。
- **执行步骤**：从书库导入，或通过系统打开、分享给 Book。在书库点选封面进入阅读，按需调整字体、纸张、翻页模式、音效和震动。
- **完成判据**：正文可读；退出并重新打开同一本书，可继续阅读。

## 换机与备份

- **适用场景**：迁移书库、阅读进度、统计、书签和批注。
- **前置条件**：准备可写入的保存位置；目标设备已有数据时先单独备份。
- **执行步骤**：在原设备导出完整 `.leaf` 备份，将文件复制到目标设备，在 Book 内选择恢复，核对替换提示后确认。
- **完成判据**：目标书库可打开原书，抽查进度、批注和统计后再清理原设备数据。

## 开发

提交遵循 [Conventional Commits](https://www.conventionalcommits.org/)，推送到 `main` 后由 semantic-release 自动发布。

[协作规则](AGENTS.md) · [架构](docs/ARCHITECTURE.md) · [接口契约](docs/API.md) · [设计系统](docs/DESIGN_SYSTEM.md) · [验证矩阵](docs/TEST_FILES.md) · [发布流程](docs/RELEASE.md)
