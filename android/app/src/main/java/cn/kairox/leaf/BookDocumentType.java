package cn.kairox.leaf;

import java.io.BufferedInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

final class BookDocumentType {
 private static final byte[] PDF="%PDF-".getBytes(StandardCharsets.US_ASCII);
 private static final byte[] MIME_NAME="mimetype".getBytes(StandardCharsets.US_ASCII);
 private static final byte[] EPUB_MIME="application/epub+zip".getBytes(StandardCharsets.US_ASCII);

 static String extension(String name){
  if(name==null)return "";
  int dot=name.lastIndexOf('.');
  return dot<0?"":name.substring(dot+1).toLowerCase(Locale.ROOT);
 }
 static boolean isBook(String ext){return ext.equals("epub")||ext.equals("pdf")||ext.equals("txt");}
 static String mime(String type){
  if(type==null)return "";
  switch(type.split(";",2)[0].trim().toLowerCase(Locale.ROOT)){
   case "application/epub+zip":
   case "application/x-epub+zip":
   case "application/x-epub":return "epub";
   case "application/pdf":
   case "application/x-pdf":return "pdf";
   case "text/plain":return "txt";
   default:return "";
  }
 }

 /** Identify only unambiguous formats when a provider says "generic data". */
 static String sniff(BufferedInputStream input)throws IOException{
  byte[] head=new byte[1024];int length=0;
  input.mark(head.length);
  try{
   while(length<head.length){
    int n=input.read(head,length,head.length-length);
    if(n<=0)break;
    length+=n;
   }
  }finally{input.reset();}
  // PDF's magic header is normally first; leading compatibility bytes may
  // precede it. The platform renderer still validates the actual document.
  for(int i=0;i<=length-PDF.length;i++)if(matches(head,length,i,PDF))return "pdf";
  // EPUB OCF: first local ZIP entry is a stored, unencrypted mimetype file
  // with no extra field. Reject a generic zip with arbitrary payload.
  if(length>=30&&head[0]=='P'&&head[1]=='K'&&head[2]==3&&head[3]==4&&
     (head[6]&1)==0&&u16(head,8)==0&&u16(head,26)==MIME_NAME.length&&u16(head,28)==0&&
     matches(head,length,30,MIME_NAME)&&matches(head,length,30+MIME_NAME.length,EPUB_MIME))return "epub";
  return "";
 }
 private static int u16(byte[] bytes,int i){return (bytes[i]&255)|((bytes[i+1]&255)<<8);}
 private static boolean matches(byte[] input,int length,int from,byte[] expected){
  if(from+expected.length>length)return false;
  for(int i=0;i<expected.length;i++)if(input[from+i]!=expected[i])return false;
  return true;
 }
}
