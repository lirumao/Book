package cn.kairox.leaf;

import android.annotation.TargetApi;
import android.graphics.Point;
import android.graphics.RectF;
import android.graphics.pdf.PdfRenderer;
import android.graphics.pdf.content.PdfPageTextContent;
import android.graphics.pdf.models.selection.PageSelection;
import android.graphics.pdf.models.selection.SelectionBoundary;
import java.io.IOException;
import java.util.*;

@TargetApi(35)
final class PdfTextSelection {
 private static final int MAX_UNITS=64_000,MAX_BOXES=512;
 static Map<String,Object> read(PdfRenderer.Page page,double x,double y,
     double aspect,Double endX,Double endY)throws IOException{
  if((endX==null)!=(endY==null))return null;
  PdfPageGeometry geometry=PdfPageGeometry.contain(page.getWidth(),page.getHeight(),aspect);
  if(geometry==null)return null;
  int[] start=geometry.point(x,y),stop=endX==null?start:geometry.point(endX,endY);
  if(start==null||stop==null)return null;
  final boolean touch=start[0]==stop[0]&&start[1]==stop[1];
  PageSelection selection=page.selectContent(
      new SelectionBoundary(new Point(start[0],start[1])),
      new SelectionBoundary(new Point(stop[0],stop[1])));
  if(selection==null)return null;
  List<List<Double>> boxes=new ArrayList<>();
  StringBuilder text=new StringBuilder();
  RectF previousBox=null;
  boolean hit=!touch;
  for(PdfPageTextContent part:selection.getSelectedTextContents()){
   if(part==null||part.getText()==null||part.getText().isEmpty())continue;
   String value=part.getText();
   if(value.length()>MAX_UNITS-text.length())throw new IOException("PDF 选区文字过多，请缩小选区");
   RectF firstBox=null,lastBox=null;
   for(RectF bounds:part.getBounds()){
    if(bounds==null)continue;
    double[] box=geometry.box(bounds.left,bounds.top,bounds.right,bounds.bottom);
    if(box==null)continue;
    if(boxes.size()>=MAX_BOXES)throw new IOException("PDF 选区范围过大，请缩小选区");
    if(firstBox==null)firstBox=bounds;
    lastBox=bounds;
    boxes.add(toList(box));
    // Some Android builds snap a touch to nearby text. Avoid copying a word
    // when the tap is clearly on paper outside all visible word bounds.
    hit=hit||(start[0]>=bounds.left-3&&start[0]<=bounds.right+3&&
              start[1]>=bounds.top-3&&start[1]<=bounds.bottom+3);
   }
   if(text.length()!=0&&!Character.isWhitespace(text.charAt(text.length()-1))&&
       !Character.isWhitespace(value.charAt(0))){
    if(text.length()+value.length()>=MAX_UNITS)throw new IOException("PDF 选区文字过多，请缩小选区");
    boolean newLine=firstBox!=null&&previousBox!=null&&
       Math.min(firstBox.bottom,previousBox.bottom)<=Math.max(firstBox.top,previousBox.top);
    text.append(newLine?'\n':' ');
   }
   text.append(value);
   if(lastBox!=null)previousBox=lastBox;
  }
  if(!hit||boxes.isEmpty()||text.toString().trim().isEmpty())return null;
  Map<String,Object> result=new LinkedHashMap<>();
  result.put("text",text.toString());result.put("boxes",boxes);
  result.put("start",anchor(geometry,selection.getStart()));
  result.put("end",anchor(geometry,selection.getStop()));
  return result;
 }

 private static List<Double> anchor(PdfPageGeometry geometry,SelectionBoundary boundary){
  final Point point=boundary==null?null:boundary.getPoint();
  if(point==null)return null;
  double[] projected=geometry.anchor(point.x,point.y);
  return Arrays.asList(projected[0],projected[1]);
 }
 private static List<Double> toList(double[] b){return Arrays.asList(b[0],b[1],b[2],b[3]);}
}
