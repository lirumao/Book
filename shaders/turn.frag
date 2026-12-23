#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 size;
uniform float progress;
uniform float tilt;
uniform vec3 paper;
uniform vec2 pixels;
// (logical top inset, logical body height, texture top inset, body pixels)
uniform vec4 body;
uniform sampler2D face;
uniform sampler2D under;
out vec4 fragColor;
void main(){
 vec2 screen=FlutterFragCoord().xy;
 float row=floor((screen.y-body.x)/body.y*body.w+body.z)+.5;
 vec2 uv=vec2((floor(screen.x/size.x*pixels.x)+.5)/pixels.x,
              row/pixels.y);
 // Keep the former body-relative curl exactly where it was. Extend that
 // same tilt/shading beyond y=0..1 through the blank texture margins.
 float paperY=(row-body.z)/body.w;
 float p=clamp(progress,0.,1.);
 float wave=sin(3.14159265*p);
 float r=.001+.085*wave;
 float a=1.-p*1.025+tilt*(paperY-.5)*wave;
 float x=uv.x-a;

 vec3 c;
 if(x>r){
  c=texture(under,uv).rgb*(1.-.32*wave*exp(-(x-r)/(.014+.074*wave)));
 }else{
 float u=max(x/r,0.);
 float t=x<=0.?0.:asin(min(u,1.));
 float back=a+3.14159265*r-(x<0.?x:r*t);
 if(back<=1.){
  float edge=1.-back;
  float k=.98-.23*u*u+.035*exp(-abs(x)/.018);
  c=mix(paper,texture(face,vec2(back,uv.y)).rgb,.105)*k;
  c+=.032*exp(-edge*430.);
 }else{
  float f=x<0.?uv.x:a+r*t;
  float shadow=.22*wave*exp(-abs(back-1.)/(.016+.042*wave));
  c=texture(face,vec2(f,uv.y)).rgb*(1.-shadow-.19*u*u);
 }
 }
 fragColor=vec4(c,1.);
}
