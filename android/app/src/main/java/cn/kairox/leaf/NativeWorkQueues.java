package cn.kairox.leaf;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.Semaphore;

/** Small independent FIFO lanes; a document provider cannot block reading. */
final class NativeWorkQueues {
 enum Lane {READ, STAGE, SECTION, FILES}

 private final Worker read=new Worker("leaf-read",16);
 private final Worker stage=new Worker("leaf-stage",4);
 private final Worker section=new Worker("leaf-section",3);
 private final Worker files=new Worker("leaf-files",2);
 private boolean closed;

 synchronized boolean submit(Lane lane,Runnable job){
  if(closed)return false;
  Worker worker=lane==Lane.READ?read:lane==Lane.STAGE?stage:lane==Lane.SECTION?section:files;
  if(!worker.slots.tryAcquire())return false;
  try{
   worker.executor.execute(()->{try{job.run();}finally{worker.slots.release();}});
   return true;
  }catch(RejectedExecutionException stopped){
   worker.slots.release();
   return false;
  }
 }

 // Drain accepted transfers before closing; cancelling mid-export could
 // corrupt a document the user explicitly selected. Close ZIP handles after
 // their own last reader, without waiting on SAF or the UI thread.
 synchronized void close(Runnable releaseReadResources){
  if(closed)return;
  closed=true;
  read.executor.execute(releaseReadResources);
  read.executor.shutdown();
  stage.executor.shutdown();
  section.executor.shutdown();
  files.executor.shutdown();
 }

 private static final class Worker{
  final ExecutorService executor;
  final Semaphore slots;
  Worker(String name,int capacity){
   executor=Executors.newSingleThreadExecutor(work->new Thread(work,name));
   slots=new Semaphore(capacity);
  }
 }
}
