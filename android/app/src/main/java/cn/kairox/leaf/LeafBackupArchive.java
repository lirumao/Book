package cn.kairox.leaf;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.*;
import java.util.regex.Pattern;
import java.util.zip.*;

final class LeafBackupArchive {
 private static final byte[] MAGIC="leaf-full-v2\n".getBytes(StandardCharsets.US_ASCII);
 private static final String FORMAT="leaf-format", STATE="state.json", INDEX="checksums.tsv", ASSETS="files/";
 private static final int META_MAX=32_000_000, INDEX_MAX=3*1024*1024, ASSET_COUNT=10_000;
 private static final long BOOK_MAX=384L*1024*1024, COVER_MAX=8L*1024*1024, TOTAL_MAX=2L*1024*1024*1024;
 private static final Pattern BOOK=Pattern.compile("[a-f0-9]{64}");
 private static final Pattern COVER=Pattern.compile("[a-f0-9]{64}\\.custom-cover\\.[a-f0-9]{64}\\.png");

 static final class Staged implements Closeable{
  final File directory;
  final byte[] metadata;
  final List<String> names;
  private boolean closed;
  Staged(File directory,byte[] metadata,List<String> names){
   this.directory=directory;this.metadata=metadata;this.names=Collections.unmodifiableList(new ArrayList<>(names));
  }

  // Promote only new immutable names; never overwrite, and precheck existing
  // files before touching anything. Cross-process termination before state
  // commit can leave valid unreferenced content but cannot alter the old data.
  synchronized void publish(File originals)throws IOException{
   if(closed)throw new IOException("备份暂存已失效，请重新选择");
   for(String name:names){
    File destination=new File(originals,name);
    if(destination.exists()){
     final String present=hash(destination);
     if(!assetHash(name).equals(present))throw new IOException("本机文件与备份校验不一致，未覆盖");
    }
   }
   List<File> linked=new ArrayList<>();
   try{
    for(String name:names){
     File destination=new File(originals,name);
     if(destination.exists())continue;
     try{
      // createLink uses exclusive POSIX link; prior existence check alone
      // cannot make a rename no-clobber if another importer races us.
      Files.createLink(destination.toPath(),new File(directory,name).toPath());
      linked.add(destination);
     }catch(java.nio.file.FileAlreadyExistsException raced){
      if(!assetHash(name).equals(hash(destination)))throw new IOException("本机文件与备份校验不一致，未覆盖",raced);
     }
    }
   }catch(IOException|RuntimeException failed){
    for(File f:linked)f.delete();
    throw new IOException("无法恢复图书原文件；现有阅读档案未覆盖",failed);
   }
   close();
  }

  @Override public synchronized void close(){
   if(closed)return;closed=true;
   File[] entries=directory.listFiles();
   if(entries!=null)for(File file:entries)file.delete();
   directory.delete();
  }
 }

 static void export(File originals,OutputStream target,byte[] metadata,List<String> files)throws IOException{
  if(metadata==null||metadata.length==0||metadata.length>META_MAX||files==null||files.size()>ASSET_COUNT)
   throw new IOException("备份清单或阅读档案超过容量限制");
  long planned=metadata.length;
  Set<String> seen=new HashSet<>();
  for(String name:files){
   if(!valid(name)||!seen.add(name))throw new IOException("备份文件标识无效");
   File original=new File(originals,name);
   long size=original.length();
   if(!original.isFile()||size<1||size>limit(name)||size>TOTAL_MAX-planned)
    throw new IOException("图书原文件缺失或备份总量超过 2 GiB");
   planned+=size;
  }
  StringBuilder table=new StringBuilder();
  try(ZipOutputStream zip=new ZipOutputStream(new BufferedOutputStream(target))){
   zip.setLevel(Deflater.NO_COMPRESSION); // PDFs/EPUBs and covers are already encoded.
   add(zip,FORMAT,MAGIC);
   add(zip,STATE,metadata);
   line(table,STATE,metadata.length,hash(new ByteArrayInputStream(metadata)));
   long remaining=TOTAL_MAX-metadata.length;
   for(String name:files){
    zip.putNextEntry(new ZipEntry(ASSETS+name));
    Copy item;
    try(InputStream in=new BufferedInputStream(new FileInputStream(new File(originals,name)))){
     item=copy(in,zip,Math.min(remaining,limit(name)));
    }
    zip.closeEntry();
    if(!item.digest.equals(assetHash(name)))throw new IOException("图书或自定义封面校验失败");
    remaining-=item.bytes;
    line(table,ASSETS+name,item.bytes,item.digest);
   }
   byte[] inventory=table.toString().getBytes(StandardCharsets.US_ASCII);
   if(inventory.length>INDEX_MAX)throw new IOException("备份校验清单超过容量限制");
   add(zip,INDEX,inventory);
  }
 }

