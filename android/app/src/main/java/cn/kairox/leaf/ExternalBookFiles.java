package cn.kairox.leaf;

import java.io.*;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/** Source files remain content-addressed across SAF and Android share handoff. */
final class ExternalBookFiles {
 private ExternalBookFiles(){}
 // Both Android ingest paths use this lock around EPUB staging. Flutter only
 // receives a newly staged identifier once the input stream and rename finish.
 static synchronized EpubArchive.Import epub(InputStream source,File folder)throws IOException{
  return EpubArchive.stage(source,folder);
 }
 static EpubArchive.Import stage(InputStream source,File folder,long cap)throws IOException{
  if(source==null)throw new IOException("文件不可读或分享权限已失效");
  File temp=null;
  try(InputStream in=source){
   temp=File.createTempFile(".leaf-import-",".tmp",folder);
   final MessageDigest hash;
   try{hash=MessageDigest.getInstance("SHA-256");}
   catch(NoSuchAlgorithmException unavailable){throw new IOException(unavailable);}
   try(FileOutputStream out=new FileOutputStream(temp)){
    byte[] chunk=new byte[65536];long total=0;
    for(int read;(read=in.read(chunk))!=-1;){
     if(read==0)continue;
     total+=read;
     if(total>cap)throw new IOException("文件超过当前格式容量限制");
     hash.update(chunk,0,read);
     out.write(chunk,0,read);
    }
    if(total==0)throw new IOException("文件为空");
    out.getFD().sync();
   }
   StringBuilder id=new StringBuilder(64);
   for(byte b:hash.digest()){
    id.append(Character.forDigit((b&255)>>>4,16));
    id.append(Character.forDigit(b&15,16));
   }
   synchronized(ExternalBookFiles.class){
    File destination=new File(folder,id.toString());
    if(destination.isFile())return new EpubArchive.Import(id.toString(),false);
    if(!temp.renameTo(destination))throw new IOException("无法保存图书，请检查可用空间");
   }
   return new EpubArchive.Import(id.toString(),true);
  }finally{if(temp!=null&&temp.exists())temp.delete();}
 }
}
