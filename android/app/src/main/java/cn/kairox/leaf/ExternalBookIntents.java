package cn.kairox.leaf;

import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import java.io.*;
import java.util.*;
import java.util.concurrent.Executors;

final class ExternalBookIntents {
 private static final long MAX_BATCH_BYTES=512L*1024*1024;
 private static final int PER_INTENT=8;
 private static final ExternalBookInbox<List<Map<String,Object>>> inbox=new ExternalBookInbox<>(
  Executors.newSingleThreadExecutor(job->new Thread(job,"leaf-external-files")),2);

 static void attach(Object token,Runnable hint){inbox.attach(token,hint);}
 static void detach(Object token){inbox.detach(token);}
 static List<Map<String,Object>> drain(){
  List<Map<String,Object>> result=new ArrayList<>();
  Map<String,Map<String,Object>> seen=new HashMap<>();
  for(List<Map<String,Object>> batch:inbox.drain(Collections.singletonList(
      error("分享的文件","待导入文件过多，每次最多接收 8 个，请稍后再次分享其余文件。")))){
   for(Map<String,Object> book:batch){
    String id=(String)book.get("id");
    if(id==null){result.add(book);continue;}
    Map<String,Object> previous=seen.putIfAbsent(id,book);
    if(previous==null)result.add(book);
    else if(Boolean.TRUE.equals(book.get("open")))previous.put("open",true);
   }
  }
  return result;
 }

 static void accept(Context c,Intent intent){
  if(intent==null)return;
  String action=intent.getAction();
  if(!Intent.ACTION_VIEW.equals(action)&&!Intent.ACTION_SEND.equals(action)&&!Intent.ACTION_SEND_MULTIPLE.equals(action))return;
  final boolean view=Intent.ACTION_VIEW.equals(action);
  final Context app=c.getApplicationContext();
  final String fallback=intent.getType();
  final LinkedHashSet<Uri> list=new LinkedHashSet<>();
  try{
   if(Intent.ACTION_VIEW.equals(action))consider(list,intent.getData());
   else{
    Bundle extras=intent.getExtras();
    Object supplied=extras==null?null:extras.get(Intent.EXTRA_STREAM);
    if(supplied instanceof Uri)consider(list,(Uri)supplied);
    if(supplied instanceof List<?>){
     for(Object item:(List<?>)supplied){
      if(item instanceof Uri)consider(list,(Uri)item);
      if(list.size()>PER_INTENT)break;
     }
    }
   }
   ClipData clip=intent.getClipData();
   if(clip!=null)for(int i=0;i<clip.getItemCount()&&list.size()<=PER_INTENT;i++)
    consider(list,clip.getItemAt(i).getUri());
  }catch(RuntimeException malformed){
   offerError("无法读取分享的文件");
   return;
  }
  if(list.isEmpty()){offerError("请选择由文件应用分享的 EPUB、PDF 或 TXT 文件");return;}
  final List<Uri> accepted=new ArrayList<>(PER_INTENT);
  for(Uri uri:list){if(accepted.size()==(view?1:PER_INTENT))break;accepted.add(uri);}
  if(!inbox.offer(()->{
   List<Map<String,Object>> outcome=new ArrayList<>();
   Set<String> seen=new HashSet<>();
   final Budget usage=new Budget();
   for(Uri uri:accepted){
    Map<String,Object> book=ingest(app,uri,fallback,usage);
    String id=(String)book.get("id");
    if(id==null||seen.add(id)){
     if(id!=null&&view)book.put("open",true);
     outcome.add(book);
    }
   }
   return outcome;
  })||!view&&list.size()>PER_INTENT)inbox.overflow();
 }

 private static void consider(Set<Uri> list,Uri uri){
  if(uri!=null&&"content".equals(uri.getScheme())&&uri.isHierarchical()&&
     uri.getAuthority()!=null&&uri.toString().length()<=8192)list.add(uri);
 }

 private static void offerError(String detail){
  if(!inbox.offer(()->Collections.singletonList(error("分享的文件",detail))))inbox.overflow();
 }

