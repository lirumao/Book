package cn.kairox.leaf;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.Charset;
import java.nio.charset.CodingErrorAction;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Strict local text decoding. This never normalizes quote anchors or newlines. */
final class TxtDecoding {
 static final int STAGING_MAX_BYTES=16*1024*1024;
 static final int MAX_BYTES=5_000_000;
 private static final List<String> METHODS=Arrays.asList(
   "utf-8","utf-16le","utf-16be","gb18030","gbk","big5");
 private static final List<String> LEGACY=Arrays.asList("gb18030","gbk","big5");

 static Map<String,Object> decode(byte[] bytes,String requested)throws IOException {
  if(bytes==null||bytes.length==0)throw new IOException("TXT 文件为空或无法读取");
  if(bytes.length>MAX_BYTES)throw new IOException("TXT 超过 5 MB 文件限制");
  String forced=requested==null||requested.isEmpty()?null:requested.toLowerCase(Locale.ROOT);
  if(forced!=null&&!METHODS.contains(forced))throw new IOException("不支持所选 TXT 编码");
  // UTF-32 BOM must be checked first: its LE marker begins like UTF-16.
  if(starts(bytes,0xff,0xfe,0,0)||starts(bytes,0,0,0xfe,0xff))
   throw new IOException("暂不支持 UTF-32 TXT，请转换为 UTF-8");
  String marked=null;int skip=0;
  if(starts(bytes,0xef,0xbb,0xbf)){marked="utf-8";skip=3;}
  else if(starts(bytes,0xff,0xfe)){marked="utf-16le";skip=2;}
  else if(starts(bytes,0xfe,0xff)){marked="utf-16be";skip=2;}
  if(marked!=null){
   if(forced!=null&&!forced.equals(marked))throw new IOException("所选 TXT 编码与文件标记不一致");
   return result(mustDecode(bytes,skip,marked),marked,new ArrayList<>());
  }
  if(forced!=null)return result(mustDecode(bytes,0,forced),forced,new ArrayList<>());

  // Do not mistake the many NUL bytes of unmarked UTF-16 Latin content for
  // ordinary UTF-8. Only guess when enough printable ASCII shows clear parity.
  String guessed=guessUtf16(bytes);
  if(guessed!=null){
   String decoded=tryDecode(bytes,0,guessed);
   if(decoded!=null&&looksLikeText(decoded))return result(decoded,guessed,new ArrayList<>());
  }
  String decoded=tryDecode(bytes,0,"utf-8");
  if(decoded!=null)return result(decoded,"utf-8",new ArrayList<>());
  final Map<String,String> candidates=new LinkedHashMap<>();
  for(String encoding:LEGACY){
   String candidate=tryDecode(bytes,0,encoding);
   if(candidate!=null&&looksLikeText(candidate))candidates.put(encoding,candidate);
  }
  if(candidates.isEmpty())throw new IOException(
    "无法确定 TXT 编码。可尝试手动选 UTF-16、GB18030、GBK 或 Big5；也可先转为 UTF-8。");
  Map.Entry<String,String> first=candidates.entrySet().iterator().next();
  List<String> alternatives=new ArrayList<>();
  for(Map.Entry<String,String> e:candidates.entrySet())
   if(!e.getValue().equals(first.getValue()))alternatives.add(e.getKey());
  // Preserve the previously released GB18030 fallback when multiple legacy
  // candidates mean different text; expose the ambiguity for manual selection.
  return result(first.getValue(),first.getKey(),alternatives);
 }

 private static Map<String,Object> result(String text,String encoding,List<String> alternatives){
  Map<String,Object> data=new LinkedHashMap<>();
  data.put("text",text);data.put("encoding",encoding);data.put("alternatives",alternatives);
  return data;
 }
 private static boolean starts(byte[] bytes,int... prefix){
  if(bytes.length<prefix.length)return false;
  for(int i=0;i<prefix.length;i++)if((bytes[i]&255)!=prefix[i])return false;
  return true;
 }
 private static String mustDecode(byte[] bytes,int start,String encoding)throws IOException{
  String text=tryDecode(bytes,start,encoding);
  if(text==null)throw new IOException("TXT 内容无法按 "+encoding.toUpperCase(Locale.ROOT)+" 解码");
  return text;
 }
 private static String tryDecode(byte[] bytes,int start,String encoding){
  try{
   String text=Charset.forName(encoding).newDecoder()
     .onMalformedInput(CodingErrorAction.REPORT)
     .onUnmappableCharacter(CodingErrorAction.REPORT)
     .decode(ByteBuffer.wrap(bytes,start,bytes.length-start)).toString();
   return text.indexOf('\0')<0?text:null;
  }catch(CharacterCodingException malformed){return null;}
 }

 private static String guessUtf16(byte[] bytes){
  if(bytes.length<8||(bytes.length&1)!=0)return null;
  int evenZero=0,oddZero=0,leAscii=0,beAscii=0;
  int pairs=Math.min(bytes.length,16*1024)/2;
  for(int i=0;i<pairs;i++){
   int a=bytes[i*2]&255,b=bytes[i*2+1]&255;
   if(a==0){evenZero++;if(ascii(b))beAscii++;}
   if(b==0){oddZero++;if(ascii(a))leAscii++;}
  }
  int enough=Math.max(3,pairs/7);
  if(leAscii>=enough&&evenZero*8<=oddZero&&leAscii*2>=oddZero)return "utf-16le";
  if(beAscii>=enough&&oddZero*8<=evenZero&&beAscii*2>=evenZero)return "utf-16be";
  return null;
 }
 private static boolean ascii(int c){return c>=32&&c<=126||c==9||c==10||c==13;}
 private static boolean looksLikeText(String s){
  if(s.isEmpty())return false;
  int controls=0;
  for(int i=0;i<s.length();i++){
   char c=s.charAt(i);
   if((Character.isISOControl(c)&&c!='\r'&&c!='\n'&&c!='\t'&&c!='\f')||c==0xffff||c==0xfffe)
    controls++;
  }
  return controls*40<=s.length();
 }
}
