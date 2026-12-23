package cn.kairox.leaf;

import static org.junit.Assert.*;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.*;
import java.util.zip.*;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

public class LeafBackupArchiveTest {
  @Rule public TemporaryFolder temp = new TemporaryFolder();

  private static String sha256(byte[] bytes) {
    try {
      StringBuilder out = new StringBuilder(64);
      for (byte b : MessageDigest.getInstance("SHA-256").digest(bytes))
        out.append(String.format("%02x", b & 255));
      return out.toString();
    } catch (Exception impossible) {
      throw new AssertionError(impossible);
    }
  }

  private static byte[] bytes(String text) {
    return text.getBytes(StandardCharsets.UTF_8);
  }

  private static byte[] validCover() {
    byte[] png = new byte[33];
    byte[] header = {(byte) 0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a};
    System.arraycopy(header, 0, png, 0, 8);
    png[11] = 13;
    png[12] = 'I';
    png[13] = 'H';
    png[14] = 'D';
    png[15] = 'R';
    // width=1, height=1 in big-endian at offsets 16 and 20.
    png[19] = 1;
    png[23] = 1;
    return png;
  }

  private static Map<String, byte[]> readZip(byte[] archive) throws IOException {
    Map<String, byte[]> entries = new LinkedHashMap<>();
    try (ZipInputStream zip = new ZipInputStream(new ByteArrayInputStream(archive))) {
      for (ZipEntry entry; (entry = zip.getNextEntry()) != null; ) {
        entries.put(entry.getName(), zip.readAllBytes());
      }
    }
    return entries;
  }

  private static byte[] writeZip(Map<String, byte[]> entries) throws IOException {
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    try (ZipOutputStream zip = new ZipOutputStream(out)) {
      for (Map.Entry<String, byte[]> e : entries.entrySet()) {
        zip.putNextEntry(new ZipEntry(e.getKey()));
        zip.write(e.getValue());
        zip.closeEntry();
      }
    }
    return out.toByteArray();
  }

  private static byte[] export(File originals, byte[] metadata, List<String> files) throws IOException {
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    LeafBackupArchive.export(originals, out, metadata, files);
    return out.toByteArray();
  }

  @Test
  public void exportStageAndPublishAreContentVerifiedAndNeverOverwrite() throws Exception {
    File originals = temp.newFolder("originals");
    byte[] book = bytes("EPUB-BYTES-图书");
    String bookName = sha256(book);
    Files.write(new File(originals, bookName).toPath(), book);
    byte[] cover = validCover();
    String coverName = bookName + ".custom-cover." + sha256(cover) + ".png";
    Files.write(new File(originals, coverName).toPath(), cover);
    byte[] metadata = bytes("{\"version\":1,\"books\":{}}");

    byte[] archive = export(originals, metadata, Arrays.asList(bookName, coverName));
    LeafBackupArchive.Staged staged =
        LeafBackupArchive.stage(new ByteArrayInputStream(archive), originals);
    assertArrayEquals(metadata, staged.metadata);
    assertEquals(Arrays.asList(bookName, coverName), staged.names);
    File destination = temp.newFolder("destination");
    staged.publish(destination);
    assertArrayEquals(book, Files.readAllBytes(new File(destination, bookName).toPath()));
    assertArrayEquals(cover, Files.readAllBytes(new File(destination, coverName).toPath()));
    assertFalse(staged.directory.exists());

    // 幂等：目标已有内容一致时再次恢复不报错、不重写。
    LeafBackupArchive.Staged again =
        LeafBackupArchive.stage(new ByteArrayInputStream(archive), originals);
    again.publish(destination);
    assertArrayEquals(book, Files.readAllBytes(new File(destination, bookName).toPath()));

    // 冲突：目标同名但内容不同，必须拒绝且保留本机文件。
    File conflict = temp.newFolder("conflict");
    byte[] local = bytes("LOCAL-DIFFERENT");
    Files.write(new File(conflict, bookName).toPath(), local);
    LeafBackupArchive.Staged third =
        LeafBackupArchive.stage(new ByteArrayInputStream(archive), originals);
    try {
      third.publish(conflict);
      fail("conflicting existing asset must be rejected");
    } catch (IOException expected) {
      assertTrue(expected.getMessage().contains("未覆盖"));
    } finally {
      third.close();
    }
    assertArrayEquals(local, Files.readAllBytes(new File(conflict, bookName).toPath()));
    assertFalse(new File(conflict, coverName).exists());
  }

