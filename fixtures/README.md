真实语料来自 Project Gutenberg，保留原文件和内附声明。重取命令如下。

    for id in 148 23950 24264 2701; do curl -fL https://www.gutenberg.org/cache/epub/$id/pg$id-images-3.epub -o $id.epub; done

`EpubArchiveTest` 动态枚举本目录下的全部 EPUB，要求至少四本。合成 EPUB 见 `test/support/epub_fixture.dart`。`sample.txt` 和 `sample.pdf` 是自制导入样本，可用于手动检查。以上文件仅供测试，不打入应用。
