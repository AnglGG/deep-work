import Foundation

enum DialFragment {
    static let source = """
#version 120
varying vec3 P;
varying vec3 N;
varying vec3 local;
varying float material;
uniform sampler2D display;
uniform float grip;
float noise(vec2 p) {
  return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
vec3 studio(vec3 r) {
  float key=exp(-pow(abs((r.x+.48)/.52),2.)-pow(abs((r.y-.58)/.85),2.));
  float strip=exp(-pow(abs((r.x-.78)/.13),2.)-pow(abs((r.y+.22)/1.4),2.));
  float fill=exp(-pow(abs((r.x+.32)/1.2),2.)-pow(abs((r.y+.85)/.22),2.));
  return vec3(.13,.145,.16)+vec3(.91)*key+vec3(.65)*strip+vec3(.23)*fill;
}
void main() {
  vec3 norm=normalize(N),v=normalize(vec3(0.,0.,8.)-P),r=reflect(-v,norm);
  float ndv=max(0.,dot(norm,v));
  float diffuse=max(0.,dot(norm,normalize(vec3(-3.,5.,6.))));
  vec3 env=studio(r);
  float rad=length(local.xy);
  float ang=atan(local.y,local.x);
  vec3 col;
  if(material<.5) {
    col=vec3(.045,.047,.05)*(.5+diffuse*.4)+env*.15;
  }
  else if(material<2.5) {
    float grain=(noise(vec2(floor(rad*2500.),floor(ang*250.)))-.5)*.008;
    float brushed=sin(rad*6000.+sin(ang*5.)*.4)*.004;
    float anisotropy=pow(abs(dot(normalize(P.xy),normalize(vec2(-.8,.6)))),18.);
    float face=smoothstep(.65,.98,norm.z);
    if(material<1.5) {
      col=vec3(.135,.143,.148)*(.4+diffuse*.6)+env*.43+vec3(.3)*anisotropy*face+grain+brushed;
    }
    else {
      float sharp=pow(max(0.,dot(r,normalize(vec3(-.8,.5,.28)))),12.);
      float edge=pow(max(0.,dot(r,normalize(vec3(.9,-.2,.2)))),36.);
      col=vec3(.075,.083,.09)+env*.57+vec3(1.25)*sharp+vec3(.82)*edge;
    }
    col+=vec3(.015,.018,.012)*grip;
  }
  else if(material<3.5) {
    float fres=pow(abs(1.-ndv),4.);
    col=vec3(.018,.025,.027)+vec3(.018,.021,.023)*diffuse;
    // Thin-film reflection follows the lower-right optical edge of the glass.
    // It has no independent silhouette or object inside the display.
    float edgeDistance=1.252-rad;
    float edgeBand=exp(-pow(abs((edgeDistance-.034)/.027),2.));
    float arc=exp(-pow(abs((ang+.72)/.40),4.));
    float hue=smoothstep(-1.12,-.32,ang);
    vec3 pearl=mix(vec3(.24,.23,.36),vec3(.13,.31,.28),smoothstep(.02,.67,hue));
    pearl=mix(pearl,vec3(.35,.28,.19),smoothstep(.65,1.,hue));
    float opticalDepth=.7+.3*(1. - smoothstep(.01,.07,edgeDistance));
    col+=pearl*edgeBand*arc*opticalDepth*.68;
    float upper=exp(-pow(abs((local.x+.5)/.75),2.)-pow(abs((local.y-.86)/.38),2.));
    col+=vec3(.027,.034,.036)*upper;
    vec4 ink=texture2D(display,local.xy/2.52+.5);
    col=mix(col,ink.rgb,ink.a);
    // Surface reflections sit above the recessed display, in the same illumination as the bezel.
    vec2 pane=local.xy-vec2(-.62,.57);
    float across=dot(pane,vec2(.84,.54)),along=dot(pane,vec2(-.54,.84));
    float panel=exp(-pow(abs(across/.18),4.)-pow(abs(along/.72),4.));
    col+=vec3(.065,.075,.078)*panel+env*fres*.3;
    col+=vec3(.11,.15,.16)*pow(rad/1.27,32.)*.3;
  }
  else {
    col=vec3(.7,.72,.67)*(.7+diffuse*.25);
  }
  gl_FragColor=vec4(pow(max(col,vec3(0.)),vec3(.9)),1.);
}
"""
}
