package cn.kairox.leaf;

import static org.junit.Assert.*;

import java.io.IOException;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Map;
import org.junit.Test;

public class TxtDecodingTest {
  private static byte[] concat(byte[] prefix, byte[] body) {
    byte[] out = Arrays.copyOf(prefix, prefix.length + body.length);
    System.arraycopy(body, 0, out, prefix.length, body.length);
    return out;
  }

  @SuppressWarnings("unchecked")
  private static java.util.List<String> alternatives(Map<String, Object> result) {
    return (java.util.List<String>) result.get("alternatives");
  }

  @Test
  public void decodesUtf8AndUtf16BomVariants() throws Exception {
    Map<String, Object> utf8 =
        TxtDecoding.decode(
            concat(new byte[] {(byte) 0xef, (byte) 0xbb, (byte) 0xbf}, "中文🙂".getBytes(StandardCharsets.UTF_8)),
            null);
    assertEquals("中文🙂", utf8.get("text"));
    assertEquals("utf-8", utf8.get("encoding"));
    assertTrue(alternatives(utf8).isEmpty());

    byte[] leBody = "Hello 中文".getBytes(Charset.forName("UTF-16LE"));
    Map<String, Object> le =
        TxtDecoding.decode(concat(new byte[] {(byte) 0xff, (byte) 0xfe}, leBody), null);
    assertEquals("Hello 中文", le.get("text"));
    assertEquals("utf-16le", le.get("encoding"));

    byte[] beBody = "Hello 中文".getBytes(Charset.forName("UTF-16BE"));
    Map<String, Object> be =
        TxtDecoding.decode(concat(new byte[] {(byte) 0xfe, (byte) 0xff}, beBody), null);
    assertEquals("Hello 中文", be.get("text"));
    assertEquals("utf-16be", be.get("encoding"));
  }

  @Test
  public void guessesUnmarkedUtf16FromPrintableAsciiParity() throws Exception {
    byte[] le = "Line one\nLine two\n".getBytes(Charset.forName("UTF-16LE"));
    Map<String, Object> result = TxtDecoding.decode(le, null);
    assertEquals("utf-16le", result.get("encoding"));
    assertEquals("Line one\nLine two\n", result.get("text"));

    byte[] be = "Line one\nLine two\n".getBytes(Charset.forName("UTF-16BE"));
    result = TxtDecoding.decode(be, null);
    assertEquals("utf-16be", result.get("encoding"));
    assertEquals("Line one\nLine two\n", result.get("text"));
  }

  @Test
  public void legacyEncodingsAreDecodedWithExplicitOrDetectedEncoding() throws Exception {
    byte[] gb = "中文测试\n第二行".getBytes(Charset.forName("GB18030"));
    Map<String, Object> result = TxtDecoding.decode(gb, null);
    assertEquals("中文测试\n第二行", result.get("text"));
    assertEquals("gb18030", result.get("encoding"));
    assertFalse(alternatives(result).contains("gb18030"));

    byte[] big5 = "繁體中文測試".getBytes(Charset.forName("Big5"));
    Map<String, Object> forced = TxtDecoding.decode(big5, "big5");
    assertEquals("繁體中文測試", forced.get("text"));
    assertEquals("big5", forced.get("encoding"));
    assertTrue(alternatives(forced).isEmpty());
  }

  @Test
  public void rejectsEmptyOversizedUtf32UnsupportedAndMismatchedRequests() throws Exception {
    assertThrowsIo(() -> TxtDecoding.decode(null, null));
    assertThrowsIo(() -> TxtDecoding.decode(new byte[0], null));
    assertThrowsIo(() -> TxtDecoding.decode(new byte[TxtDecoding.MAX_BYTES + 1], null));
    assertTrue(
        assertThrowsIo(
                () -> TxtDecoding.decode(new byte[] {(byte) 0xff, (byte) 0xfe, 0, 0, 0x41, 0}, null))
            .contains("UTF-32"));
    assertTrue(
        assertThrowsIo(() -> TxtDecoding.decode("abc".getBytes(StandardCharsets.UTF_8), "latin1"))
            .contains("不支持"));
    assertTrue(
        assertThrowsIo(
                () ->
                    TxtDecoding.decode(
                        new byte[] {(byte) 0xff, (byte) 0xfe, 'A', 0}, "utf-8"))
            .contains("标记不一致"));
    assertTrue(
        assertThrowsIo(
                () ->
                    TxtDecoding.decode(
                        new byte[] {(byte) 0xef, (byte) 0xbb, (byte) 0xbf, (byte) 0xff}, "utf-8"))
            .contains("无法按"));
  }

  @Test
  public void nulAndUndecodableBinaryAreRejectedInsteadOfSilentlyDropped() {
    assertThrowsIo(() -> TxtDecoding.decode(new byte[] {0, 65, 66}, null));
    assertThrowsIo(() -> TxtDecoding.decode(new byte[] {(byte) 0xff, (byte) 0xff}, null));
  }

  private interface ThrowingRunnable {
    void run() throws Exception;
  }

  private static String assertThrowsIo(ThrowingRunnable runnable) {
    try {
      runnable.run();
      fail("expected IOException");
      return "";
    } catch (IOException expected) {
      return expected.getMessage() == null ? "" : expected.getMessage();
    } catch (Exception other) {
      throw new AssertionError("unexpected exception", other);
    }
  }
}
