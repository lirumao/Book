package cn.kairox.leaf;

import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Called exclusively from the history store's serial worker, in its revision-checked snapshot.
 * stats_valid is the canonical, readingRows-compatible projection, never the raw backup ledger.
 * One row per (civil day, book), maintained inside the same write transaction by triggers. */
final class LeafStatsQueries {
    private LeafStatsQueries() {}
    static void create(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE stat_day_book(day TEXT NOT NULL,id TEXT NOT NULL,ms INTEGER NOT NULL,n INTEGER NOT NULL, PRIMARY KEY(day,id)) WITHOUT ROWID");
        db.execSQL("CREATE INDEX stat_book_day ON stat_day_book(id,day)");
        db.execSQL("CREATE INDEX stat_event_day_t ON stats_valid(day,t,rid)");
        db.execSQL("CREATE INDEX stat_event_book_day_t ON stats_valid(id,day,t,rid)");
        // Ordinary SQL (no UPSERT/window-function minimum above API 26).
        String add = "INSERT OR IGNORE INTO stat_day_book(day,id,ms,n) VALUES(NEW.day,NEW.id,0,0); "
            + "UPDATE stat_day_book SET ms=ms+NEW.ms,n=n+1 WHERE day=NEW.day AND id=NEW.id; ";
        String subtract = "UPDATE stat_day_book SET ms=ms-OLD.ms,n=n-1 WHERE day=OLD.day AND id=OLD.id; "
            + "DELETE FROM stat_day_book WHERE day=OLD.day AND id=OLD.id AND n=0; ";
        db.execSQL("CREATE TRIGGER stat_day_insert AFTER INSERT ON stats_valid BEGIN "+add+"END");
        db.execSQL("CREATE TRIGGER stat_day_delete AFTER DELETE ON stats_valid BEGIN "+subtract+"END");
        db.execSQL("CREATE TRIGGER stat_day_update AFTER UPDATE OF id,day,ms ON stats_valid BEGIN "+subtract+add+"END");
    }
    private static final class Where {
        String sql=" WHERE 1=1";
        final ArrayList<String> args=new ArrayList<>();
        void add(String expression,Object value) { sql+=" AND "+expression; args.add(String.valueOf(value)); }
    }
    private static List<Map<String,Object>> select(SQLiteDatabase db,String sql,List<String> args) {
        try(Cursor cur=db.rawQuery(sql,args.toArray(new String[0]))) {
            ArrayList<Map<String,Object>> out=new ArrayList<>();
            String[] names=cur.getColumnNames();
            while(cur.moveToNext()) {
                Map<String,Object> row=new LinkedHashMap<>();
                for(int i=0;i<names.length;i++) {
                    switch(cur.getType(i)) {
                    case Cursor.FIELD_TYPE_NULL: row.put(names[i],null); break;
                    case Cursor.FIELD_TYPE_INTEGER: row.put(names[i],cur.getLong(i)); break;
                    case Cursor.FIELD_TYPE_STRING: row.put(names[i],cur.getString(i)); break;
                    default: throw new IllegalStateException("Unexpected statistics column type");
                    }
                }
                out.add(row);
            }
            return out;
        }
    }
    private static String required(Map<?,?> a,String name) {
        Object value=a.get(name);
        if(!(value instanceof String)) throw new IllegalArgumentException(name);
        return (String)value;
    }
    private static int limit(Map<?,?> a,String name,int cap) {
        Object n=a.get(name);
        if(!(n instanceof Number)||((Number)n).longValue()<1||((Number)n).longValue()>cap)
            throw new IllegalArgumentException(name);
        return ((Number)n).intValue();
    }
    static List<Map<String,Object>> query(SQLiteDatabase db,String kind,Map<?,?> a) {
        Where w=new Where();
        if(a.get("id")!=null) w.add("id=?",required(a,"id"));
        switch(kind) {
        case "scopeDays":
            return select(db,"SELECT day,SUM(ms) AS ms,COUNT(*) AS books FROM stat_day_book"+w.sql+" GROUP BY day ORDER BY day",w.args);
        case "scopeBookIds":
            return select(db,"SELECT DISTINCT id FROM stat_day_book"+w.sql+" ORDER BY id",w.args);
        case "scopedRank":
            w.add("day>=?",required(a,"low")); w.add("day<?",required(a,"high"));
            return select(db,"SELECT id,SUM(ms) AS ms FROM stat_day_book"+w.sql+" GROUP BY id ORDER BY ms DESC,id COLLATE BINARY",w.args);
        case "ledgerHours":
            w.add("day=?",required(a,"day"));
            return select(db,"SELECT hour,SUM(ms) AS ms FROM stats_valid"+w.sql+" GROUP BY hour ORDER BY hour",w.args);
        case "archiveDates":
            if(a.get("low")!=null) w.add("day>=?",required(a,"low"));
            if(a.get("high")!=null) w.add("day<?",required(a,"high"));
            if(a.get("before")!=null) w.add("day<?",required(a,"before"));
            return select(db,"SELECT DISTINCT day FROM stat_day_book"+w.sql+" ORDER BY day DESC LIMIT "+limit(a,"limit",50),w.args);
        case "historySlices": {
            // Deliberately global per date, even when the route shows only A:
            // A→B→A must not merge through B. Shadowed duplicates never surface here.
            Where rows=new Where(); rows.add("day=?",required(a,"day"));
            Object time=a.get("afterT"),rid=a.get("afterRid");
            if(time!=null||rid!=null) {
                if(!(time instanceof Number)||!(rid instanceof Number)) throw new IllegalArgumentException("cursor");
                rows.add("t>=?",time); // explicit lower bound for older SQLite query planners
                rows.sql+=" AND (t>? OR (t=? AND rid>?))"; 
                rows.args.add(time.toString());rows.args.add(time.toString());rows.args.add(rid.toString());
            }
            return select(db,"SELECT rid,k,id,day,t,ms,tzOffsetMs,hour,a,b,visit,segment FROM stats_valid"+rows.sql+" ORDER BY t,rid LIMIT "+limit(a,"limit",256),rows.args);
        }
        case "questionable":
            // Baseline's questionable count is archive-wide, including in single-book view.
            return select(db,"SELECT raw_count-valid_count AS count FROM history_meta WHERE one=1",Collections.emptyList());
        case "ledgerCoverage": {
            String id=required(a,"id");
            Object n=a.get("length");
            if(!(n instanceof Number)||((Number)n).longValue()<0) throw new IllegalArgumentException("length");
            long length=((Number)n).longValue(),last=0,count=0;
            // Same 5 s threshold as engine.coverage: group by visit and [a,b];
            // legacy records without a string visit qualify individually.
            String sql="SELECT a,b FROM (SELECT a,b FROM stats_valid WHERE id=? AND visit IS NOT NULL GROUP BY visit,a,b HAVING SUM(ms)>=5000 "
                +"UNION ALL SELECT a,b FROM stats_valid WHERE id=? AND visit IS NULL AND ms>=5000) ORDER BY a,b";
            try(Cursor c=db.rawQuery(sql,new String[]{id,id})) {
                while(c.moveToNext()) {
                    long start=c.getLong(0),end=Math.min(length,c.getLong(1));
                    count+=Math.max(0,end-Math.max(last,start)); last=Math.max(last,end);
                }
            }
            return Collections.singletonList(Collections.<String,Object>singletonMap("covered",count));
        }
        default: throw new IllegalArgumentException("Unknown statistical query");
        }
    }
}
