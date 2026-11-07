import Foundation

enum DialFragment {
    static let source = """
float noise(float2 p) {
  return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453);
}
float3 studio(float3 r) {
  float key=exp(-pow(abs((r.x+.48)/.52),2.)-pow(abs((r.y-.58)/.85),2.));
  float strip=exp(-pow(abs((r.x-.78)/.13),2.)-pow(abs((r.y+.22)/1.4),2.));
  float fill=exp(-pow(abs((r.x+.32)/1.2),2.)-pow(abs((r.y+.85)/.22),2.));
  return float3(.13,.145,.16)+float3(.91)*key+float3(.65)*strip+float3(.23)*fill;
}
fragment float4 dialFragment(DialOut input [[stage_in]], texture2d<float> display [[texture(0)]],
                             constant float4 &parameters [[buffer(0)]]) {
  constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
  float3 P=input.P,N=input.N,local=input.local;
  float material=input.material,grip=parameters.y;
  float3 norm=normalize(N),v=normalize(float3(0.,0.,8.)-P),r=reflect(-v,norm);
  float ndv=max(0.,dot(norm,v));
  float diffuse=max(0.,dot(norm,normalize(float3(-3.,5.,6.))));
  float3 env=studio(r);
  float rad=length(local.xy);
  float ang=atan2(local.y,local.x);
  float3 col;
  if(material<.5) {
    col=float3(.045,.047,.05)*(.5+diffuse*.4)+env*.15;
  }
  else if(material<2.5) {
    float grain=(noise(float2(floor(rad*2500.),floor(ang*250.)))-.5)*.008;
    float brushed=sin(rad*6000.+sin(ang*5.)*.4)*.004;
    float anisotropy=pow(abs(dot(normalize(P.xy),normalize(float2(-.8,.6)))),18.);
    float face=smoothstep(.65,.98,norm.z);
    if(material<1.5) {
      col=float3(.135,.143,.148)*(.4+diffuse*.6)+env*.43+float3(.3)*anisotropy*face+grain+brushed;
    }
    else {
      float sharp=pow(max(0.,dot(r,normalize(float3(-.8,.5,.28)))),12.);
      float edge=pow(max(0.,dot(r,normalize(float3(.9,-.2,.2)))),36.);
      col=float3(.075,.083,.09)+env*.57+float3(1.25)*sharp+float3(.82)*edge;
    }
    col+=float3(.015,.018,.012)*grip;
  }
  else if(material<3.5) {
    float fres=pow(abs(1.-ndv),4.);
    col=float3(.018,.025,.027)+float3(.018,.021,.023)*diffuse;
    // Thin-film reflection follows the lower-right optical edge of the glass.
    // It has no independent silhouette or object inside the display.
    float edgeDistance=1.252-rad;
    float edgeBand=exp(-pow(abs((edgeDistance-.034)/.027),2.));
    float arc=exp(-pow(abs((ang+.72)/.40),4.));
    float hue=smoothstep(-1.12,-.32,ang);
    float3 pearl=mix(float3(.24,.23,.36),float3(.13,.31,.28),smoothstep(.02,.67,hue));
    pearl=mix(pearl,float3(.35,.28,.19),smoothstep(.65,1.,hue));
    float opticalDepth=.7+.3*(1. - smoothstep(.01,.07,edgeDistance));
    col+=pearl*edgeBand*arc*opticalDepth*.68;
    float upper=exp(-pow(abs((local.x+.5)/.75),2.)-pow(abs((local.y-.86)/.38),2.));
    col+=float3(.027,.034,.036)*upper;
    // The display texture is uploaded top row first, as drawn; v grows downwards.
    float4 ink=display.sample(linearSampler,float2(local.x/2.52+.5,.5-local.y/2.52));
    col=mix(col,ink.rgb,ink.a);
    // Surface reflections sit above the recessed display, in the same illumination as the bezel.
    float2 pane=local.xy-float2(-.62,.57);
    float across=dot(pane,float2(.84,.54)),along=dot(pane,float2(-.54,.84));
    float panel=exp(-pow(abs(across/.18),4.)-pow(abs(along/.72),4.));
    col+=float3(.065,.075,.078)*panel+env*fres*.3;
    col+=float3(.11,.15,.16)*pow(rad/1.27,32.)*.3;
  }
  else {
    col=float3(.7,.72,.67)*(.7+diffuse*.25);
  }
  float3 shade=min(pow(max(col,float3(0.)),float3(.9)),float3(1.));
  if (parameters.z>.5) {
    // The same colour expressed in Display P3, the window's backing store, so composing it needs no CPU conversion.
    float3 lin=select(pow((shade+.055)/1.055,float3(2.4)),shade/12.92,shade<=float3(.04045));
    lin=float3(dot(lin,float3(.822462,.177538,0.)),dot(lin,float3(.033194,.966806,0.)),dot(lin,float3(.017083,.072397,.910520)));
    shade=select(1.055*pow(lin,float3(1./2.4))-.055,lin*12.92,lin<=float3(.0031308));
  }
  return float4(shade,1.);
}
"""
}
