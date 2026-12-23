package cn.kairox.leaf;

import static org.junit.Assert.*;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import java.util.zip.*;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

public class EpubArchiveTest {
  @Rule public TemporaryFolder temp = new TemporaryFolder();

  private static byte[] utf8(String text) {
    return text.getBytes(StandardCharsets.UTF_8);
  }

  private static void add(ZipOutputStream zip, String name, byte[] data) throws IOException {
    zip.putNextEntry(new ZipEntry(name));
    zip.write(data);
    zip.closeEntry();
  }

  private static File zipFile(File file, Map<String, byte[]> entries) throws IOException {
    try (ZipOutputStream zip = new ZipOutputStream(new FileOutputStream(file))) {
      for (Map.Entry<String, byte[]> e : entries.entrySet()) add(zip, e.getKey(), e.getValue());
    }
    return file;
  }

  private static final String CONTAINER =
      "<?xml version=\"1.0\"?><container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">"
          + "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/>"
          + "</rootfiles></container>";

  private static Map<String, byte[]> epub() {
    Map<String, byte[]> entries = new LinkedHashMap<>();
    entries.put("mimetype", utf8("application/epub+zip"));
    entries.put("META-INF/container.xml", utf8(CONTAINER));
    entries.put(
        "OEBPS/content.opf",
        utf8(
            "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">"
                + "<metadata/><manifest>"
                + "<item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>"
                + "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>"
                + "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>"
                + "</manifest><spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>"));
    entries.put("OEBPS/style.css", utf8("p { color: #222; }"));
    entries.put(
        "OEBPS/ch1.xhtml",
        utf8("<html><head><link rel=\"stylesheet\" href=\"style.css\"/></head><body><p>第一章</p></body></html>"));
    entries.put(
        "OEBPS/ch2.xhtml",
        utf8("<html><body><p>第二章</p><a href=\"ch1.xhtml\">回看</a></body></html>"));
    return entries;
  }

  @Test
  public void stageExtractsVerifiedTextAndReusesContentAddress() throws Exception {
    File originals = temp.newFolder("originals");
    File archiveFile = zipFile(temp.newFile("book.epub"), epub());
    byte[] bytes = Files.readAllBytes(archiveFile.toPath());

    EpubArchive.Import first =
        EpubArchive.stage(new ByteArrayInputStream(bytes), originals);
    assertTrue(first.id.matches("[0-9a-f]{64}"));
    assertTrue(first.created);
    assertEquals(1, originals.listFiles().length);
    File stored = new File(originals, first.id);
    assertTrue(stored.isFile());

    EpubArchive.Import second =
        EpubArchive.stage(new ByteArrayInputStream(bytes), originals);
    assertEquals(first.id, second.id);
    assertFalse(second.created);
    assertEquals(1, originals.listFiles().length);

    try (EpubArchive archive = EpubArchive.open(stored)) {
      archive.checkContainer();
      assertArrayEquals(utf8("p { color: #222; }"), archive.resource("OEBPS/style.css"));
      assertNull(archive.resource("OEBPS/missing.css"));
      try {
        archive.resource("../escape");
        fail("path traversal must be rejected");
      } catch (IOException expected) {
        assertTrue(expected.getMessage().contains("路径异常"));
      }

      File full = temp.newFolder("full");
      Map<String, Integer> files = archive.textFiles(full);
      assertTrue(files.containsKey("META-INF/container.xml"));
      assertTrue(files.containsKey("OEBPS/content.opf"));
      assertTrue(files.containsKey("OEBPS/ch1.xhtml"));
      assertTrue(files.containsKey("OEBPS/ch2.xhtml"));
      assertTrue(files.containsKey("OEBPS/style.css"));
      String chapter =
          new String(
              Files.readAllBytes(new File(full, files.get("OEBPS/ch2.xhtml").toString()).toPath()),
              StandardCharsets.UTF_8);
      assertTrue(chapter.contains("第二章"));

      Map<String, Integer> firstOnly = archive.textFiles(temp.newFolder("first"), true);
      assertTrue(firstOnly.containsKey("OEBPS/ch1.xhtml"));
      assertFalse(firstOnly.containsKey("OEBPS/ch2.xhtml"));

      Map<String, Integer> target = archive.textFiles(temp.newFolder("target"), false, "OEBPS/ch2.xhtml", null);
      assertTrue(target.containsKey("OEBPS/ch2.xhtml"));
      assertFalse(target.containsKey("OEBPS/ch1.xhtml"));
      try {
        archive.textFiles(temp.newFolder("bad-target"), false, "OEBPS/missing.xhtml", null);
        fail("missing target must fail");
      } catch (IOException expected) {
        assertTrue(expected.getMessage().contains("目标不在"));
      }
    }
  }

