import Foundation

enum DialVertex {
    static let source = """
#version 120
attribute vec3 p;
attribute vec3 n;
attribute float m;
uniform float turn;
uniform float grip;
varying vec3 P;
varying vec3 N;
varying vec3 local;
varying float material;
vec3 pose(vec3 v) {
  float a=-.17,b=-.23;
  v=vec3(v.x,cos(a)*v.y-sin(a)*v.z,sin(a)*v.y+cos(a)*v.z);
  return vec3(cos(b)*v.x+sin(b)*v.z,v.y,-sin(b)*v.x+cos(b)*v.z);
}
void main() {
  float c=cos(turn),s=sin(turn);
  vec3 q=vec3(c*p.x-s*p.y,s*p.x+c*p.y,p.z);
  vec3 norm=vec3(c*n.x-s*n.y,s*n.x+c*n.y,n.z);
  P=pose(q);
  N=pose(norm);
  local=p;
  material=m;
  float scale=1.-grip*.006;
  gl_Position=vec4(P.x/1.73*scale,(P.y+.025)/1.73*scale,-P.z/6.,1.);
}
"""
}
