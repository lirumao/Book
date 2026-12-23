# 来源与许可证

本项目作者原创的代码与自有资产采用 [PolyForm Noncommercial License 1.0.0](../LICENSE)；第三方内容不适用该许可证，继续适用各自原许可证。

## 运行时与依赖

Flutter、Dart 与引擎声明见 [Flutter-LICENSE](third-party/Flutter-LICENSE)、[NOTICES.Z](third-party/NOTICES.Z)，引擎元数据见 [engine.pom](third-party/engine.pom)。Dart 依赖版本见[锁文件](../pubspec.lock)。Cupertino Icons 使用 MIT。[原生玻璃](../lib/book_native_glass.dart)使用 [liquid_glass_renderer](third-party/liquid_glass_renderer-0.1.1-dev17-LICENSE.txt)，组合方式改编自 [Souvik Biswas 的 MIT 示例](third-party/sbis04-liquid-glass-demo-LICENSE.txt)。

AndroidX、Kotlin 标准库及其他传递依赖按各自随附许可分发。

## 音效与触觉

交互音效配方与离线合成方法移植自 Cuelume 0.2.10（Copyright (c) 2026 Daniel Belyi，MIT），许可证见 [Cuelume-LICENSE.txt](third-party/Cuelume-LICENSE.txt)。应用不打包音频文件，音效在设备本机合成并通过 Android AudioTrack 播放。

交互触觉直接集成上游 Flutter 插件：`haptic_feedback` 1.0.0（Copyright (c) 2023 Joachim Nohl，BSD-3-Clause）用于语义触觉，许可证见 [haptic_feedback-1.0.0-LICENSE.txt](third-party/haptic_feedback-1.0.0-LICENSE.txt)；`vibration` 3.3.0（Copyright (c) 2018 Benjamin Dean 及 device_info_plus 适配部分，BSD-2-Clause/BSD-3-Clause）用于设备能力检测、取消、回退预设与振幅控制，许可证见 [vibration-3.3.0-LICENSE.txt](third-party/vibration-3.3.0-LICENSE.txt)。传递依赖 `vibration_platform_interface` 0.2.0 与 `plugin_platform_interface` 2.1.8 的许可证分别见 [vibration_platform_interface-0.2.0-LICENSE.txt](third-party/vibration_platform_interface-0.2.0-LICENSE.txt)、[plugin_platform_interface-2.1.8-LICENSE.txt](third-party/plugin_platform_interface-2.1.8-LICENSE.txt)。本应用不复制、修改或重写上游震动波形与预设。

## 封面、图标与字体

默认封面为 `assets/0.webp` 至 `assets/41.webp`，标注为项目作者使用 AI 生成的自有资产；文字由运行时排版添加，原始画稿不随应用分发。启动图标的正式源为 [book-icon.jpg](../tools/book-icon/book-icon.jpg)，由该文件生成各密度 Android 资源。

默认内置开源字体思源黑体 / Noto Sans SC（`typefaces/NotoSansSC-Regular.otf`）。字体来源、上游版本、校验值与许可信息以 [NotoSansSC-SOURCE.txt](../typefaces/NotoSansSC-SOURCE.txt) 为唯一真源；字体许可证原文见 [NotoSansSC-OFL-1.1.txt](third-party/NotoSansSC-OFL-1.1.txt)。应用不内置第三方专有字体；用户通过「字体管理」导入的本地 `.ttf`/`.otf` 字体仅保存在本机应用私有目录，不随源码或安装包分发。

## 来源核验

- **适用场景**：依赖或资产变更。
- **前置条件**：取得对应上游版本、授权记录及匹配的分发产物。
- **执行步骤**：人工比对字体、Cuelume 和测试语料的上游原件，核对封面、图标和自制样本的权属，再按依赖清单核对 APK 内 NOTICE、归档声明及传递依赖许可。
- **完成判据**：记录来源版本、权属证据和产物核对结果。缺少原件、授权依据或对应 APK 时将相关项标为待核。

## 测试语料来源与重取

EPUB 来自 Project Gutenberg，保留文件内附的使用条件与法律声明。[TXT](../fixtures/sample.txt) 和 [PDF](../fixtures/sample.pdf) 标注为自制样本。用途见[验证矩阵](TEST_FILES.md)。

### 适用场景

需要重新获取或核验 `fixtures/*.epub` 测试语料时。

### 前置条件

在仓库根目录使用 Bash 和 `curl`，可访问 Project Gutenberg。核验副本写入新的临时目录。

### 执行步骤

```bash
mkdir -p build
out=$(mktemp -d build/gutenberg.XXXXXX) || exit 1
for id in 148 23950 24264 2701; do
  curl -fL "https://www.gutenberg.org/cache/epub/$id/pg$id-images-3.epub" -o "$out/$id.epub" || exit 1
  sha256sum "$out/$id.epub" "fixtures/$id.epub"
done
```

### 完成判据

逐本比对摘要，记录差异，确认容器可读、内附声明完整且[打包清单](../pubspec.yaml)未包含测试语料。
