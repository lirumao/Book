package cn.kairox.leaf;

import java.io.*;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.*;
import java.util.zip.*;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.regex.*;
import javax.xml.parsers.SAXParserFactory;
import org.xml.sax.*;
import org.xml.sax.helpers.DefaultHandler;

/** Bounds ZIP work independently of the size of an EPUB's unused artwork. */
final class EpubArchive implements Closeable {
 static final long FILE_BYTES=384L*1024*1024;
 private static final long EXPANDED_BYTES=1024L*1024*1024;
 private static final int ENTRIES=50000, NAME_CHARS=2048;
 private static final long TEXT_DISK_BYTES=384L*1024*1024;
 private static final int TEXT_BYTES=24*1024*1024, RESOURCE_BYTES=32*1024*1024;
 private final ZipFile zip;
 private final Map<String,ZipEntry> entries=new LinkedHashMap<>();
 private final Set<String> obfuscatedFonts=new HashSet<>();
 private boolean verifiedContainer;
 private static final String CONTAINER="META-INF/container.xml", ENCRYPTION="META-INF/encryption.xml";
 private static final String IDPF="http://www.idpf.org/2008/embedding", ADOBE="http://ns.adobe.com/pdf/enc#RC";
 private static final Pattern DOCTYPE=Pattern.compile("<!DOCTYPE\\s+[^<>\\[\\]]{1,4096}>",Pattern.CASE_INSENSITIVE);
 private static final Pattern DECLARATION=Pattern.compile("<!\\s*(?:DOCTYPE|ENTITY)\\b",Pattern.CASE_INSENSITIVE);
 private static final Pattern LINK_TAG=Pattern.compile("<(a|link)\\b[^<>]{0,8192}>",Pattern.CASE_INSENSITIVE);
 private static final Pattern HREF=Pattern.compile("\\bhref\\s*=\\s*(?:\\x22([^\\x22]*)\\x22|'([^']*)'|([^\\s>]+))",Pattern.CASE_INSENSITIVE);
 private static final Pattern REL=Pattern.compile("\\brel\\s*=\\s*(?:\\x22([^\\x22]*)\\x22|'([^']*)'|([^\\s>]+))",Pattern.CASE_INSENSITIVE);

 static final class Import {
  final String id;final boolean created;
  Import(String id,boolean created){this.id=id;this.created=created;}
 }

 // Only expose the existing content-addressed name, never the temp file.
 static Import stage(InputStream source,File folder)throws IOException{
  if(source==null)throw new IOException("无法读取文件");
  File temp=null;
  try(InputStream in=source){
   temp=File.createTempFile(".leaf-import-",".tmp",folder);
   final MessageDigest digest;
   try{digest=MessageDigest.getInstance("SHA-256");}
   catch(NoSuchAlgorithmException e){throw new IOException(e);}
   try(FileOutputStream out=new FileOutputStream(temp)){
    byte[] buffer=new byte[65536];long total=0;
    for(int got;(got=in.read(buffer))!=-1;){
     if(got==0)continue;
     total+=got;
     if(total>FILE_BYTES)throw new IOException("EPUB 超过 384 MiB 文件限制");
     digest.update(buffer,0,got);out.write(buffer,0,got);
    }
    if(total==0)throw new IOException("EPUB 文件为空");
    out.getFD().sync();
   }
   StringBuilder id=new StringBuilder(64);
   for(byte b:digest.digest()){id.append(Character.forDigit((b&255)>>>4,16));id.append(Character.forDigit(b&15,16));}
   try(EpubArchive checked=open(temp)){checked.checkContainer();}
   File destination=new File(folder,id.toString());
   if(destination.isFile())return new Import(id.toString(),false);
   if(!temp.renameTo(destination))throw new IOException("无法保存 EPUB");
   return new Import(id.toString(),true);
  }finally{if(temp!=null&&temp.exists())temp.delete();}
 }

