package cn.kairox.leaf;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import android.content.Intent;
import android.content.res.Configuration;
import android.net.Uri;
import android.os.Bundle;
import android.os.Build;
import android.graphics.*;
import android.graphics.pdf.PdfRenderer;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import android.database.Cursor;
import android.view.WindowManager;
import java.io.*;
import java.util.*;
import java.util.concurrent.Callable;

public class MainActivity extends FlutterActivity {
 private MethodChannel leafChannel;
 private MethodChannel historyChannel;
 private LeafSoundPlayer soundPlayer;
 private boolean immersive;
 private void applyChrome(){
  WindowInsetsControllerCompat bars=WindowCompat.getInsetsController(getWindow(),getWindow().getDecorView());
  bars.setSystemBarsBehavior(immersive ?
    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE :
    WindowInsetsControllerCompat.BEHAVIOR_DEFAULT);
  if(immersive) bars.hide(WindowInsetsCompat.Type.systemBars());
  else bars.show(WindowInsetsCompat.Type.systemBars());
 }

 private final SystemAppearanceSignal appearanceSignal=new SystemAppearanceSignal();

 private String systemAppearance(){
  String global=SystemAppearanceSignal.read(
   getApplicationContext().getResources().getConfiguration().uiMode);
  return global!=null?global:SystemAppearanceSignal.read(getResources().getConfiguration().uiMode);
 }
 private void emitAppearance(String value){
  MethodChannel channel=leafChannel;
  if(channel!=null)appearanceSignal.publish(value,
   current->channel.invokeMethod("systemAppearanceChanged",current));
 }
 @Override protected void onResume(){
  super.onResume();
  emitAppearance(systemAppearance());
 }
 @Override public void onWindowFocusChanged(boolean hasFocus){
  super.onWindowFocusChanged(hasFocus);
  if(hasFocus){
   emitAppearance(systemAppearance());
   if(immersive)getWindow().getDecorView().post(()->{if(immersive)applyChrome();});
  }
 }
 @Override public void onConfigurationChanged(Configuration configuration){
  super.onConfigurationChanged(configuration);
  // This callback receives the new configuration even when an OEM leaves
  // its application context Resources stale for the current Looper turn.
  String newAppearance=SystemAppearanceSignal.read(configuration.uiMode);
  emitAppearance(newAppearance!=null?newAppearance:systemAppearance());
 }

 @Override protected void onCreate(Bundle saved){
  super.onCreate(saved);
  WindowCompat.setDecorFitsSystemWindows(getWindow(),false);
  if(saved==null)ExternalBookIntents.accept(this,getIntent());
 }
 @Override protected void onNewIntent(Intent intent){
  super.onNewIntent(intent);
  setIntent(intent);
  ExternalBookIntents.accept(this,intent);
 }
 @Override public void cleanUpFlutterEngine(FlutterEngine engine){
  ExternalBookIntents.detach(this);
  if(historyChannel!=null){historyChannel.setMethodCallHandler(null);historyChannel=null;}
  appearanceSignal.reset();
  if(soundPlayer!=null){soundPlayer.release();soundPlayer=null;}
  if(leafChannel!=null){leafChannel.setMethodCallHandler(null);leafChannel=null;}
  super.cleanUpFlutterEngine(engine);
 }
 @Override protected void onPause(){
  if(soundPlayer!=null)soundPlayer.silence();
  super.onPause();
 }

 final NativeWorkQueues workQueues=new NativeWorkQueues();
 // Only used on the interactive READ lane. Reopening an archive for every illustration
 // would otherwise repeatedly scan its full ZIP directory.
 final LinkedHashMap<String,EpubArchive> openEpubs=new LinkedHashMap<>(4,.75f,true);
 EpubArchive epub(String id)throws IOException{
  File f=local(id);
  EpubArchive current=openEpubs.get(id);
  if(current!=null){
   if(f.isFile())return current;
   openEpubs.remove(id);current.close();
  }
  current=EpubArchive.open(f);
  openEpubs.put(id,current);
  if(openEpubs.size()>2){
   Iterator<EpubArchive> it=openEpubs.values().iterator();
   EpubArchive old=it.next();it.remove();old.close();
  }
  return current;
 }
 @Override protected void onDestroy(){
  if(soundPlayer!=null){soundPlayer.release();soundPlayer=null;}
  workQueues.close(()->{
   for(EpubArchive ebook:openEpubs.values()){
    try{ebook.close();}catch(IOException ignored){}
   }
   openEpubs.clear();
   closePdf();
  });
  super.onDestroy();
 }
 MethodChannel.Result pending;
 boolean pendingCover;
 boolean pendingFont;
 byte[] export;
 private List<String> pendingBackupFiles;
 private byte[] pendingBackupMetadata;
 // Accessed only on the FILES work lane.
 private LeafBackupArchive.Staged backupRestore;
 private String backupRestoreToken;