  @Test
  public void stageRejectsEmptyCorruptAndMalformedArchivesWithoutResidue() throws Exception {
    File originals = temp.newFolder("rejected");
    for (byte[] bytes : new byte[][] {new byte[0], "not a zip".getBytes(StandardCharsets.UTF_8)}) {
      try {
        EpubArchive.stage(new ByteArrayInputStream(bytes), originals);
        fail("invalid archive must fail");
      } catch (IOException ignored) {
      }
      assertEquals(0, originals.listFiles().length);
    }

    Map<String, byte[]> missing = epub();
    missing.remove("META-INF/container.xml");
    File zip = zipFile(temp.newFile("missing.epub"), missing);
    try (InputStream in = new FileInputStream(zip)) {
      try {
        EpubArchive.stage(in, originals);
        fail("missing container must fail");
      } catch (IOException expected) {
        assertTrue(expected.getMessage().contains("缺少资源"));
      }
    }
    assertEquals(0, originals.listFiles().length);

    Map<String, byte[]> malformed = epub();
    malformed.put("META-INF/container.xml", utf8("<container><rootfiles>"));
    zip = zipFile(temp.newFile("malformed.epub"), malformed);
    try (InputStream in = new FileInputStream(zip)) {
      try {
        EpubArchive.stage(in, originals);
        fail("malformed container must fail");
      } catch (IOException expected) {
        assertTrue(expected.getMessage().contains("容器"));
      }
    }
    assertEquals(0, originals.listFiles().length);
  }

  @Test
  public void openRejectsTraversalAbsoluteBackslashAndFileDirectoryConflicts() throws Exception {
    int caseNo = 0;
    for (String bad : new String[] {"../evil.txt", "OEBPS/../evil.txt", "/abs.txt", "OEBPS\\evil.txt", "OEBPS/./a.txt"}) {
      Map<String, byte[]> entries = epub();
      entries.put(bad, utf8("x"));
      File zip = zipFile(temp.newFile("bad-" + (caseNo++) + ".epub"), entries);
      try (EpubArchive archive = EpubArchive.open(zip)) {
        archive.checkContainer();
        fail("unsafe path accepted: " + bad);
      } catch (IOException expected) {
        assertTrue("path message for " + bad, expected.getMessage().contains("路径异常"));
      }
    }

    Map<String, byte[]> conflict = epub();
    conflict.put("OEBPS/ch1.xhtml/child", utf8("x"));
    File zip = zipFile(temp.newFile("conflict.epub"), conflict);
    try (EpubArchive archive = EpubArchive.open(zip)) {
      archive.checkContainer();
      fail("file/directory conflict accepted");
    } catch (IOException expected) {
      assertTrue(expected.getMessage().contains("路径异常"));
    }
  }