 static EpubArchive open(File file)throws IOException{
  if(!file.isFile())throw new IOException("找不到 EPUB 文件");
  if(file.length()>FILE_BYTES)throw new IOException("EPUB 超过 384 MiB 文件限制");
  boundDirectory(file);
  final ZipFile zip=new ZipFile(file);
  try{return new EpubArchive(zip);}
  catch(IOException|RuntimeException e){try{zip.close();}catch(IOException suppressed){e.addSuppressed(suppressed);}throw e;}
 }

 // ZipFile allocates its central directory/index on open, before zip.size()
 // is available. Bound that allocation from the small fixed ZIP trailer.
 private static void boundDirectory(File file)throws IOException{
  try(RandomAccessFile input=new RandomAccessFile(file,"r")){
   long length=input.length();int n=(int)Math.min(length,65535L+22);
   if(n<22)throw new IOException("EPUB 不是有效的 ZIP 文件");
   byte[] tail=new byte[n];long start=length-n;
   input.seek(start);input.readFully(tail);
   int end=n-22;
   while(end>=0&&(u32(tail,end)!=0x06054b50L||u16(tail,end+20)!=n-end-22))end--;
   if(end<0||u16(tail,end+4)!=0||u16(tail,end+6)!=0||
      u16(tail,end+8)!=u16(tail,end+10))throw new IOException("EPUB ZIP 目录异常或使用分卷");
   long count=u16(tail,end+10), size=u32(tail,end+12), offset=u32(tail,end+16), stop=start+end;
   if(count==0xffff||size==0xffffffffL||offset==0xffffffffL){
    if(stop<20)throw new IOException("EPUB ZIP64 目录异常");
    byte[] locator=new byte[20];input.seek(stop-20);input.readFully(locator);
    long zip64=u64(locator,8);
    if(u32(locator,0)!=0x07064b50L||u32(locator,4)!=0||u32(locator,16)!=1||
       zip64<0||zip64>stop-20-56)throw new IOException("EPUB ZIP64 目录异常");
    byte[] trailer=new byte[56];input.seek(zip64);input.readFully(trailer);
    long trailerSize=u64(trailer,4);
    if(u32(trailer,0)!=0x06064b50L||trailerSize<44||trailerSize>stop-20-zip64-12||
       u32(trailer,16)!=0||u32(trailer,20)!=0||u64(trailer,24)!=u64(trailer,32))
     throw new IOException("EPUB ZIP64 目录异常");
    count=u64(trailer,32);size=u64(trailer,40);offset=u64(trailer,48);stop=zip64;
   }
   if(count<0||count>ENTRIES||size<0||size>24L*1024*1024||offset<0||
      offset>stop||size>stop-offset||size<count*46)
    throw new IOException("EPUB ZIP 目录超过容量限制或损坏");
  }
 }

 private static int u16(byte[] b,int at){return (b[at]&255)|((b[at+1]&255)<<8);}
 private static long u32(byte[] b,int at){return u16(b,at)|((long)u16(b,at+2)<<16);}
 private static long u64(byte[] b,int at){return u32(b,at)|(u32(b,at+4)<<32);}

 private EpubArchive(ZipFile zip)throws IOException{
  this.zip=zip;
  if(zip.size()>ENTRIES)throw new IOException("EPUB 超过 50,000 项资源限制");
  long expanded=0,names=0;
  Set<String> all=new HashSet<>();
  Enumeration<? extends ZipEntry> items=zip.entries();
  while(items.hasMoreElements()){
   ZipEntry item=items.nextElement();
   String name=item.getName();
   String path=item.isDirectory()?name.substring(0,name.length()-1):name;
   if(!validPath(path)||!all.add(path))throw new IOException("EPUB 资源路径异常");
   names+=path.length();
   if(names>8L*1024*1024)throw new IOException("EPUB 资源路径总长度超出限制");
   if(path.equalsIgnoreCase(ENCRYPTION)&&!path.equals(ENCRYPTION))throw new IOException("EPUB 加密描述路径异常");
   if(item.isDirectory())continue;
   long size=item.getSize(),packed=item.getCompressedSize();
   if(size<0||packed<0||size>EXPANDED_BYTES-expanded||packed>FILE_BYTES)
    throw new IOException("EPUB 声明的解压尺寸异常或超过 1 GiB");
   expanded+=size;
   if(item.getMethod()!=ZipEntry.STORED&&item.getMethod()!=ZipEntry.DEFLATED)
    throw new IOException("EPUB 使用了不支持的压缩方法");
   entries.put(path,item);
  }
  for(String path:entries.keySet()){
   for(int i=path.indexOf('/');i>=0;i=path.indexOf('/',i+1)){
    if(entries.containsKey(path.substring(0,i)))throw new IOException("EPUB 资源路径异常");
   }
  }
 }

