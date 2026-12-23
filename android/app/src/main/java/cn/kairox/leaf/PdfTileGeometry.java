package cn.kairox.leaf;

/** A requested page fraction mapped into a bounded output bitmap. */
final class PdfTileGeometry {
 private static final int MAX_DIMENSION=1600, MAX_PIXELS=1_800_000;
 final int width,height;
 final float xScale,yScale,left,top;
 private PdfTileGeometry(int width,int height,double w,double h,double x,double y){
  this.width=width;this.height=height;
  xScale=(float)(width/w);yScale=(float)(height/h);
  left=(float)(-x*xScale);top=(float)(-y*yScale);
 }
 static PdfTileGeometry calculate(int pageWidth,int pageHeight,double left,double top,
                                  double right,double bottom,int width,int height){
  if(pageWidth<1||pageHeight<1||width<1||height<1||
     !(left>=0&&top>=0&&right<=1&&bottom<=1&&right-left>=.005&&bottom-top>=.005))return null;
  double factor=Math.min(1,Math.min((double)MAX_DIMENSION/Math.max(width,height),
                                     Math.sqrt((double)MAX_PIXELS/width/height)));
  int w=Math.max(1,(int)(width*factor)),h=Math.max(1,(int)(height*factor));
  return new PdfTileGeometry(w,h,pageWidth*(right-left),pageHeight*(bottom-top),left*pageWidth,top*pageHeight);
 }
}
