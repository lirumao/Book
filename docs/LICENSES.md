# 来源与许可证

Flutter、Dart 与其引擎使用各自随附授权，声明见 `docs/third-party/Flutter-LICENSE`、`docs/third-party/NOTICES.Z`，引擎元数据见 `docs/third-party/engine.pom`。Cupertino Icons 1.0.8 使用 MIT。Dart 包及传递依赖版本见 `pubspec.lock`；`liquid_glass_renderer` 与参考实现的许可证文本位于 `docs/third-party/`。Android SDK 使用平台 API；AndroidX、Kotlin 标准库及其他传递依赖按其随附许可证（通常为 Apache-2.0）分发，发布前应核对二进制内 NOTICE 与传递依赖声明。

交互音效配方与离线合成方法移植自 Cuelume 0.2.10（Copyright (c) 2026 Daniel Belyi，MIT License，https://github.com/danielwh2/cuelume），许可证全文见 `docs/third-party/Cuelume-LICENSE.txt`。应用不打包音频文件，音效在设备本机合成并通过 Android AudioTrack 播放，不引入额外依赖。

交互触觉直接集成上游 Flutter 插件：`haptic_feedback` 1.0.0（Copyright (c) 2023 Joachim Nohl，BSD-3-Clause，https://github.com/nohli/haptic_feedback）用于语义触觉，`vibration` 3.3.0（Copyright (c) 2018 Benjamin Dean 及 device_info_plus 适配部分，BSD-2-Clause/BSD-3-Clause，https://github.com/benjamindean/flutter_vibration）用于设备能力检测、取消、回退预设与振幅控制；许可证全文分别见 `docs/third-party/haptic_feedback-1.0.0-LICENSE.txt`、`docs/third-party/vibration-3.3.0-LICENSE.txt`，传递依赖 `vibration_platform_interface` 0.2.0 与 `plugin_platform_interface` 2.1.8 许可证文本位于同目录。本应用不复制、修改或重写上游震动波形与预设。

默认封面为 `assets/0.webp` 至 `41.webp`，均为项目作者使用 AI 生成的自有资产；文字由运行时排版添加，原始画稿不随应用分发。启动图标为自绘矢量，可编辑源文件为 `tools/book-icon/book-mark.svg`。

公开版默认内置开源字体思源黑体 / Noto Sans SC（`typefaces/NotoSansSC-Regular.otf`），取自官方仓库 `https://github.com/notofonts/noto-cjk`（路径 `Sans/SubsetOTF/SC/NotoSansSC-Regular.otf`，提交 `f8d157532fbfaeda587e826d4cd5b21a49186f7c`，SHA-256 `faa6c9df652116dde789d351359f3d7e5d2285a2b2a1f04a2d7244df706d5ea9`），详见[字体来源说明](../typefaces/NotoSansSC-SOURCE.txt)。该字体按 **SIL Open Font License 1.1（OFL-1.1）** 授权分发，单独许可证文件见 `docs/third-party/NotoSansSC-OFL-1.1.txt`，完整文本附于文末。应用不内置任何第三方专有字体；用户在设备端通过「字体管理」自行导入的本地 `.ttf`/`.otf` 字体仅保存在本机应用私有目录，不随源码或安装包分发。

四本 EPUB 原始文件来自 Project Gutenberg，文件内保留来源、使用条件和法律声明，详见 `fixtures/README.md`，仅供测试，不打入应用。开源阅读器与卷页工程仅用于研究，不随应用分发；上游自测日志不代表本产品通过等效测试。

## SIL Open Font License 1.1（Noto Sans SC / 思源黑体）

```text
This Font Software is licensed under the SIL Open Font License,
Version 1.1.

This license is copied below, and is also available with a FAQ at:
http://scripts.sil.org/OFL

-----------------------------------------------------------
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007
-----------------------------------------------------------

PREAMBLE
The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font
creation efforts of academic and linguistic communities, and to
provide a free and open framework in which fonts may be shared and
improved in partnership with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded,
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply to
any document created using the fonts or their derivatives.

DEFINITIONS
"Font Software" refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the
copyright statement(s).

"Original Version" refers to the collection of Font Software
components as distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to,
deleting, or substituting -- in part or in whole -- any of the
components of the Original Version, by changing formats or by porting
the Font Software to a new environment.

"Author" refers to any designer, engineer, programmer, technical
writer or other person who contributed to the Font Software.

PERMISSION & CONDITIONS
Permission is hereby granted, free of charge, to any person obtaining
a copy of the Font Software, to use, study, copy, merge, embed,
modify, redistribute, and sell modified and unmodified copies of the
Font Software, subject to the following conditions:

1) Neither the Font Software nor any of its individual components, in
Original or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
redistributed and/or sold with any software, provided that each copy
contains the above copyright notice and this license. These can be
included either as stand-alone text files, human-readable headers or
in the appropriate machine-readable metadata fields within text or
binary files as long as those fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font
Name(s) unless explicit written permission is granted by the
corresponding Copyright Holder. This restriction only applies to the
primary font name as presented to the users.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
Software shall not be used to promote, endorse or advertise any
Modified Version, except to acknowledge the contribution(s) of the
Copyright Holder(s) and the Author(s) or with their explicit written
permission.

5) The Font Software, modified or unmodified, in part or in whole,
must be distributed entirely under this license, and must not be
distributed under any other license. The requirement for fonts to
remain under this license does not apply to any document created using
the Font Software.

TERMINATION
This license becomes null and void if any of the above conditions are
not met.

DISCLAIMER
THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
OTHER DEALINGS IN THE FONT SOFTWARE.
```