 private static boolean validPath(String path){
  if(path.isEmpty()||path.length()>NAME_CHARS||path.indexOf('\\')>=0)return false;
  for(int i=0;i<path.length();i++)if(Character.isISOControl(path.charAt(i)))return false;
  String[] components=path.split("/",-1);
  if(components.length>96||components[0].indexOf(':')>=0)return false;
  for(String part:components)if(part.isEmpty()||part.equals(".")||part.equals(".."))return false;
  return true;
 }

 void checkContainer()throws IOException{
  if(verifiedContainer)return;
  String opf=packagePath(required(CONTAINER,1024*1024));
  if(!entries.containsKey(opf))throw new IOException("EPUB 缺少包清单："+opf);
  if(entries.containsKey(ENCRYPTION))checkEncryption(packageData(opf,required(opf,4*1024*1024)));
  verifiedContainer=true;
 }

 private static String asText(byte[] bytes){
  if(bytes.length>=2){
   if((bytes[0]==(byte)0xff&&bytes[1]==(byte)0xfe)||(bytes[0]==(byte)0xfe&&bytes[1]==(byte)0xff))
    return new String(bytes,StandardCharsets.UTF_16);
  }
  String text=new String(bytes,StandardCharsets.UTF_8);
  return text.startsWith("\ufeff")?text.substring(1):text;
 }

 private static void xml(byte[] bytes,DefaultHandler handler,String label)throws IOException{
  // Strip simple legacy external DOCTYPE declarations before parsing. Never
  // permit internal subsets/entity declarations or resolve remote entities.
  String text=DOCTYPE.matcher(asText(bytes)).replaceAll("");
  if(DECLARATION.matcher(text).find())throw new IOException(label+"含不受支持的 XML 实体声明");
  try{
   SAXParserFactory f=SAXParserFactory.newInstance();f.setNamespaceAware(true);
   XMLReader reader=f.newSAXParser().getXMLReader();
   reader.setContentHandler(handler);
   reader.setEntityResolver((publicId,systemId)->new InputSource(new StringReader("")));
   reader.setErrorHandler(handler);
   reader.parse(new InputSource(new StringReader(text)));
  }catch(Exception e){throw new IOException(label+"格式异常",e);}
 }

 private static String resolve(String relativeTo,String value){
  try{
   URI link=new URI(value);
   if(link.isAbsolute()||link.getAuthority()!=null||link.getPath()==null)return null;
   if(link.getPath().isEmpty())return relativeTo;
   URI path=new URI(null,null,"/"+relativeTo,null).resolve(link).normalize();
   String name=path.getPath();
   if(name==null||!name.startsWith("/")||!validPath(name.substring(1)))return null;
   return name.substring(1);
  }catch(Exception invalid){
   // Some otherwise readable publishers leave literal spaces unescaped.
   return value.indexOf(' ')>=0?resolve(relativeTo,value.replace(" ","%20")):null;
  }
 }
 private static String name(String local,String raw){return local.isEmpty()?raw:local;}

 private String packagePath(byte[] container)throws IOException{
  final String[] root={null};
  xml(container,new DefaultHandler(){
   @Override public void startElement(String uri,String local,String raw,Attributes attrs){
    if(root[0]==null&&name(local,raw).equals("rootfile"))root[0]=attrs.getValue("full-path");
   }
  },"EPUB 容器");
  if(root[0]==null||root[0].isEmpty())throw new IOException("EPUB 缺少包清单地址");
  if(entries.containsKey(root[0]))return root[0];
  String resolved=resolve("container-root",root[0]);
  if(resolved==null)throw new IOException("EPUB 包清单地址无效");
  return resolved;
 }