  @Test
  public void encryptionRejectsDrmAndSkipsObfuscatedFonts() throws Exception {
    Map<String, byte[]> drm = epub();
    drm.put(
        "META-INF/encryption.xml",
        utf8(
            "<encryption xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\" "
                + "xmlns:enc=\"http://www.w3.org/2001/04/xmlenc#\"><EncryptedData>"
                + "<EncryptionMethod Algorithm=\"http://www.w3.org/2001/04/xmlenc#aes128-cbc\"/>"
                + "<CipherData><CipherReference URI=\"OEBPS/ch1.xhtml\"/></CipherData>"
                + "</EncryptedData></encryption>"));
    File drmZip = zipFile(temp.newFile("drm.epub"), drm);
    try (EpubArchive archive = EpubArchive.open(drmZip)) {
      archive.checkContainer();
      fail("DRM content must be rejected");
    } catch (IOException expected) {
      assertTrue(expected.getMessage().contains("DRM"));
    }

    Map<String, byte[]> fonts = epub();
    fonts.put(
        "OEBPS/content.opf",
        utf8(
            "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">"
                + "<metadata/><manifest>"
                + "<item id=\"f1\" href=\"fonts/book.ttf\" media-type=\"application/x-font-ttf\"/>"
                + "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>"
                + "</manifest><spine><itemref idref=\"c1\"/></spine></package>"));
    fonts.put("OEBPS/fonts/book.ttf", utf8("font-bytes"));
    fonts.put(
        "META-INF/encryption.xml",
        utf8(
            "<encryption xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\" "
                + "xmlns:enc=\"http://www.w3.org/2001/04/xmlenc#\"><EncryptedData>"
                + "<EncryptionMethod Algorithm=\"http://www.idpf.org/2008/embedding\"/>"
                + "<CipherData><CipherReference URI=\"OEBPS/fonts/book.ttf\"/></CipherData>"
                + "</EncryptedData></encryption>"));
    File fontZip = zipFile(temp.newFile("fonts.epub"), fonts);
    try (EpubArchive archive = EpubArchive.open(fontZip)) {
      archive.checkContainer();
      assertNull(archive.resource("OEBPS/fonts/book.ttf"));
      assertNotNull(archive.resource("OEBPS/ch1.xhtml"));
      Map<String, Integer> files = archive.textFiles(temp.newFolder("font-text"));
      assertTrue(files.containsKey("OEBPS/ch1.xhtml"));
    }
  }

  @Test
  public void firstSectionPreviewRejectsOversizedFirstChapter() throws Exception {
    Map<String, byte[]> entries = epub();
    byte[] large = new byte[2 * 1024 * 1024 + 1];
    Arrays.fill(large, (byte) 'a');
    entries.put("OEBPS/ch1.xhtml", large);
    File zip = zipFile(temp.newFile("large-first.epub"), entries);
    try (EpubArchive archive = EpubArchive.open(zip)) {
      try {
        archive.textFiles(temp.newFolder("preview"), true);
        fail("oversized first preview must be rejected");
      } catch (IOException expected) {
        assertTrue(expected.getMessage().contains("首章超过快速打开预算"));
      }
    }
  }

  @Test
  public void realPublicFixturesStageWithoutLoss() throws Exception {
    File root = new File(System.getProperty("user.dir")).getAbsoluteFile();
    while (root != null && !new File(root, "fixtures").isDirectory()) root = root.getParentFile();
    assertNotNull("repository fixtures directory not found", root);
    File[] files = new File(root, "fixtures").listFiles((dir, name) -> name.endsWith(".epub"));
    assertNotNull(files);
    assertTrue(files.length >= 4);
    for (File fixture : files) {
      assertTrue(fixture.getName() + " too large for test corpus", fixture.length() < 16L * 1024 * 1024);
      try (EpubArchive archive = EpubArchive.open(fixture)) {
        archive.checkContainer();
        File out = temp.newFolder("fixture-" + fixture.getName());
        Map<String, Integer> staged = archive.textFiles(out);
        assertTrue(staged.containsKey("META-INF/container.xml"));
        boolean hasChapter = staged.keySet().stream().anyMatch(p -> p.endsWith(".xhtml") || p.endsWith(".html"));
        assertTrue(fixture.getName() + " has no staged chapter", hasChapter);
        for (Integer index : staged.values()) {
          assertTrue(new File(out, Integer.toString(index)).isFile());
        }
      }
    }
  }
}