 static Staged stage(InputStream source,File originals)throws IOException{
  File scratch=Files.createTempDirectory(originals.toPath(),".leaf-restore-").toFile();
  List<String> files=new ArrayList<>();
  Staged result=null;
  try(ZipInputStream zip=new ZipInputStream(new BufferedInputStream(source))){
   if(!entry(zip,FORMAT)||!Arrays.equals(small(zip,64),MAGIC)||!entry(zip,STATE))
    throw new IOException("不是支持的完整阅读备份");
   final byte[] metadata=small(zip,META_MAX);
   if(metadata.length==0)throw new IOException("备份缺少阅读档案");
   long remaining=TOTAL_MAX-metadata.length;
   StringBuilder table=new StringBuilder();
   line(table,STATE,metadata.length,hash(new ByteArrayInputStream(metadata)));
   Set<String> seen=new HashSet<>();
   for(ZipEntry next;(next=zip.getNextEntry())!=null;){
    String path=next.getName();
    if(INDEX.equals(path)&&!next.isDirectory()){
     if(!Arrays.equals(table.toString().getBytes(StandardCharsets.US_ASCII),small(zip,INDEX_MAX))||
        zip.getNextEntry()!=null)throw new IOException("备份清单或文件校验失败");
     result=new Staged(scratch,metadata,files);
     return result;
    }
    if(!path.startsWith(ASSETS)||next.isDirectory()||files.size()>=ASSET_COUNT)
     throw new IOException("备份文件路径异常");
    String name=path.substring(ASSETS.length());
    if(!valid(name)||!seen.add(name))throw new IOException("备份包含异常路径或重复资源");
    File item=new File(scratch,name);
    final Copy copy;
    try(FileOutputStream out=new FileOutputStream(item)){
     copy=copy(zip,out,Math.min(remaining,limit(name)));
     out.getFD().sync();
    }
    if(copy.bytes==0||!copy.digest.equals(assetHash(name)))throw new IOException("备份图书或封面校验失败");
    if(COVER.matcher(name).matches())validateCover(item);
    line(table,path,copy.bytes,copy.digest);
    remaining-=copy.bytes;
    files.add(name);
   }
   throw new IOException("备份不完整：缺少校验清单");
  }catch(ZipException corrupt){throw new IOException("备份文件损坏，未恢复任何数据",corrupt);}
  finally{
   if(result==null)new Staged(scratch,new byte[0],Collections.emptyList()).close();
  }
 }

 private static boolean valid(String name){return name!=null&&(BOOK.matcher(name).matches()||COVER.matcher(name).matches());}
 private static long limit(String name){return BOOK.matcher(name).matches()?BOOK_MAX:COVER_MAX;}
 private static String assetHash(String name){return BOOK.matcher(name).matches()?name:name.substring(78,142);}
 private static boolean entry(ZipInputStream zip,String name)throws IOException{
  ZipEntry e=zip.getNextEntry();return e!=null&&!e.isDirectory()&&name.equals(e.getName());
 }
 private static void add(ZipOutputStream zip,String name,byte[] bytes)throws IOException{
  zip.putNextEntry(new ZipEntry(name));zip.write(bytes);zip.closeEntry();
 }
 private static void line(StringBuilder to,String name,long length,String digest){
  to.append(name).append('\t').append(length).append('\t').append(digest).append('\n');
 }
 private static byte[] small(InputStream input,int cap)throws IOException{
  ByteArrayOutputStream out=new ByteArrayOutputStream();
  copy(input,out,cap);return out.toByteArray();
 }
 private static String hash(File f)throws IOException{
  try(InputStream in=new BufferedInputStream(new FileInputStream(f))){return hash(in);}
 }
 private static String hash(InputStream in)throws IOException{return copy(in,null,TOTAL_MAX).digest;}
 private static class Copy{
  final long bytes;final String digest;
  Copy(long bytes,String digest){this.bytes=bytes;this.digest=digest;}
 }
 private static Copy copy(InputStream in,OutputStream out,long cap)throws IOException{
  final MessageDigest sha;
  try{sha=MessageDigest.getInstance("SHA-256");}
  catch(NoSuchAlgorithmException impossible){throw new IOException(impossible);}
  long count=0;byte[] buffer=new byte[65536];
  for(int read;(read=in.read(buffer))!=-1;){
   if(read==0)continue;
   count+=read;
   if(count>cap)throw new IOException("备份超过单项容量或 2 GiB 总容量限制");
   sha.update(buffer,0,read);
   if(out!=null)out.write(buffer,0,read);
  }
  StringBuilder result=new StringBuilder(64);
  for(byte b:sha.digest()){
   result.append(Character.forDigit((b&255)>>>4,16));
   result.append(Character.forDigit(b&15,16));
  }
  return new Copy(count,result.toString());
 }
 private static void validateCover(File item)throws IOException{
  try(DataInputStream input=new DataInputStream(new FileInputStream(item))){
   if(input.readLong()!=0x89504e470d0a1a0aL||input.readInt()!=13||input.readInt()!=0x49484452)
    throw new IOException("自定义封面格式无效");
   int width=input.readInt(),height=input.readInt();
   if(width<1||height<1||width>540||height>810)throw new IOException("自定义封面尺寸超出限制");
  }
 }
}