 private static final class ManifestItem{
  final String path, mime, fallback;
  ManifestItem(String path,String mime,String fallback){this.path=path;this.mime=mime==null?"":mime.toLowerCase(Locale.ROOT);this.fallback=fallback;}
  boolean html(){return mime.equals("application/xhtml+xml")||mime.equals("text/html");}
  boolean font(){return mime.startsWith("font/")||mime.equals("application/vnd.ms-opentype")||
    mime.equals("application/font-sfnt")||mime.equals("application/font-woff")||
    mime.equals("application/x-font-truetype")||mime.equals("application/x-font-opentype")||
    mime.equals("application/x-font-ttf");}
 }
 private static final class PackageData{
  final Map<String,ManifestItem> items=new LinkedHashMap<>();
  final List<String> spine=new ArrayList<>();
  final Set<String> nav=new LinkedHashSet<>();
  String ncx;
 }
 private PackageData packageData(String path,byte[] bytes)throws IOException{
  PackageData pkg=new PackageData();
  xml(bytes,new DefaultHandler(){
   @Override public void startElement(String uri,String local,String raw,Attributes a)throws SAXException{
    switch(name(local,raw)){
     case "item":
      String href=a.getValue("href"), id=a.getValue("id");
      String file=href==null||href.isEmpty()?null:resolve(path,href);
      if(file!=null&&id!=null){
       if(pkg.items.size()>=ENTRIES)throw new SAXException("EPUB 包清单超过 50,000 项");
       pkg.items.put(id,new ManifestItem(file,a.getValue("media-type"),a.getValue("fallback")));
       String props=a.getValue("properties");
       if(props!=null&&Arrays.asList(props.split("\\s+")).contains("nav"))pkg.nav.add(file);
      }
      break;
     case "spine": pkg.ncx=a.getValue("toc"); break;
     case "itemref":
      if(!"no".equals(a.getValue("linear"))){
       if(pkg.spine.size()>=ENTRIES)throw new SAXException("EPUB 阅读顺序超过 50,000 项");
       pkg.spine.add(a.getValue("idref"));
      }
      break;
    }
   }
  },"EPUB 包清单");
  return pkg;
 }

 private void checkEncryption(PackageData pkg)throws IOException{
  if(!entries.containsKey(ENCRYPTION)||!obfuscatedFonts.isEmpty())return;
  final Set<String> fontPaths=new HashSet<>(), safe=new HashSet<>();
  for(ManifestItem f:pkg.items.values())if(f.font())fontPaths.add(f.path);
  try{
   xml(required(ENCRYPTION,1024*1024),new DefaultHandler(){
    String algorithm, reference;boolean active;
    @Override public void startElement(String uri,String local,String raw,Attributes a)throws SAXException{
     switch(name(local,raw)){
      case "EncryptedData":
       if(active)throw new SAXException("Nested encryption");
       active=true;algorithm=reference=null;break;
      case "EncryptionMethod":
       if(!active||algorithm!=null)throw new SAXException("Unexpected algorithm");
       algorithm=a.getValue("Algorithm");break;
      case "CipherReference":
       if(!active||reference!=null)throw new SAXException("Unexpected resource");
       reference=a.getValue("URI");break;
      case "CipherValue":throw new SAXException("Inline ciphertext");
     }
    }
    @Override public void endElement(String uri,String local,String raw)throws SAXException{
     if(!name(local,raw).equals("EncryptedData"))return;
     String target=reference==null?null:resolve("encryption-root",reference);
     if(!active||(!IDPF.equals(algorithm)&&!ADOBE.equals(algorithm))||
        target==null||!fontPaths.contains(target)||!entries.containsKey(target))
      throw new SAXException("Content encryption");
     safe.add(target);active=false;
    }
   },"EPUB 加密描述");
   if(safe.isEmpty())throw new IOException("未找到明确的字体混淆声明");
  }catch(IOException e){throw new IOException("EPUB 含不支持的 DRM 或非字体加密，无法导入",e);}
  obfuscatedFonts.addAll(safe);
 }

