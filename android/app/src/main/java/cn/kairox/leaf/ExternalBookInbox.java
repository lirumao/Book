package cn.kairox.leaf;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.function.Supplier;

/** Process-scoped handoff; stores metadata only, never URI grants or book bytes. */
final class ExternalBookInbox<T> {
 private final Executor executor;
 private final int limit;
 private final ArrayDeque<T> ready=new ArrayDeque<>();
 private int outstanding;
 private boolean overflow;
 private Object owner;
 private Runnable notify;

 ExternalBookInbox(Executor executor,int limit){this.executor=executor;this.limit=limit;}

 boolean offer(Supplier<T> producer){
  synchronized(this){
   if(outstanding>=limit){overflow=true;return false;}
   outstanding++;
  }
  executor.execute(()->{
   T entry=producer.get();
   Runnable listener;
   synchronized(this){ready.addLast(entry);listener=notify;}
   if(listener!=null)listener.run();
  });
  return true;
 }

 void overflow(){
  Runnable listener;
  synchronized(this){overflow=true;listener=notify;}
  if(listener!=null)listener.run();
 }

 synchronized void attach(Object token,Runnable listener){owner=token;notify=listener;}
 synchronized void detach(Object token){if(owner==token){owner=null;notify=null;}}

 synchronized List<T> drain(T overflowNotice){
  List<T> batch=new ArrayList<>(ready);
  outstanding-=ready.size();
  ready.clear();
  if(overflow){batch.add(overflowNotice);overflow=false;}
  return batch;
 }
}
