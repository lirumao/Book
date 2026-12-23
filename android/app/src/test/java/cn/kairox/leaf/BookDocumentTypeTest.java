package cn.kairox.leaf;

import static org.junit.Assert.*;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.zip.*;
import org.junit.Test;

public class BookDocumentTypeTest {
  private static byte[] ocfsZip(String firstName, String content) throws IOException {
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    byte[] data = content.getBytes(StandardCharsets.UTF_8);
    try (ZipOutputStream zip = new ZipOutputStream(out)) {
      ZipEntry entry = new ZipEntry(firstName);
      entry.setMethod(ZipEntry.STORED);
      entry.setSize(data.length);
      entry.setCompressedSize(data.length);
      CRC32 crc = new CRC32();
      crc.update(data);
      entry.setCrc(crc.getValue());
      zip.putNextEntry(entry);
      zip.write(data);
      zip.closeEntry();
    }
    return out.toByteArray();
  }

  private static String sniff(byte[] bytes) throws IOException {
    return BookDocumentType.sniff(new BufferedInputStream(new ByteArrayInputStream(bytes)));
  }

  @Test
  public void detectsExtensionsAndMimeTypesCaseInsensitively() {
    assertEquals("epub", BookDocumentType.extension("Book.EPUB"));
    assertEquals("pdf", BookDocumentType.extension("a.b.PdF"));
    assertEquals("txt", BookDocumentType.extension("book.txt"));
    assertTrue(BookDocumentType.isBook("epub"));
    assertTrue(BookDocumentType.isBook("pdf"));
    assertTrue(BookDocumentType.isBook("txt"));
    assertFalse(BookDocumentType.isBook("leaf"));
    assertEquals("", BookDocumentType.extension(null));
    assertEquals("epub", BookDocumentType.mime(" Application/EPUB+ZIP ; charset=x"));
    assertEquals("epub", BookDocumentType.mime("application/x-epub"));
    assertEquals("pdf", BookDocumentType.mime("application/x-pdf"));
    assertEquals("txt", BookDocumentType.mime("text/plain; charset=utf-8"));
    assertEquals("", BookDocumentType.mime("application/octet-stream"));
    assertEquals("", BookDocumentType.mime(null));
  }

  @Test
  public void sniffsPdfAndOnlyValidEpubOcfContainer() throws Exception {
    assertEquals("pdf", sniff("%PDF-1.7 body".getBytes(StandardCharsets.US_ASCII)));
    byte[] prefix = new byte[200];
    byte[] pdf = "%PDF-1.4".getBytes(StandardCharsets.US_ASCII);
    System.arraycopy(pdf, 0, prefix, 200 - pdf.length, pdf.length);
    assertEquals("pdf", sniff(prefix));
    byte[] tooDeep = new byte[1100];
    System.arraycopy(pdf, 0, tooDeep, 1040, pdf.length);
    assertEquals("", sniff(tooDeep));

    byte[] epub = ocfsZip("mimetype", "application/epub+zip");
    assertEquals("epub", sniff(epub));
    assertEquals("", sniff(ocfsZip("other.txt", "application/epub+zip")));
    assertEquals("", sniff(ocfsZip("mimetype", "application/zip")));
    assertEquals("", sniff("plain text".getBytes(StandardCharsets.UTF_8)));
    assertEquals("", sniff(new byte[0]));
  }
}
