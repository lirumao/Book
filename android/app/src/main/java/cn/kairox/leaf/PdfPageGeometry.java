package cn.kairox.leaf;

/** Project page points into the same contain-fit frame used for its bitmap. */
final class PdfPageGeometry {
 private final int width,height;
 private final double scaleX,scaleY,left,top;

 static PdfPageGeometry contain(int width,int height,double aspect){
  if(width<1||height<1||!Double.isFinite(aspect)||aspect<=0)return null;
  return new PdfPageGeometry(width,height,aspect);
 }

 private PdfPageGeometry(int width,int height,double aspect){
  this.width=width;this.height=height;
  // Mirror MainActivity.pdf(..., false): native intrinsic raster rounds down.
  final float scale=1800f/Math.max(width,height);
  final double imageAspect=(double)Math.max(1,(int)(width*scale))/Math.max(1,(int)(height*scale));
  scaleX=Math.min(1,imageAspect/aspect);
  scaleY=Math.min(1,aspect/imageAspect);
  left=(1-scaleX)/2;
  top=(1-scaleY)/2;
 }

 int[] point(double x,double y){
  if(!Double.isFinite(x)||!Double.isFinite(y)||x<left||x>left+scaleX||
     y<top||y>top+scaleY||scaleX<=0||scaleY<=0)return null;
  return new int[]{Math.min(width-1,(int)Math.round((x-left)/scaleX*width)),
                   Math.min(height-1,(int)Math.round((y-top)/scaleY*height))};
 }

 double[] box(double a,double b,double c,double d){
  if(!Double.isFinite(a)||!Double.isFinite(b)||!Double.isFinite(c)||!Double.isFinite(d))return null;
  double x=Math.max(0,Math.min(a,c)),y=Math.max(0,Math.min(b,d)),
         r=Math.min(width,Math.max(a,c)),bottom=Math.min(height,Math.max(b,d));
  if(x>=r||y>=bottom)return null;
  return new double[]{left+x/width*scaleX,top+y/height*scaleY,
                       left+r/width*scaleX,top+bottom/height*scaleY};
 }

 double[] anchor(double x,double y){
  return new double[]{left+Math.max(0,Math.min(width,x))/width*scaleX,
                       top+Math.max(0,Math.min(height,y))/height*scaleY};
 }
}
