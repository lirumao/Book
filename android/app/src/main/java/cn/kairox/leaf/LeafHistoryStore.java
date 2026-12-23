package cn.kairox.leaf;

import android.content.Context;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.DatabaseUtils;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.os.Handler;
import android.os.Looper;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Private process-local serial ledger. Generations are selected by the atomic state file,
 * never by 'newest DB' heuristics. No DB or original archive is deleted when a write fails. */
final class LeafHistoryStore extends SQLiteOpenHelper {
  private static final ExecutorService lane = Executors.newSingleThreadExecutor();
  private static final Handler ui = new Handler(Looper.getMainLooper());
  private static LeafHistoryStore active;
  private static String current;
  private static final int META_MAX = 32_000_000; // Same cap as .leaf v1 metadata.
  private static final class ArchiveTooLarge extends IllegalStateException {}
  static final String VALID_COLUMNS =
      "k,id,day,hour,t,ms,a,b,tzOffsetMs,visit,segment";
  private LeafHistoryStore(Context ctx,String name) {
    super(ctx.getApplicationContext(),name,null,1, corrupt -> { throw new android.database.sqlite.SQLiteDatabaseCorruptException("阅读历史损坏；已停止写入，原数据库未删除"); });
  }
  @Override public void onCreate(SQLiteDatabase d) {
    d.execSQL("CREATE TABLE history_meta(one INTEGER PRIMARY KEY CHECK(one=1),revision INTEGER NOT NULL,raw_count INTEGER NOT NULL,valid_count INTEGER NOT NULL,sealed INTEGER NOT NULL)");
    d.execSQL("INSERT INTO history_meta VALUES(1,?,0,0,0)",new Object[]{new SecureRandom().nextLong() & 0xffffffffffffffL});
    d.execSQL("CREATE TABLE history_raw(rid INTEGER PRIMARY KEY AUTOINCREMENT, payload TEXT NOT NULL,live_key TEXT UNIQUE,sig TEXT,k TEXT,id TEXT,day TEXT,hour INTEGER,t INTEGER,ms INTEGER,a INTEGER,b INTEGER,tzOffsetMs INTEGER,visit TEXT,segment TEXT)");
    d.execSQL("CREATE INDEX raw_accepted ON history_raw(k,sig,rid)");
    d.execSQL("CREATE TABLE stats_valid(rid INTEGER PRIMARY KEY,k TEXT UNIQUE NOT NULL,id TEXT NOT NULL,day TEXT NOT NULL,hour INTEGER NOT NULL,t INTEGER NOT NULL,ms INTEGER NOT NULL,a INTEGER NOT NULL,b INTEGER NOT NULL,tzOffsetMs INTEGER,visit TEXT,segment TEXT)");
    for(String[] x : new String[][]{{"history_raw","raw_count"},{"stats_valid","valid_count"}}){
      d.execSQL("CREATE TRIGGER "+x[0]+"_ai AFTER INSERT ON "+x[0]+" BEGIN UPDATE history_meta SET "+x[1]+"="+x[1]+"+1 WHERE one=1; END");
      d.execSQL("CREATE TRIGGER "+x[0]+"_ad AFTER DELETE ON "+x[0]+" BEGIN UPDATE history_meta SET "+x[1]+"="+x[1]+"-1 WHERE one=1; END");
    }
    LeafStatsQueries.create(d);
  }
  @Override public void onUpgrade(SQLiteDatabase db,int a,int b){
    throw new IllegalStateException("Unsupported history schema: "+a+" -> "+b);
  }
  static long revision(SQLiteDatabase d){
    return DatabaseUtils.longForQuery(d,"SELECT revision FROM history_meta WHERE one=1",null);
  }
  private static void bump(SQLiteDatabase d){d.execSQL("UPDATE history_meta SET revision=revision+1 WHERE one=1");}
  /** Normal automatic corruption handler deletes corrupt DBs. Refuse destructive recovery. */
  private static void verifyName(String g){if(g==null||!g.matches("h[0-9a-f]{32}")) throw new IllegalArgumentException("Invalid history identity");}
  private static SQLiteDatabase conn(Context ctx,String g,boolean create){
    verifyName(g);
    String name="leaf-reading-"+g+".db";
    if(create && ctx.getDatabasePath(name).exists())throw new IllegalStateException("Duplicate staging id");
    if(!create && !ctx.getDatabasePath(name).isFile())throw new IllegalStateException("History database is missing");
    if(active==null||!g.equals(current)){
      if(active!=null){active.close();active=null;current=null;}
      active=new LeafHistoryStore(ctx,name); current=g;
    }
    return active.getWritableDatabase();
  }
  static MethodChannel attach(Context ctx,BinaryMessenger bus){
    Context app=ctx.getApplicationContext();
    MethodChannel ch=new MethodChannel(bus,"leaf/history.v1");
    ch.setMethodCallHandler((call,result)->{
      if(!(call.arguments instanceof Map)){result.error("HISTORY","Bad arguments",null);return;}
      Map<?,?> p=(Map<?,?>)call.arguments;
      lane.execute(()->{
        try{
          Object out=dispatch(app,call.method,p);
          ui.post(()->result.success(out));
        }catch(Exception e){
          String msg=e.getMessage();
          final String code=e instanceof ArchiveTooLarge?"HISTORY_V1_LIMIT":"HISTORY";
          ui.post(()->result.error(code,msg==null?"History operation failed":msg,null));
        }
      });
    });
    return ch;
  }
  static Object dispatch(Context ctx,String op,Map<?,?> p)throws Exception{
    String g=(String)p.get("generation");
    if("prune".equals(op)){
      verifyName(g);
      String prev=(String)p.get("previous");
      if(prev!=null)verifyName(prev);
      // Run only after successful boot/commit. Retain active and previous committed roots.
      for(String name:ctx.databaseList()){
        if(!name.matches("leaf-reading-h[0-9a-f]{32}\\.db"))continue;
        String id=name.substring("leaf-reading-".length(),name.length()-3);
        if(id.equals(g)||id.equals(prev))continue;
        if(id.equals(current)&&active!=null){active.close();active=null;current=null;}
        ctx.deleteDatabase(name);
      }
      return null;
    }
    SQLiteDatabase d=conn(ctx,g,op.equals("create"));
    if(op.equals("create"))return null;
    boolean sealed=DatabaseUtils.longForQuery(d,"SELECT sealed FROM history_meta",null)==1L;
    if(!sealed&&!op.equals("ingest")&&!op.equals("seal"))throw new IllegalStateException("History not sealed");
    if(sealed&&(op.equals("ingest")||op.equals("seal")))throw new IllegalStateException("Staging already published");
    if(op.equals("revision"))return revision(d);
    if(op.equals("query")){
      Map<?,?> args=(Map<?,?>)p.get("args");
      expect(d,args);
      return LeafStatsQueries.query(d,(String)p.get("kind"),args);
    }
    if(op.equals("export"))return exportV1(d,(String)p.get("prefix"));
    d.beginTransaction();
    try{
      expect(d,p);
      Object out;
      switch(op){
        case "ingest": case "pulse":
          apply(d,(List<?>)p.get("batch"),op.equals("pulse"));bump(d);out=revision(d);break;
        case "impact": case "delete":{
          Set<Long> refs=new LinkedHashSet<>();for(Object o:(List<?>)p.get("refs"))refs.add(((Number)o).longValue());
          if(refs.isEmpty())throw new IllegalArgumentException("No events selected");
          Set<String> dirty=new LinkedHashSet<>();
          int impact=0; boolean all=Boolean.TRUE.equals(p.get("allCopies"));
          for(long ref:refs){
            String[] bind={String.valueOf(ref)};
            String key;
            try(Cursor c=d.rawQuery("SELECT k FROM stats_valid WHERE rid=?",bind)){
              if(!c.moveToFirst())throw new IllegalStateException("Selection changed");
              key=c.getString(0);dirty.add(key);
            }
            String predicate=all?"k=? AND sig IS NOT NULL":"rid=?";
            String[] selected=all?new String[]{key}:bind;
            long n=DatabaseUtils.longForQuery(d,"SELECT COUNT(*) FROM history_raw WHERE "+predicate,selected);
            if(n<1 || n>Integer.MAX_VALUE-impact)throw new IllegalStateException("Selection changed");
            impact+=(int)n;
            if(op.equals("delete") && d.delete("history_raw",predicate,selected)!=n)throw new IllegalStateException("Selection changed");
          }
          if(op.equals("delete")){for(String key:dirty)project(d,key);bump(d);out=revision(d);}else{out=impact;}
          break;
        }
        case "seal":
          d.execSQL("UPDATE history_meta SET sealed=1 WHERE one=1");bump(d);out=revision(d);break;
        default: throw new IllegalArgumentException("Unknown history operation");
      }
      d.setTransactionSuccessful();return out;
    }finally{d.endTransaction();}
  }
  private static void expect(SQLiteDatabase d,Map<?,?> p){
    if(p.get("rev") instanceof Number && ((Number)p.get("rev")).longValue()!=revision(d))
      throw new IllegalStateException("History changed; refresh");
  }
  private static void project(SQLiteDatabase d,String k){
    d.delete("stats_valid","k=?",new String[]{k});
    // All individual row validation and signature formation is by Dart's readingRows rules.
    // MIN(rid) = first acceptable raw observation. Different valid signatures cancel the group.
    d.execSQL("INSERT INTO stats_valid(rid,"+VALID_COLUMNS+") SELECT rid,"+VALID_COLUMNS
       +" FROM history_raw WHERE rid=(SELECT MIN(rid) FROM history_raw WHERE k=? AND sig IS NOT NULL"
       +" GROUP BY k HAVING MIN(sig)=MAX(sig))",new Object[]{k});
  }
  private static void bind(ContentValues v,String key,Object x){
    if(x==null)v.putNull(key);
    else if(x instanceof Number)v.put(key,((Number)x).longValue());
    else v.put(key,x.toString());
  }
  private static void apply(SQLiteDatabase d,List<?> batch,boolean live){
    if(batch==null||batch.size()>256)throw new IllegalArgumentException("History batch limit");
    Set<String> dirty=new LinkedHashSet<>();
    for(Object o:batch){
      Map<?,?> item=(Map<?,?>)o;ContentValues v=new ContentValues();
      v.put("payload",(String)item.get("payload"));Map<?,?> row=(Map<?,?>)item.get("row");
      String k=null;
      if(row!=null){
        for(String col:VALID_COLUMNS.split(","))bind(v,col,row.get(col));
        k=(String)row.get("k");v.put("sig",(String)item.get("sig"));dirty.add(k);
      }
      if(live){
        if(k==null)throw new IllegalStateException("Invalid measured event");
        String[] key={k};v.put("live_key",k);
        // Session.pulse can extend its most recent measurement; upsert an absolute snapshot.
        // Ignore retries of older samples; never merge an unrelated imported row on k alone.
        try(Cursor c=d.rawQuery("SELECT rid,ms FROM history_raw WHERE live_key=?",key)){
          if(c.moveToFirst()){
            if(((Number)row.get("ms")).longValue()>=c.getLong(1))
              d.update("history_raw",v,"rid=?",new String[]{c.getString(0)});
            continue;
          }
        }
      }
      d.insertOrThrow("history_raw",null,v);
    }
    for(String k:dirty)project(d,k);
  }
  private static byte[] exportV1(SQLiteDatabase d,String prefix){
    if(prefix==null || !prefix.endsWith("\"events\":["))throw new IllegalArgumentException("Invalid archive header");
    ByteArrayOutputStream out=new ByteArrayOutputStream();
    WritePart w=new WritePart(out);w.add(prefix);
    try(Cursor c=d.rawQuery("SELECT payload FROM history_raw ORDER BY rid",null)){
      boolean first=true;while(c.moveToNext()){if(!first)w.add(",");w.add(c.getString(0));first=false;}
    }
    w.add("]}");return out.toByteArray();
  }
  private static final class WritePart{
    final ByteArrayOutputStream out;WritePart(ByteArrayOutputStream v){out=v;}
    void add(String s){
      byte[] b=s.getBytes(StandardCharsets.UTF_8);
      if(b.length>META_MAX-out.size())throw new ArchiveTooLarge();
      out.write(b,0,b.length);
    }
  }
}
