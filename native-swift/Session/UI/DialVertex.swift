import Foundation

enum DialVertex {
    static let source = """
#include <metal_stdlib>
using namespace metal;
struct DialOut {
  float4 position [[position]];
  float3 P;
  float3 N;
  float3 local;
  float material;
};
float3 pose(float3 v) {
  float a=-.17,b=-.23;
  v=float3(v.x,cos(a)*v.y-sin(a)*v.z,sin(a)*v.y+cos(a)*v.z);
  return float3(cos(b)*v.x+sin(b)*v.z,v.y,-sin(b)*v.x+cos(b)*v.z);
}
vertex DialOut dialVertex(uint id [[vertex_id]], device const float *vertices [[buffer(0)]],
                         constant float2 &parameters [[buffer(1)]]) {
  uint base=id*7;
  float3 p=float3(vertices[base],vertices[base+1],vertices[base+2]);
  float3 n=float3(vertices[base+3],vertices[base+4],vertices[base+5]);
  float c=cos(parameters.x),s=sin(parameters.x);
  float3 q=float3(c*p.x-s*p.y,s*p.x+c*p.y,p.z);
  float3 norm=float3(c*n.x-s*n.y,s*n.x+c*n.y,n.z);
  DialOut output;
  output.P=pose(q);
  output.N=pose(norm);
  output.local=p;
  output.material=vertices[base+6];
  float scale=1.-parameters.y*.006;
  // Metal depth is [0,1]; x/y retain the OpenGL reference projection.
  output.position=float4(output.P.x/1.73*scale,(output.P.y+.025)/1.73*scale,.5-output.P.z/12.,1.);
  return output;
}
"""
}