 private Object inspectLeaf(Uri uri,String name)throws IOException{
  InputStream input=getContentResolver().openInputStream(uri);
  if(input==null)throw new IOException("无法读取阅读备份");
  try(java.io.BufferedInputStream opened=new java.io.BufferedInputStream(input)){
   opened.mark(4);
   int a=opened.read(),b=opened.read(),c=opened.read(),d=opened.read();
   opened.reset();
   if(a!=80||b!=75||!(c==3&&d==4||c==5&&d==6))
    return Arrays.asList(name,read(opened,32000000));
   if(backupRestore!=null){backupRestore.close();backupRestore=null;backupRestoreToken=null;}
   backupRestore=LeafBackupArchive.stage(opened,getFilesDir());
   backupRestoreToken=UUID.randomUUID().toString();
   Map<String,Object> data=new LinkedHashMap<>();
   data.put("token",backupRestoreToken);
   data.put("metadata",backupRestore.metadata);
   data.put("files",backupRestore.names);
   return Arrays.asList(name,data);
  }
 }

 private Object publishLeaf(String token,boolean publish)throws IOException{
  if(token==null||!token.equals(backupRestoreToken)||backupRestore==null){
   if(!publish)return null;
   throw new IOException("备份暂存已失效，请重新选择");
  }
  LeafBackupArchive.Staged contents=backupRestore;
  backupRestore=null;backupRestoreToken=null;
  try{if(publish)contents.publish(getFilesDir());}
  finally{contents.close();}
  return true;
 }