 private byte[] required(String path,int max)throws IOException{
  ZipEntry item=entries.get(path);
  if(item==null)throw new IOException("EPUB 缺少资源："+path);
  return read(item,max);
 }

 private static String matched(Matcher match){
  for(int i=1;i<=3;i++)if(match.group(i)!=null)return match.group(i);
  return "";
 }

 /** Stage verified entries into private scratch using constant-size I/O.
  * Return identifiers, not the decompressed book, over the Flutter bridge. */
 Map<String,Integer> textFiles(File folder)throws IOException{return textFiles(folder,false);}
 Map<String,Integer> textFiles(File folder,boolean firstLinearOnly)throws IOException{
  return textFiles(folder,firstLinearOnly,null,null);
 }
 Map<String,Integer> textFiles(File folder,boolean firstLinearOnly,String target,List<String> spinePaths)throws IOException{
  Map<String,Integer> result=new LinkedHashMap<>();
  byte[] container=required(CONTAINER,1024*1024);
  String opf=packagePath(container);
  byte[] packageBytes=required(opf,4*1024*1024);
  PackageData pkg=packageData(opf,packageBytes);
  checkEncryption(pkg);verifiedContainer=true;
  writeVerifiedBytes(folder,result,CONTAINER,container);
  writeVerifiedBytes(folder,result,opf,packageBytes);
  long remaining=TEXT_DISK_BYTES-container.length-packageBytes.length;
  Set<String> required=new LinkedHashSet<>(), documentPaths=new HashSet<>(), cssPaths=new HashSet<>();
  Set<String> directories=new LinkedHashSet<>(pkg.nav);
  for(ManifestItem m:pkg.items.values()){
   if(m.html()||isHtmlName(m.path))documentPaths.add(m.path);
   if(m.mime.equals("text/css"))cssPaths.add(m.path);
  }
  Set<String> uniqueSpine=new HashSet<>();
  for(String id:pkg.spine){
   ManifestItem item=pkg.items.get(id);
   if(item==null){
    if((firstLinearOnly&&!required.isEmpty())||target!=null)continue;
    throw new IOException("EPUB 阅读顺序引用不存在："+id);
   }
   ManifestItem resolved=spineDocument(pkg,item);
   if(resolved==null){
    if((firstLinearOnly&&!required.isEmpty())||target!=null)continue;
    throw new IOException("EPUB 缺少阅读资源："+item.path);
   }
   String path=resolved.path;
   if(uniqueSpine.add(path)&&spinePaths!=null)spinePaths.add(path);
   if(target!=null?target.equals(path):!firstLinearOnly||required.isEmpty())required.add(path);
   if(firstLinearOnly&&spinePaths==null)break;
  }
  if(target!=null&&required.isEmpty())throw new IOException("目标不在 EPUB 阅读顺序中");
  ManifestItem ncx=pkg.items.get(pkg.ncx);
  if(ncx!=null)directories.add(ncx.path);

  final Set<String> notes=new LinkedHashSet<>(), sheets=new LinkedHashSet<>();
  // A random-access request must never inflate another linear chapter
  // merely because it is linked. Keep separate, non-linear note documents.
  if(target!=null)documentPaths.removeAll(uniqueSpine);
  // Evaluate the actual eligible resources, not other linear chapters or
  // notes disabled by the first-section preview policy.
  boolean mayDiscover=(!firstLinearOnly&&documentPaths.stream().anyMatch(p->!required.contains(p)&&entries.containsKey(p)))
   ||cssPaths.stream().anyMatch(p->!required.contains(p)&&entries.containsKey(p))
   ||entries.keySet().stream().anyMatch(p->!required.contains(p)&&p.toLowerCase(Locale.ROOT).endsWith(".css"));
  // Scratch buffers belong to this staging operation (not to a shared ZIP
  // handle). Reuse them across entries; every entry still has its own CRC.
  final byte[] copyBuffer=new byte[65536];
  final char[] linkBuffer=mayDiscover?new char[32768]:null;
  for(String path:required){
   ZipEntry item=entries.get(path);
   if(item==null)throw new IOException("EPUB 缺少阅读资源："+path);
   if(firstLinearOnly&&item.getSize()>2*1024*1024)throw new IOException("首章超过快速打开预算");
   if(item.getSize()>TEXT_BYTES)throw new IOException("EPUB 有单个章节超过 24 MiB："+path);
   if(item.getSize()>remaining)throw new IOException("EPUB 正文解压后的临时文件超过 384 MiB");
   final File saved=writeChecked(folder,result,item,TEXT_BYTES,copyBuffer);
   remaining-=item.getSize();
   if(mayDiscover&&(target!=null||documentPaths.contains(path)))
    discoverLinks(saved,path,required,firstLinearOnly?Collections.emptySet():documentPaths,cssPaths,notes,sheets,linkBuffer);
  }

  // The TOC and external notes/styles are enhancement resources. A bad or
  // oversized TOC may fall back to the other TOC or the section headings.
  long optional=Math.min(remaining,firstLinearOnly?2L*1024*1024:24L*1024*1024);
  for(Set<String> group:Arrays.asList(directories,notes,sheets)){
   int perFile=group==directories?12*1024*1024:group==notes?4*1024*1024:256*1024;
   for(String path:group){
    ZipEntry e=entries.get(path);
    if(result.containsKey(path)||e==null||e.getSize()>optional||e.getSize()>perFile)continue;
    try{
     writeChecked(folder,result,e,perFile,copyBuffer);optional-=e.getSize();
    }catch(IOException ignored){/* Optional resources never discard valid spine text. */ }
   }
  }
  return result;
 }

