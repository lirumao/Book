package cn.kairox.leaf;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Stages and validates user-selected TrueType (.ttf) and OpenType (.otf) fonts. */
final class CustomFontFiles {
 static final long MAX_FONT_BYTES = 48L * 1024 * 1024;
 private static final int SFNT_TRUETYPE = 0x00010000;
 private static final int SFNT_APPLE_TRUE = 0x74727565; // 'true'
 private static final int SFNT_OPENTYPE = 0x4F54544F;   // 'OTTO'
 private static final int TAG_TTCF = 0x74746366;        // 'ttcf'
 private static final int TAG_WOFF = 0x774F4646;        // 'wOFF'
 private static final int TAG_WOFF2 = 0x774F4632;       // 'wOF2'
 private static final int HEAD_MAGIC = 0x5F0F3CF5;

 private CustomFontFiles() {}

 static final class StagedFont {
  final String path;
  final String extension;
  final long size;
  StagedFont(String path, String extension, long size) {
   this.path = path;
   this.extension = extension;
   this.size = size;
  }
 }

 static StagedFont stage(InputStream source, File cacheDir) throws IOException {
  if (source == null) throw new IOException("字体文件不可读或访问权限已失效");
  if (!cacheDir.isDirectory() && !cacheDir.mkdirs()) {
   throw new IOException("无法创建字体临时目录");
  }
  File temp = null;
  boolean kept = false;
  try (InputStream in = source) {
   temp = File.createTempFile("leaf-font-import-", ".tmp", cacheDir);
   long total = 0;
   try (FileOutputStream out = new FileOutputStream(temp)) {
    byte[] buffer = new byte[65536];
    for (int read; (read = in.read(buffer)) != -1;) {
     if (read == 0) continue;
     total += read;
     if (total > MAX_FONT_BYTES) {
      throw new IOException("字体文件超过 48 MB 容量限制");
     }
     out.write(buffer, 0, read);
    }
    if (total == 0) throw new IOException("字体文件为空");
    out.flush();
   }
   String extension = validateSfntFile(temp);
   kept = true;
   return new StagedFont(temp.getAbsolutePath(), extension, total);
  } finally {
   if (!kept && temp != null && temp.exists()) {
    //noinspection ResultOfMethodCallIgnored
    temp.delete();
   }
  }
 }

 static String validateSfntFile(File file) throws IOException {
  long fileLength = file.length();
  if (fileLength < 12) {
   throw new IOException("不是有效的 TrueType (.ttf) 或 OpenType (.otf) 字体文件");
  }
  if (fileLength > MAX_FONT_BYTES) {
   throw new IOException("字体文件超过 48 MB 容量限制");
  }
  try (RandomAccessFile raf = new RandomAccessFile(file, "r")) {
   int sfntVersion = raf.readInt();
   final String extension;
   if (sfntVersion == SFNT_TRUETYPE || sfntVersion == SFNT_APPLE_TRUE) {
    extension = "ttf";
   } else if (sfntVersion == SFNT_OPENTYPE) {
    extension = "otf";
   } else if (sfntVersion == TAG_TTCF) {
    throw new IOException("暂不支持字体集合 (.ttc)，请选择单个 .ttf 或 .otf 字体文件");
   } else if (sfntVersion == TAG_WOFF || sfntVersion == TAG_WOFF2) {
    throw new IOException("暂不支持网页字体 (.woff/.woff2)，请选择 .ttf 或 .otf 文件");
   } else {
    throw new IOException("不是有效的 TrueType (.ttf) 或 OpenType (.otf) 字体文件");
   }

   int numTables = raf.readUnsignedShort();
   if (numTables < 1 || numTables > 256) {
    throw new IOException("字体表目录无效或文件已损坏");
   }
   raf.skipBytes(6); // searchRange, entrySelector, rangeShift
   long dirEnd = 12L + (long) numTables * 16L;
   if (dirEnd > fileLength) {
    throw new IOException("字体文件不完整或已截断");
   }

   Map<String, long[]> tables = new HashMap<>(numTables * 2);
   byte[] tagBytes = new byte[4];
   for (int i = 0; i < numTables; i++) {
    raf.readFully(tagBytes);
    String tag = new String(tagBytes, StandardCharsets.ISO_8859_1);
    raf.readInt(); // checkSum
    long offset = raf.readInt() & 0xFFFFFFFFL;
    long length = raf.readInt() & 0xFFFFFFFFL;
    if (offset < dirEnd || length == 0 || offset + length > fileLength) {
     throw new IOException("字体数据表越界或文件已损坏");
    }
    if (tables.put(tag, new long[]{offset, length}) != null) {
     throw new IOException("字体包含重复的数据表，文件已损坏");
    }
   }

   String[] required = {"head", "hhea", "maxp", "hmtx", "cmap", "name"};
   for (String req : required) {
    if (!tables.containsKey(req)) {
     throw new IOException("字体缺少必要数据表（" + req + "），无法使用");
    }
   }
   if ("ttf".equals(extension)) {
    if (!tables.containsKey("glyf") || !tables.containsKey("loca")) {
     throw new IOException("TrueType 字体缺少轮廓数据表，无法使用");
    }
   } else {
    if (!tables.containsKey("CFF ") && !tables.containsKey("CFF2")) {
     throw new IOException("OpenType 字体缺少轮廓数据表，无法使用");
    }
   }

   long[] head = tables.get("head");
   if (head[1] < 54) throw new IOException("字体 head 表损坏");
   raf.seek(head[0] + 12);
   int magic = raf.readInt();
   if (magic != HEAD_MAGIC) throw new IOException("字体头校验失败，文件已损坏");
   raf.skipBytes(2); // flags
   int unitsPerEm = raf.readUnsignedShort();
   if (unitsPerEm < 16 || unitsPerEm > 16384) {
    throw new IOException("字体度量参数无效，文件已损坏");
   }

   long[] maxp = tables.get("maxp");
   if (maxp[1] < 6) throw new IOException("字体 maxp 表损坏");
   raf.seek(maxp[0] + 4);
   int numGlyphs = raf.readUnsignedShort();
   if (numGlyphs <= 0) throw new IOException("字体不包含任何可用字形");

   long[] cmap = tables.get("cmap");
   if (cmap[1] < 12) throw new IOException("字体字符映射表（cmap）损坏");
   raf.seek(cmap[0] + 2);
   int subtables = raf.readUnsignedShort();
   if (subtables <= 0 || 4L + (long) subtables * 8L > cmap[1]) {
    throw new IOException("字体字符映射表（cmap）损坏");
   }
   boolean hasValidSubtable = false;
   for (int i = 0; i < subtables; i++) {
    raf.skipBytes(4); // platformID, encodingID
    long subOffset = raf.readInt() & 0xFFFFFFFFL;
    if (subOffset >= 4L + (long) subtables * 8L && subOffset + 4 <= cmap[1]) {
     hasValidSubtable = true;
    }
   }
   if (!hasValidSubtable) {
    throw new IOException("字体缺少有效的字符映射子表");
   }

   return extension;
  }
 }
}