  @Test
  public void tamperedMetadataAssetTruncationAndMissingIndexAreRejectedWithCleanup() throws Exception {
    File originals = temp.newFolder("originals");
    byte[] book = bytes("book-content");
    String bookName = sha256(book);
    Files.write(new File(originals, bookName).toPath(), book);
    byte[] archive = export(originals, bytes("{\"version\":1}"), Collections.singletonList(bookName));

    Map<String, byte[]> entries = readZip(archive);
    Map<String, byte[]> badMeta = new LinkedHashMap<>(entries);
    badMeta.put("state.json", bytes("{\"version\":1,\"tampered\":true}"));
    assertStageRejectedAndCleaned(writeZip(badMeta), originals);

    Map<String, byte[]> badAsset = new LinkedHashMap<>(entries);
    badAsset.put("files/" + bookName, bytes("tampered-content"));
    assertStageRejectedAndCleaned(writeZip(badAsset), originals);

    Map<String, byte[]> missingIndex = new LinkedHashMap<>(entries);
    missingIndex.remove("checksums.tsv");
    assertStageRejectedAndCleaned(writeZip(missingIndex), originals);

    byte[] truncated = Arrays.copyOf(archive, Math.max(1, archive.length / 2));
    assertStageRejectedAndCleaned(truncated, originals);
    assertStageRejectedAndCleaned(new byte[] {1, 2, 3}, originals);
    assertNoScratch(originals);
  }

  private void assertStageRejectedAndCleaned(byte[] archive, File originals) {
    LeafBackupArchive.Staged staged = null;
    try {
      staged = LeafBackupArchive.stage(new ByteArrayInputStream(archive), originals);
      fail("tampered backup must be rejected");
    } catch (IOException expected) {
      // expected
    } finally {
      if (staged != null) staged.close();
    }
  }

  private static void assertNoScratch(File originals) {
    File[] residues = originals.listFiles((dir, name) -> name.startsWith(".leaf-restore-"));
    assertNotNull(residues);
    assertEquals(0, residues.length);
  }

  @Test
  public void invalidPathsAndInvalidCoverAreRejected() throws Exception {
    File originals = temp.newFolder("originals");
    byte[] book = bytes("book");
    String bookName = sha256(book);
    Files.write(new File(originals, bookName).toPath(), book);

    for (String invalid : new String[] {"../escape", "short", "A".repeat(64)}) {
      ByteArrayOutputStream out = new ByteArrayOutputStream();
      try {
        LeafBackupArchive.export(originals, out, bytes("{}"), Collections.singletonList(invalid));
        fail("invalid asset name accepted: " + invalid);
      } catch (IOException expected) {
        assertEquals(0, out.size());
      }
    }

    byte[] badCover = new byte[33];
    String coverName = bookName + ".custom-cover." + sha256(badCover) + ".png";
    Files.write(new File(originals, coverName).toPath(), badCover);
    byte[] archive =
        export(originals, bytes("{}"), Arrays.asList(bookName, coverName));
    assertStageRejectedAndCleaned(archive, originals);
    assertNoScratch(originals);

    Map<String, byte[]> manual = new LinkedHashMap<>();
    manual.put("leaf-format", bytes("leaf-full-v2\n"));
    manual.put("state.json", bytes("{}"));
    manual.put("files/../escape", bytes("x"));
    manual.put("checksums.tsv", bytes(""));
    assertStageRejectedAndCleaned(writeZip(manual), originals);
    assertNoScratch(originals);
  }

  @Test
  public void emptyMetadataAndMissingOriginalFailExportBeforeWriting() throws Exception {
    File originals = temp.newFolder("originals");
    byte[] book = bytes("book");
    String name = sha256(book);
    for (byte[] metadata : new byte[][] {null, new byte[0]}) {
      ByteArrayOutputStream out = new ByteArrayOutputStream();
      try {
        LeafBackupArchive.export(originals, out, metadata, Collections.singletonList(name));
        fail("empty metadata accepted");
      } catch (IOException expected) {
        assertEquals(0, out.size());
      }
    }
    Files.write(new File(originals, name).toPath(), book);
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    try {
      LeafBackupArchive.export(originals, out, bytes("{}"), Arrays.asList(name, sha256(bytes("missing"))));
      fail("missing original accepted");
    } catch (IOException expected) {
      assertEquals(0, out.size());
    }
  }
}
