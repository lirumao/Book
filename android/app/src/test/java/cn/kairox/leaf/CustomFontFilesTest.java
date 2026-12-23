package cn.kairox.leaf;

import static org.junit.Assert.*;

import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import org.junit.Test;

public class CustomFontFilesTest {
  private static byte[] buildMinimalSfnt(
      boolean openType, int headMagic, int numGlyphs, boolean includeOutline) {
    Map<String, byte[]> tables = new TreeMap<>();
    ByteBuffer head = ByteBuffer.allocate(54).order(ByteOrder.BIG_ENDIAN);
    head.putInt(0, 0x00010000);
    head.putInt(12, headMagic);
    head.putShort(18, (short) 1000);
    tables.put("head", head.array());
    tables.put("hhea", new byte[36]);

    ByteBuffer maxp = ByteBuffer.allocate(6).order(ByteOrder.BIG_ENDIAN);
    maxp.putInt(0, openType ? 0x00005000 : 0x00010000);
    maxp.putShort(4, (short) numGlyphs);
    tables.put("maxp", maxp.array());
    tables.put("hmtx", new byte[16]);

    ByteBuffer cmap = ByteBuffer.allocate(20).order(ByteOrder.BIG_ENDIAN);
    cmap.putShort(0, (short) 0);
    cmap.putShort(2, (short) 1);
    cmap.putShort(4, (short) 3);
    cmap.putShort(6, (short) 1);
    cmap.putInt(8, 12);
    cmap.putShort(12, (short) 4);
    cmap.putShort(14, (short) 8);
    tables.put("cmap", cmap.array());
    tables.put("name", new byte[16]);

    if (includeOutline) {
      if (openType) {
        tables.put("CFF ", new byte[] {1, 0, 4, 1, 0, 0, 0, 0});
      } else {
        tables.put("glyf", new byte[16]);
        tables.put("loca", new byte[16]);
      }
    }

    int numTables = tables.size();
    int headerLen = 12 + numTables * 16;
    int offset = headerLen;
    ByteArrayOutputStream out = new ByteArrayOutputStream();
    ByteBuffer header = ByteBuffer.allocate(headerLen).order(ByteOrder.BIG_ENDIAN);
    header.putInt(0, openType ? 0x4F54544F : 0x00010000);
    header.putShort(4, (short) numTables);
    int i = 0;
    for (Map.Entry<String, byte[]> entry : tables.entrySet()) {
      int rec = 12 + i * 16;
      byte[] tag = entry.getKey().getBytes(StandardCharsets.ISO_8859_1);
      for (int j = 0; j < 4; j++) header.put(rec + j, tag[j]);
      header.putInt(rec + 4, 0);
      header.putInt(rec + 8, offset);
      header.putInt(rec + 12, entry.getValue().length);
      offset += (entry.getValue().length + 3) & ~3;
      i++;
    }
    out.write(header.array(), 0, headerLen);
    for (byte[] body : tables.values()) {
      out.write(body, 0, body.length);
      int pad = ((body.length + 3) & ~3) - body.length;
      for (int p = 0; p < pad; p++) out.write(0);
    }
    return out.toByteArray();
  }

  private static File createTempDir() throws IOException {
    return Files.createTempDirectory("leaf-font-test-").toFile();
  }

  private static void deleteRecursive(File dir) {
    File[] children = dir.listFiles();
    if (children != null) {
      for (File child : children) deleteRecursive(child);
    }
    //noinspection ResultOfMethodCallIgnored
    dir.delete();
  }

  @Test
  public void stagesValidTtfAndBundledNotoOtf() throws Exception {
    File cache = createTempDir();
    try {
      byte[] ttf = buildMinimalSfnt(false, 0x5F0F3CF5, 8, true);
      CustomFontFiles.StagedFont stagedTtf =
          CustomFontFiles.stage(new ByteArrayInputStream(ttf), cache);
      assertEquals("ttf", stagedTtf.extension);
      assertEquals(ttf.length, stagedTtf.size);
      assertTrue(new File(stagedTtf.path).isFile());
      //noinspection ResultOfMethodCallIgnored
      new File(stagedTtf.path).delete();

      File bundledNoto = new File("../../typefaces/NotoSansSC-Regular.otf");
      if (!bundledNoto.isFile()) {
        bundledNoto = new File("typefaces/NotoSansSC-Regular.otf");
      }
      assertTrue("NotoSansSC-Regular.otf should exist", bundledNoto.isFile());
      try (InputStream in = new FileInputStream(bundledNoto)) {
        CustomFontFiles.StagedFont stagedOtf = CustomFontFiles.stage(in, cache);
        assertEquals("otf", stagedOtf.extension);
        assertEquals(bundledNoto.length(), stagedOtf.size);
        assertTrue(new File(stagedOtf.path).isFile());
        //noinspection ResultOfMethodCallIgnored
        new File(stagedOtf.path).delete();
      }
    } finally {
      deleteRecursive(cache);
    }
  }

  @Test
  public void rejectsInvalidFontsAndCleansUpTempFiles() throws Exception {
    File cache = createTempDir();
    try {
      byte[][] invalidPayloads = new byte[][] {
          new byte[0],
          "not a font".getBytes(StandardCharsets.UTF_8),
          new byte[] {(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0},
          new byte[] {0x74, 0x74, 0x63, 0x66, 0, 1, 0, 0, 0, 0, 0, 1}, // ttcf
          new byte[] {0x77, 0x4F, 0x46, 0x46, 0, 1, 0, 0, 0, 0, 0, 1}, // wOFF
          buildMinimalSfnt(false, 0x11223344, 8, true),
          buildMinimalSfnt(false, 0x5F0F3CF5, 0, true),
          buildMinimalSfnt(false, 0x5F0F3CF5, 8, false),
          buildMinimalSfnt(true, 0x5F0F3CF5, 8, false),
      };
      for (byte[] payload : invalidPayloads) {
        try {
          CustomFontFiles.stage(new ByteArrayInputStream(payload), cache);
          fail("Expected invalid font payload to be rejected");
        } catch (IOException expected) {
          assertNotNull(expected.getMessage());
        }
      }
      File[] leftovers = cache.listFiles();
      assertTrue(leftovers == null || leftovers.length == 0);
    } finally {
      deleteRecursive(cache);
    }
  }
}
