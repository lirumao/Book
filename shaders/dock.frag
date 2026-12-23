#include <flutter/runtime_effect.glsl>
precision highp float;

// Compatibility renderer, used only when Impeller's image shader filter is
// unavailable. A single transparent edge bevel, no state layer or keyline.
uniform vec2 extent;
uniform float dark;
uniform float opticalWidth;
uniform float rayShift;
uniform sampler2D page;
out vec4 fragColor;

void main(){
  vec2 p = FlutterFragCoord().xy;
  vec2 h = extent * .5;
  float r = min(h.x,h.y);
  vec2 v = p - h;
  vec2 radial = v - clamp(v,-h+vec2(r),h-vec2(r));
  float n = length(radial);
  vec2 norm = radial / max(.001,n);
  float edge = r - n;
  float b = clamp(edge/opticalWidth,0.,1.);
  vec2 t = .5/extent;
  vec2 uv = clamp((p - norm*rayShift*4.*b*(1.-b))/extent,t,1.-t);
  vec4 samplePixel = texture(page,uv);
  vec3 bg = samplePixel.rgb + (1.-samplePixel.a)*mix(vec3(1.),vec3(.07),dark);
  float transmission = 4.*b*(1.-b);
  // Light is a shallow single-sided highlight, not a drawn outline.
  float light = max(0.,dot(norm,vec2(-.57,-.8216)));
  bg = mix(bg,vec3(1.),.10*light*transmission*transmission);
  fragColor = vec4(bg*transmission,transmission);
}