 private static boolean isHtmlName(String path){
  String lower=path.toLowerCase(Locale.ROOT);
  return lower.endsWith(".xhtml")||lower.endsWith(".html")||lower.endsWith(".htm");
 }

 // Resolve an OPF fallback to a readable document without looping when the
 // publication contains a broken fallback chain. Keep readable legacy MIME.
 private ManifestItem spineDocument(PackageData pkg,ManifestItem first){
  if((first.html()||isHtmlName(first.path))&&entries.containsKey(first.path))return first;
  ManifestItem at=first;
  Set<String> visited=new HashSet<>();
  while(at.fallback!=null&&visited.size()<64&&visited.add(at.fallback)){
   at=pkg.items.get(at.fallback);
   if(at==null)break;
   if((at.html()||isHtmlName(at.path))&&entries.containsKey(at.path))return at;
  }
  return first;
 }

 private void discoverLinks(File file,String path,Set<String> required,Set<String> docs,
                            Set<String> css,Set<String> notes,Set<String> sheets,char[] buffer)throws IOException{
  // Keep only a possible tag at the chunk boundary; tag length itself is
  // capped. The scan never needs a second whole-chapter byte array.
  try(BufferedInputStream bytes=new BufferedInputStream(new FileInputStream(file))){
   bytes.mark(4);
   int a=bytes.read(), b=bytes.read(), c=bytes.read(), d=bytes.read();
   bytes.reset();
   java.nio.charset.Charset encoding=(a==0xff&&b==0xfe||a==0xfe&&b==0xff)?StandardCharsets.UTF_16:
     a==0&&b==60&&c==0&&d>0?StandardCharsets.UTF_16BE:
     a==60&&b==0&&c>0&&d==0?StandardCharsets.UTF_16LE:StandardCharsets.UTF_8;
   try(Reader in=new InputStreamReader(bytes,encoding)){
    String carry="";
    for(int n;(n=in.read(buffer))!=-1;){
     if(n==0)continue;
     String chunk=carry+new String(buffer,0,n);
     int lt=chunk.lastIndexOf('<'), gt=chunk.lastIndexOf('>');
     int stop=lt>gt&&chunk.length()-lt<=8194?lt:chunk.length();
     Matcher tag=LINK_TAG.matcher(chunk).region(0,stop);
     while(tag.find()){
      Matcher href=HREF.matcher(tag.group());
      if(!href.find())continue;
      String to=resolve(path,matched(href).replace("&amp;","&"));
      if(to==null||required.contains(to))continue;
      if(tag.group(1).equalsIgnoreCase("a")){
       if(docs.contains(to))notes.add(to);
      }else{
       Matcher rel=REL.matcher(tag.group());
       if(rel.find()&&Arrays.asList(matched(rel).toLowerCase(Locale.ROOT).split("\\s+")).contains("stylesheet")&&
          (css.contains(to)||to.toLowerCase(Locale.ROOT).endsWith(".css")))sheets.add(to);
      }
     }
     carry=chunk.substring(stop);
    }
   }
  }
 }