 private static final class Budget {
  long remaining=MAX_BATCH_BYTES;
  InputStream guard(InputStream stream){
   if(stream==null)return null;
   return new FilterInputStream(stream){
    private int count(int bytes)throws IOException{
     if(bytes>0&&((remaining-=bytes)<0))throw new IOException("本次分享超过 512 MiB，请分批导入。");
     return bytes;
    }
    @Override public int read()throws IOException{
     int item=in.read();if(item>=0)count(1);return item;
    }
    @Override public int read(byte[] bytes,int off,int len)throws IOException{
     return count(in.read(bytes,off,len));
    }
   };
  }
 }
 private static Map<String,Object> ingest(Context app,Uri uri,String fallback,Budget usage){
  String name="分享的文件";
   try{
   if(usage.remaining<=0)return error(name,"本次分享超过 512 MiB，请分批导入。");
   try(Cursor cur=app.getContentResolver().query(uri,
       new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
    if(cur!=null&&cur.moveToFirst()&&cur.getColumnCount()>0&&cur.getString(0)!=null)
     name=clean(cur.getString(0));
   }catch(RuntimeException noName){/* Some providers only implement streamed content. */}
   String ext=BookDocumentType.extension(name);
   String pathExt=BookDocumentType.extension(uri.getLastPathSegment());
   if("leaf".equals(ext)||"leaf".equals(pathExt))
    return error(name,"阅读档案请从应用内恢复，不能作为图书分享。");
   if(!BookDocumentType.isBook(ext)){
    String detected=null;
    try{detected=app.getContentResolver().getType(uri);}catch(RuntimeException noType){}
    ext=BookDocumentType.isBook(pathExt)?pathExt:BookDocumentType.mime(detected);
    if(ext.isEmpty())ext=BookDocumentType.mime(fallback);
   }
   // ContentResolver opens under Android's actual temporary provider grant.
   // An opaque filename/MIME may still describe an unambiguous PDF or EPUB,
   // but never assume arbitrary binary or zip data is a TXT file.
   InputStream granted=usage.guard(app.getContentResolver().openInputStream(uri));
   if(granted==null)throw new FileNotFoundException();
   final EpubArchive.Import staged;
   try(BufferedInputStream input=new BufferedInputStream(granted)){
    if(ext.isEmpty())ext=BookDocumentType.sniff(input);
    if(ext.isEmpty())return error(name,"仅支持分享 EPUB、PDF 或 TXT 图书。");
    if(!ext.equals(BookDocumentType.extension(name)))name=name+"."+ext;
    staged="epub".equals(ext)?ExternalBookFiles.epub(input,app.getFilesDir()):
       ExternalBookFiles.stage(input,app.getFilesDir(),"txt".equals(ext)?TxtDecoding.STAGING_MAX_BYTES:32_000_000);
   }
   Map<String,Object> result=new LinkedHashMap<>();
   result.put("name",name);result.put("id",staged.id);result.put("created",staged.created);
   return result;
  }catch(SecurityException denied){
   return error(name,"无法访问分享文件，请在原应用重新分享，或从书库选择文件。");
  }catch(FileNotFoundException unavailable){
   return error(name,"无法访问分享文件，请在原应用重新分享，或从书库选择文件。");
  }catch(IOException failure){
   return error(name,failure.getMessage()==null?"无法读取分享文件":failure.getMessage());
  }catch(RuntimeException invalid){
   return error(name,"无法读取分享文件，请从书库重新选择。");
  }
 }
 private static String clean(String name){
  String safe=name.replaceAll("[\\r\\n\\p{Cntrl}/\\\\]"," ").trim();
  if(safe.isEmpty())return "分享的文件";
  if(safe.length()>240){
   int cut=220;if(Character.isHighSurrogate(safe.charAt(cut-1)))cut--;
   String ext=BookDocumentType.extension(safe);
   return safe.substring(0,cut)+(ext.length()>0&&ext.length()<8?"."+ext:"");
  }
  return safe;
 }
 private static Map<String,Object> error(String name,String detail){
  Map<String,Object> result=new LinkedHashMap<>();
  result.put("name",name);result.put("error",detail);
  return result;
 }
}