 private Object saveFullLeaf(Uri uri,byte[] metadata,List<String> files)throws IOException{
  File temp=File.createTempFile("leaf-backup-export-",".zip",getCacheDir());
  try{
   try(FileOutputStream out=new FileOutputStream(temp)){
    LeafBackupArchive.export(getFilesDir(),out,metadata,files);
   }
   try(InputStream in=new FileInputStream(temp);OutputStream out=getContentResolver().openOutputStream(uri,"wt")){
    if(out==null)throw new IOException("无法写入备份，请检查保存位置");
    byte[] buffer=new byte[65536];
    for(int n;(n=in.read(buffer))!=-1;)out.write(buffer,0,n);
    out.flush();
   }
   return true;
  }finally{temp.delete();}
 }
 File local(String name) throws IOException{
  if(name==null||!name.matches("[a-f0-9]{64}"))throw new IOException("文件标识无效");
  return new File(getFilesDir(),name);
 }
 byte[] read(InputStream in,int limit)throws IOException{
  if(in==null)throw new IOException("文件不可读");
  try(InputStream stream=in;ByteArrayOutputStream out=new ByteArrayOutputStream()){
   byte[] b=new byte[32768];int n;
   while((n=stream.read(b))!=-1){
    if(out.size()+n>limit)throw new IOException("文件超出当前版本的容量限制");
    out.write(b,0,n);
   }return out.toByteArray();
  }
 }
 void async(NativeWorkQueues.Lane lane,MethodChannel.Result r,Callable<Object> work){
  // Flutter allows Result callbacks on any thread. Encode large image bytes
  // on the worker instead of serializing another copy on the main looper.
  if(!workQueues.submit(lane,()->{
   Object data;
   try{data=work.call();}
   catch(Exception e){r.error("io",e.getMessage(),null);return;}
   r.success(data);
  }))r.error("busy","文件操作正在进行，请稍后重试",null);
 }
 // A single native document confined to the interactive READ lane.
 private File pdfFile;
 private PdfRenderer pdfDocument;
 private void closePdf(){
  if(pdfDocument!=null){pdfDocument.close();pdfDocument=null;pdfFile=null;}
 }
 private PdfRenderer openPdf(File file)throws IOException{
  if(!file.isFile())throw new IOException("PDF 原文件不存在，请重新导入");
  if(file.equals(pdfFile)&&pdfDocument!=null)return pdfDocument;
  closePdf();
  final ParcelFileDescriptor descriptor=ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY);
  try{
   // PdfRenderer owns the descriptor after a successful constructor.
   pdfDocument=new PdfRenderer(descriptor);pdfFile=file;return pdfDocument;
  }catch(SecurityException inaccessible){
   try{descriptor.close();}catch(IOException ignored){}
   throw new IOException("PDF 有密码或不允许访问，请先用原应用解锁",inaccessible);
  }catch(IOException damaged){
   try{descriptor.close();}catch(IOException ignored){}
   throw new IOException("PDF 文件损坏，或不是可读取的 PDF",damaged);
  }catch(RuntimeException failure){
   try{descriptor.close();}catch(IOException ignored){}
   throw failure;
  }
 }
 Object pdf(File file,int index,boolean detail,Integer reqWidth,Integer reqHeight)throws IOException{
  final PdfRenderer doc=openPdf(file);
  final int count=doc.getPageCount();
  if(index<0)return count;
  if(index>=count)throw new IOException("PDF 页码超出范围");
  try(PdfRenderer.Page p=doc.openPage(index)){
   final int w=p.getWidth(),h=p.getHeight();
   if(w<1||h<1)throw new IOException("PDF 页面的尺寸无效");
   final float scale;
   if(!detail&&reqWidth!=null&&reqHeight!=null&&reqWidth>0&&reqHeight>0){
    final float maxW=Math.min(reqWidth,2400);
    final float maxH=Math.min(reqHeight,2400);
    scale=Math.min(maxW/w,maxH/h);
   }else{
    scale=(detail?2400f:1800f)/Math.max(w,h);
   }
   final Bitmap bitmap=Bitmap.createBitmap(Math.max(1,Math.round(w*scale)),Math.max(1,Math.round(h*scale)),Bitmap.Config.ARGB_8888);
   try{
    bitmap.eraseColor(Color.WHITE);
    p.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
    final ByteArrayOutputStream out=new ByteArrayOutputStream(65536);
    if(!bitmap.compress(Bitmap.CompressFormat.PNG,100,out))throw new IOException("无法生成 PDF 页面");
    return out.toByteArray();
   }finally{bitmap.recycle();}
  }
 }

 Object pdfTile(File file,int index,double left,double top,double right,double bottom,
                int width,int height)throws IOException{
  final PdfRenderer document=openPdf(file);
  if(index<0||index>=document.getPageCount())return null;
  try(PdfRenderer.Page page=document.openPage(index)){
   PdfTileGeometry tile=PdfTileGeometry.calculate(page.getWidth(),page.getHeight(),left,top,right,bottom,width,height);
   if(tile==null)return null;
   final Bitmap bitmap=Bitmap.createBitmap(tile.width,tile.height,Bitmap.Config.ARGB_8888);
   try{
    bitmap.eraseColor(Color.WHITE);
    Matrix matrix=new Matrix();
    matrix.setValues(new float[]{tile.xScale,0,tile.left,0,tile.yScale,tile.top,0,0,1});
    page.render(bitmap,null,matrix,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
    final ByteArrayOutputStream out=new ByteArrayOutputStream(65536);
    if(!bitmap.compress(Bitmap.CompressFormat.PNG,100,out))throw new IOException("无法生成 PDF 局部图像");
    return out.toByteArray();
   }finally{bitmap.recycle();}
  }
 }

 @android.annotation.TargetApi(35)
 Object pdfSearchChunk(File file,int start,String query)throws IOException{
  if(query==null||query.isEmpty()||query.length()>512)throw new IOException("搜索文字无效");
  final PdfRenderer doc=openPdf(file);
  final int limit=doc.getPageCount();
  if(start<0||start>=limit)throw new IOException("PDF 页码超出范围");
  final int end=Math.min(start+4,limit);
  List<List<Integer>> hits=new ArrayList<>();
  for(int i=start;i<end;i++)try(PdfRenderer.Page p=doc.openPage(i)){
   final int n=p.searchText(query).size();
   if(n>0)hits.add(Arrays.asList(i,n));
  }
  Map<String,Object> result=new HashMap<>();
  result.put("next",end);result.put("hits",hits);return result;
 }
 @android.annotation.TargetApi(35)
 Object pdfSelectText(File file,int index,double x,double y,double aspect,
                      Double endX,Double endY)throws IOException{
  PdfRenderer doc=openPdf(file);
  if(index<0||index>=doc.getPageCount())return null;
  try(PdfRenderer.Page page=doc.openPage(index)){
   return PdfTextSelection.read(page,x,y,aspect,endX,endY);
  }
 }

 @android.annotation.TargetApi(35)
 Object pdfGotoAt(File file,int index,double x,double y,double aspect)throws IOException{
  if(!(x>=0&&x<=1&&y>=0&&y<=1&&aspect>0&&Double.isFinite(aspect)))return null;
  final PdfRenderer doc=openPdf(file);
  if(index<0||index>=doc.getPageCount())return null;
  try(PdfRenderer.Page p=doc.openPage(index)){
   final int w=p.getWidth(),h=p.getHeight();
   if(w<=0||h<=0)return null;
   final double imageAspect=(double)w/h;
   final double fx=Math.min(1,imageAspect/aspect), fy=Math.min(1,aspect/imageAspect);
   final float px=(float)((x-(1-fx)/2)/fx*w),py=(float)((y-(1-fy)/2)/fy*h);
   if(px<0||py<0||px>w||py>h)return null;
   for(android.graphics.pdf.content.PdfPageGotoLinkContent link:p.getGotoLinks()){
    int target=link.getDestination().getPageNumber();
    if(target<0||target>=doc.getPageCount())continue;
    for(RectF box:link.getBounds())if(box.contains(px,py))return target;
   }
   return null;
  }
 }

 private Map<String,Object> epubTextFiles(String id,boolean firstLinearOnly)throws IOException{return epubTextFiles(id,firstLinearOnly,null);}
 private Map<String,Object> epubTextFiles(String id,boolean firstLinearOnly,String target)throws IOException{
  File folder=java.nio.file.Files.createTempDirectory(getCacheDir().toPath(),"leaf-epub-").toFile();
  try(EpubArchive archive=EpubArchive.open(local(id))){
   Map<String,Object> result=new HashMap<>();
   if(firstLinearOnly||target!=null){
    List<String> spine=new ArrayList<>();
    result.put("entries",archive.textFiles(folder,firstLinearOnly,target,spine));
    result.put("spine",spine);
   }else result.put("entries",archive.textFiles(folder));
   result.put("folder",folder.getAbsolutePath());
   return result;
  }catch(IOException|RuntimeException failure){
   clearEpubScratch(folder);
   throw failure;
  }
 }
 private void clearEpubScratch(File folder){
  File[] parts=folder.listFiles();
  if(parts!=null)for(File part:parts)part.delete();
  folder.delete();
 }
 @Override public void configureFlutterEngine(FlutterEngine engine){
  workQueues.submit(NativeWorkQueues.Lane.FILES,()->{
   long stale=System.currentTimeMillis()-24L*60*60*1000;
   File[] folders=getCacheDir().listFiles((dir,name)->name.startsWith("leaf-epub-"));
   if(folders!=null)for(File item:folders)if(item.lastModified()<stale)clearEpubScratch(item);
   File[] restores=getFilesDir().listFiles((dir,name)->name.startsWith(".leaf-restore-"));
   if(restores!=null)for(File item:restores)if(item.lastModified()<stale)clearEpubScratch(item);
   File[] exports=getCacheDir().listFiles((dir,name)->name.startsWith("leaf-backup-export-"));
   if(exports!=null)for(File item:exports)if(item.lastModified()<stale)item.delete();
   File[] stagedFonts=getCacheDir().listFiles((dir,name)->name.startsWith("leaf-font-import-"));
   if(stagedFonts!=null)for(File item:stagedFonts)if(item.lastModified()<stale)item.delete();
  });
  historyChannel=LeafHistoryStore.attach(this,engine.getDartExecutor().getBinaryMessenger());
  leafChannel=new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"leaf");
  ExternalBookIntents.attach(this,()->runOnUiThread(()->{
   if(leafChannel!=null)leafChannel.invokeMethod("externalBooksReady",null);
  }));
  leafChannel.setMethodCallHandler((c,r)->{
   switch(c.method){
    case "readerChrome": immersive=Boolean.TRUE.equals(c.arguments); applyChrome(); r.success(null); break;
    case "home":r.success(getFilesDir().getPath());break;
    case "systemAppearance":r.success(systemAppearance());break;
    case "takeExternalBooks":r.success(ExternalBookIntents.drain());break;
    case "performanceHome":
     Map<String,String> performance=new HashMap<>();
     performance.put("path",getCacheDir().getAbsolutePath());
     performance.put("fonts",android.os.Build.FINGERPRINT);
     r.success(performance);break;
    case "publishLeafBackup":case "discardLeafBackup":
     async(NativeWorkQueues.Lane.FILES,r,()->publishLeaf(c.arguments(),c.method.equals("publishLeafBackup")));break;
    case "pick":case "pickCover":case "pickFont":case "save":case "saveFullBackup":
     if(pending!=null){r.error("busy","操作进行中",null);return;}
     boolean full=c.method.equals("saveFullBackup"),save=full||c.method.equals("save");
     pending=r;pendingCover=c.method.equals("pickCover");pendingFont=c.method.equals("pickFont");
     export=save&&!full?c.argument("bytes"):null;
     pendingBackupFiles=full?c.argument("files"):null;
     pendingBackupMetadata=full?c.argument("metadata"):null;
     if(full&&(pendingBackupFiles==null||pendingBackupMetadata==null)){
      pending=null;pendingCover=false;pendingFont=false;pendingBackupFiles=null;pendingBackupMetadata=null;
      r.error("io","完整备份缺少档案或图书清单",null);break;
     }
     Intent i=new Intent(save?Intent.ACTION_CREATE_DOCUMENT:Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE);
     i.setType(full?"application/octet-stream":save?(String)c.argument("type"):pendingCover?"image/*":"*/*");if(save)i.putExtra(Intent.EXTRA_TITLE,(String)c.argument("name"));
     try{startActivityForResult(i,71);}catch(Exception e){pending=null;pendingCover=false;pendingFont=false;export=null;pendingBackupFiles=null;pendingBackupMetadata=null;r.error("io","无法打开文件管理器",null);}break;
    case "epubTextFiles":async(NativeWorkQueues.Lane.STAGE,r,()->epubTextFiles(c.arguments(),false));break;
    case "epubChapter":{
     final String id=c.argument("id"),path=c.argument("path");
     if(id==null||path==null||path.isEmpty()||path.length()>2048){r.error("epub","缺少有效章节位置",null);break;}
     async(NativeWorkQueues.Lane.SECTION,r,()->epubTextFiles(id,false,path));break;
    }
    case "epubFirstChapter":async(NativeWorkQueues.Lane.STAGE,r,()->epubTextFiles(c.arguments(),true));break;
    case "epubResource":async(NativeWorkQueues.Lane.READ,r,()->epub(c.argument("id")).resource(c.argument("path")));break;
    case "pdf":async(NativeWorkQueues.Lane.READ,r,()->pdf(local(c.argument("id")),c.argument("page"),Boolean.TRUE.equals(c.argument("detail")),c.argument("width"),c.argument("height")));break;
    case "pdfTile":
     async(NativeWorkQueues.Lane.READ,r,()->pdfTile(local(c.argument("id")),c.argument("page"),
      c.argument("left"),c.argument("top"),c.argument("right"),c.argument("bottom"),
      c.argument("width"),c.argument("height")));break;
    case "pdfSearchChunk":
     if(android.os.Build.VERSION.SDK_INT<35){r.error("unsupported","PDF 文字搜索需要 Android 15 或更新版本",null);return;}
     async(NativeWorkQueues.Lane.READ,r,()->pdfSearchChunk(local(c.argument("id")),c.argument("start"),c.argument("query")));break;
    case "pdfSelectText":
     if(android.os.Build.VERSION.SDK_INT<35){r.success(null);return;}
     async(NativeWorkQueues.Lane.READ,r,()->pdfSelectText(local(c.argument("id")),c.argument("page"),
      c.argument("x"),c.argument("y"),c.argument("aspect"),c.argument("endX"),c.argument("endY")));break;
    case "pdfGotoAt":
     if(android.os.Build.VERSION.SDK_INT<35){r.success(null);return;}
     async(NativeWorkQueues.Lane.READ,r,()->pdfGotoAt(local(c.argument("id")),c.argument("page"),
      c.argument("x"),c.argument("y"),c.argument("aspect")));break;
    case "soundPlay":{
     Map<?,?> sound=c.arguments instanceof Map?(Map<?,?>)c.arguments:null;
     if(sound!=null){
      Object pcm=sound.get("pcm");
      Object volume=sound.get("volume");
      Object key=sound.get("key");
      Object fade=sound.get("fadeMs");
      if(pcm instanceof byte[]){
       if(soundPlayer==null)soundPlayer=new LeafSoundPlayer();
       soundPlayer.play((byte[])pcm,
        volume instanceof Number?((Number)volume).floatValue():1f,
        key instanceof String?(String)key:"",
        fade instanceof Number?((Number)fade).intValue():0);
      }
     }
     r.success(null);break;
    }
    case "soundSilence":if(soundPlayer!=null)soundPlayer.silence();r.success(null);break;
    case "txtDecode":
     async(NativeWorkQueues.Lane.STAGE,r,()->TxtDecoding.decode(c.argument("bytes"),c.argument("encoding")));break;
    case "gb":async(NativeWorkQueues.Lane.STAGE,r,()->new String((byte[])c.arguments,"GB18030"));break;
    case "light":WindowManager.LayoutParams a=getWindow().getAttributes();a.screenBrightness=((Double)c.arguments).floatValue();getWindow().setAttributes(a);r.success(null);break;
    default:r.notImplemented();
   }
  });
 }
 @Override protected void onActivityResult(int req,int code,Intent data){
  super.onActivityResult(req,code,data);if(req!=71||pending==null)return;
  MethodChannel.Result r=pending;pending=null;boolean cover=pendingCover;pendingCover=false;
  boolean font=pendingFont;pendingFont=false;byte[] bytes=export;export=null;
  final List<String> backupFiles=pendingBackupFiles;pendingBackupFiles=null;
  final byte[] backupMetadata=pendingBackupMetadata;pendingBackupMetadata=null;
  if(code!=RESULT_OK||data==null||data.getData()==null){r.success(null);return;}
  Uri uri=data.getData();async(NativeWorkQueues.Lane.FILES,r,()->{
   if(cover)return read(getContentResolver().openInputStream(uri),8*1024*1024);
   if(font){
    String fontName="自定义字体";
    try(Cursor cur=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
     if(cur!=null&&cur.moveToFirst()&&cur.getString(0)!=null)fontName=cur.getString(0);
    }
    CustomFontFiles.StagedFont staged=CustomFontFiles.stage(getContentResolver().openInputStream(uri),getCacheDir());
    File stagedFile=new File(staged.path);
    try{
     if(Typeface.createFromFile(stagedFile)==null)throw new IOException("字体文件损坏或系统无法解析");
    }catch(RuntimeException invalid){
     //noinspection ResultOfMethodCallIgnored
     stagedFile.delete();
     throw new IOException("字体文件损坏或系统无法解析",invalid);
    }catch(IOException invalid){
     //noinspection ResultOfMethodCallIgnored
     stagedFile.delete();
     throw invalid;
    }
    return Arrays.asList(fontName,staged.path);
   }
   if(backupFiles!=null)return saveFullLeaf(uri,backupMetadata,backupFiles);
   if(bytes!=null){try(OutputStream o=getContentResolver().openOutputStream(uri,"wt")){o.write(bytes);}return true;}
   String name="未命名";
   try(Cursor cur=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
    if(cur!=null&&cur.moveToFirst()&&cur.getString(0)!=null)name=cur.getString(0);
   }
   if(name.toLowerCase(Locale.ROOT).endsWith(".leaf"))return inspectLeaf(uri,name);
   if(name.toLowerCase(Locale.ROOT).endsWith(".epub")){
    EpubArchive.Import imported=ExternalBookFiles.epub(getContentResolver().openInputStream(uri),getFilesDir());
    return Arrays.asList(name,imported.id,imported.created);
   }
   if(name.toLowerCase(Locale.ROOT).endsWith(".txt")){
    EpubArchive.Import imported=ExternalBookFiles.stage(getContentResolver().openInputStream(uri),getFilesDir(),TxtDecoding.STAGING_MAX_BYTES);
    return Arrays.asList(name,imported.id,imported.created);
   }
   return Arrays.asList(name,read(getContentResolver().openInputStream(uri),32000000));
  });
 }
}