 private void writeVerifiedBytes(File folder,Map<String,Integer> files,String name,byte[] bytes)throws IOException{
  if(files.containsKey(name))return;
  int index=files.size();
  File file=new File(folder,Integer.toString(index));
  try(OutputStream out=new BufferedOutputStream(new FileOutputStream(file))){
   out.write(bytes);
  }catch(IOException e){
   file.delete();
   throw e;
  }
  files.put(name,index);
 }

 private File writeChecked(File folder,Map<String,Integer> files,ZipEntry entry,int max,byte[] buffer)throws IOException{
  Integer existing=files.get(entry.getName());
  if(existing!=null)return new File(folder,Integer.toString(existing));
  int index=files.size();
  File file=new File(folder,Integer.toString(index));
  try(OutputStream out=new BufferedOutputStream(new FileOutputStream(file))){
   copyChecked(entry,max,out,buffer);
  }catch(IOException e){
   file.delete();
   throw e;
  }
  files.put(entry.getName(),index);
  return file;
 }

 private void copyChecked(ZipEntry entry,int max,OutputStream out,byte[] data)throws IOException{
  long declared=entry.getSize(),count=0;
  if(declared<0||declared>max)throw new IOException("EPUB 单项资源超出限制");
  CRC32 crc=new CRC32();
  try(InputStream in=zip.getInputStream(entry)){
   for(int n;(n=in.read(data))!=-1;){
    if(n==0)continue;
    count+=n;
    if(count>declared)throw new IOException("EPUB 资源尺寸不一致");
    crc.update(data,0,n);out.write(data,0,n);
   }
  }
  if(count!=declared)throw new IOException("EPUB 资源尺寸不一致");
  if(crc.getValue()!=entry.getCrc())throw new IOException("EPUB 资源校验失败");
 }

 byte[] resource(String path)throws IOException{
  if(path==null||!validPath(path))throw new IOException("EPUB 资源路径异常");
  checkContainer();
  if(obfuscatedFonts.contains(path))return null;
  ZipEntry entry=entries.get(path);
  if(entry!=null&&entry.getSize()>RESOURCE_BYTES)throw new IOException("EPUB 单项资源超过 32 MiB："+path);
  return entry==null?null:read(entry,RESOURCE_BYTES);
 }

 private byte[] read(ZipEntry entry,int max)throws IOException{
  long declared=entry.getSize();
  if(declared<0||declared>max)throw new IOException("EPUB 单项资源或文本总量超出限制");
  byte[] data=new byte[(int)declared];CRC32 crc=new CRC32();
  try(InputStream in=zip.getInputStream(entry)){
   int pos=0;
   while(pos<data.length){
    int got=in.read(data,pos,data.length-pos);
    if(got<0)throw new IOException("EPUB 资源尺寸不一致");
    if(got==0)continue;
    crc.update(data,pos,got);pos+=got;
   }
   if(in.read()!=-1)throw new IOException("EPUB 资源尺寸不一致");
  }
  if(crc.getValue()!=entry.getCrc())throw new IOException("EPUB 资源校验失败");
  return data;
 }

 @Override public void close()throws IOException{zip.close();}
}
