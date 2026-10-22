// WebGL presentation only. Session state, time and persistence remain in their domains.
export function createDialRenderer(canvas) {
  let scene = null;
  let lastFrame = {
    text: '',
    paused: false,
    running: false,
    editing: false
  };
  let presentedAngle = 0;
  let held = false;
  const dial = canvas.parentElement;
  function initialize() {
    try {
      scene = createDialScene(canvas);
      scene.rotate(presentedAngle);
      scene.grip(held);
      scene.display(lastFrame.text, lastFrame.paused, lastFrame.running, lastFrame.editing);
      dial.classList.add('rendered');
      canvas.dataset.available = 'true';
    } catch (error) {
      scene = null;
      dial.classList.remove('rendered');
      canvas.dataset.available = 'false';
      console.warn('Dial uses its readable DOM fallback:', error.message);
    }
  }
  canvas.addEventListener('webglcontextlost', event => {
    event.preventDefault();
    if (scene) presentedAngle = scene.interrupt();
    scene = null;
    dial.classList.remove('rendered');
    canvas.dataset.available = 'false';
  });
  canvas.addEventListener('webglcontextrestored', initialize);
  new ResizeObserver(() => scene?.redraw()).observe(canvas);
  initialize();
  return {
    get available() { return Boolean(scene); },
    update(frame) {
      lastFrame = frame;
      if (canvas.closest('[hidden]')) return;
      scene?.display(frame.text, frame.paused, frame.running, frame.editing);
    },
    rotate(angle) {
      presentedAngle = angle;
      scene?.rotate(angle);
    },
    interrupt() {
      presentedAngle = scene?.interrupt() ?? presentedAngle;
      return presentedAngle;
    },
    settle(from, to) {
      presentedAngle = to;
      scene?.settle(from, to);
    },
    grip(on) {
      held = on;
      scene?.grip(on);
    }
  };
}
function createDialScene(canvas) {
  const gl = canvas.getContext('webgl', {
    alpha: true,
    antialias: true,
    preserveDrawingBuffer: true
  });
  if (!gl) throw new Error('WebGL context unavailable');
  const vs = `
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
`;
  const fs = `
precision highp float;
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
`;
  function shader(type, source) {
    const s = gl.createShader(type);
    gl.shaderSource(s, source);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(s));
    return s;
  }
  const prog = gl.createProgram();
  gl.attachShader(prog, shader(gl.VERTEX_SHADER, vs));
  gl.attachShader(prog, shader(gl.FRAGMENT_SHADER, fs));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(prog));
  gl.useProgram(prog);
  const loc = {
    p: gl.getAttribLocation(prog, 'p'),
    n: gl.getAttribLocation(prog, 'n'),
    m: gl.getAttribLocation(prog, 'm'),
    turn: gl.getUniformLocation(prog, 'turn'),
    grip: gl.getUniformLocation(prog, 'grip')
  };
  function lathe(profile, fluted = false) {
    const a = [],
      count = 1792;
    for (let j = 0; j < profile.length - 1; j++) {
      const A = profile[j],
        B = profile[j + 1],
        dr = B[0] - A[0],
        dz = B[1] - A[1],
        len = Math.hypot(dr, dz),
        nr = dz / len,
        nz = -dr / len;
      function vertex(i, q) {
        let rr = nr,
          zz = nz;
        if (fluted && q[0] <= 1.444 && q[0] >= 1.32) {
          const k = profile.indexOf(q),
            prev = profile[Math.max(0, k - 1)],
            next = profile[Math.min(profile.length - 1, k + 1)],
            ddr = next[0] - prev[0],
            ddz = next[1] - prev[1],
            ll = Math.hypot(ddr, ddz);
          rr = ddz / ll;
          zz = -ddr / ll;
        }
        const t = i / count * Math.PI * 2,
          c = Math.cos(t),
          s = Math.sin(t),
          corr = fluted && q[0] > 1.46 && q[1] < .145;
        const bump = corr ? .0065 * (.5 + .5 * Math.cos(t * 112)) : 0,
          slope = corr ? -.364 * Math.sin(t * 112) : 0;
        return [(q[0] + bump) * c, (q[0] + bump) * s, q[1], rr * c + s * slope * rr / Math.max(.01, q[0]), rr * s - c * slope * rr / Math.max(.01, q[0]), zz, A[2]];
      }
      for (let i = 0; i < count; i++) {
        a.push(...vertex(i, A), ...vertex(i + 1, A), ...vertex(i, B), ...vertex(i, B), ...vertex(i + 1, A), ...vertex(i + 1, B));
      }
    }
    return mesh(a);
  }
  function mesh(a) {
    const buffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(a), gl.STATIC_DRAW);
    return {
      buffer,
      count: a.length / 7
    };
  }
  const body = lathe([[1.38, -.29, 0], [1.46, -.24, 0], [1.485, -.19, 0], [1.485, -.15, 0]]);
  const ring = lathe([[1.46, -.18, 1], [1.49, -.15, 1], [1.49, .09, 1], [1.465, .14, 2], [1.444, .16, 1], [1.435, .161, 1], [1.33, .161, 2], [1.32, .16, 2], [1.287, .139, 2], [1.275, .105, 0]], true);
  const gasket = lathe([[1.28, .10, 0], [1.277, .145, 0], [1.261, .156, 0], [1.25, .14, 0]]);
  const lens = [];
  for (let i = 0; i <= 32; i++) {
    let radius = 1.252 * (1 - i / 32);
    lens.push([radius, .157 + .041 * (1 - (radius / 1.252) ** 2), 3]);
  }
  const glass = lathe(lens);
  // Tiny inset index, part of the moving bezel.
  const marker = mesh([-.012, 1.34, .162, 0, 0, 1, 4, .012, 1.34, .162, 0, 0, 1, 4, -.012, 1.425, .162, 0, 0, 1, 4, -.012, 1.425, .162, 0, 0, 1, 4, .012, 1.34, .162, 0, 0, 1, 4, .012, 1.425, .162, 0, 0, 1, 4]);
  const texture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const screen = document.createElement('canvas');
  screen.width = screen.height = 1024;
  const ctx = screen.getContext('2d');
  let rotation = 120,
    held = 0,
    lastDisplay = '',
    settleId = 0,
    settleTimer = null;
  const paths = {
    a: [[5, 1], [28, 1], [30, 3], [27, 5], [6, 5], [3, 3]],
    b: [[30, 5], [32, 7], [32, 27], [30, 29], [28, 27], [28, 8]],
    c: [[30, 34], [32, 36], [32, 56], [30, 58], [28, 55], [28, 37]],
    d: [[6, 58], [27, 58], [30, 60], [28, 62], [5, 62], [3, 60]],
    e: [[2, 35], [4, 33], [6, 36], [6, 55], [4, 58], [2, 56]],
    f: [[2, 7], [4, 5], [6, 8], [6, 27], [4, 30], [2, 28]],
    g: [[6, 29], [27, 29], [30, 31], [27, 33], [6, 33], [3, 31]]
  };
  const digits = ['abcdef', 'bc', 'abged', 'abgcd', 'fgbc', 'afgcd', 'afgecd', 'abc', 'abcdefg', 'abfgcd'];
  function drawNumber(text, x, y, scale, paused) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);
    let pen = 0;
    for (const char of text) {
      if (char === ':') {
        ctx.fillStyle = paused ? '#888' : '#b7b7b7';
        ctx.beginPath();
        ctx.roundRect(pen + 3, 20, 2.5, 3.3, .8);
        ctx.roundRect(pen + 3, 41, 2.5, 3.3, .8);
        ctx.fill();
        pen += 17;
        continue;
      }
      ctx.save();
      ctx.translate(pen, 0);
      for (const [id, points] of Object.entries(paths)) {
        if (!digits[+char].includes(id)) continue;
        ctx.fillStyle = paused ? '#969696' : '#ededed';
        ctx.beginPath();
        points.forEach((p, i) => i ? ctx.lineTo(...p) : ctx.moveTo(...p));
        ctx.closePath();
        ctx.fill();
      }
      ctx.restore();
      pen += 42;
    }
    ctx.restore();
  }
  function textWidth(text) {
    return Math.max(0, [...text].reduce((n, c) => n + (c === ':' ? 17 : 42), 0) - 10);
  }
  function display(value, paused, running, editing) {
    const key = JSON.stringify([value, paused, running, editing]);
    if (key === lastDisplay) return;
    lastDisplay = key;
    ctx.clearRect(0, 0, 1024, 1024);
    if (value) {
      const parts = value.split(':'),
        seconds = parts.pop(),
        major = parts.join(':'),
        scale = major.length <= 3 ? 4.15 : major.length === 4 ? 3.35 : 2.85,
        minorScale = 2.25,
        gap = 35,
        mainWidth = textWidth(major) * scale,
        smallWidth = textWidth(':' + seconds) * minorScale,
        total = mainWidth + gap + smallWidth,
        x = (1024 - total) / 2,
        baseline = 657;
      if (editing) {
        const start = Math.min(major.length, editing.start),
          end = Math.min(major.length, editing.end),
          top = baseline - 62 * scale;
        if (start !== end) {
          ctx.fillStyle = '#42494a';
          ctx.fillRect(x + start * 42 * scale, top - 7, (end - start) * 42 * scale - 6, 62 * scale + 14);
        }
        ctx.fillStyle = '#ededed';
        const caret = end === major.length ? Math.max(0, textWidth(major)) + 4 : end * 42;
        ctx.fillRect(x + caret * scale, top - 7, 3, 62 * scale + 14);
      }
      drawNumber(major, x, baseline - 62 * scale, scale, paused);
      drawNumber(':' + seconds, x + mainWidth + gap, baseline - 62 * minorScale, minorScale, paused);
      ctx.font = '500 42px -apple-system, sans-serif';
      ctx.fillStyle = '#c2c5c6';
      ctx.textAlign = 'center';
      ctx.fillText(parts.length > 1 ? 'H · MIN' : 'MIN', x + mainWidth / 2, 720);
      ctx.fillText('SEG', x + mainWidth + gap + smallWidth / 2, 720);
      if (running) {
        ctx.beginPath();
        ctx.fillStyle = paused ? '#888' : '#ddd';
        ctx.arc(512, 322, 4, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, screen);
    draw();
  }
  function drawMesh(item, turn) {
    gl.bindBuffer(gl.ARRAY_BUFFER, item.buffer);
    for (const [name, size, offset] of [['p', 3, 0], ['n', 3, 12], ['m', 1, 24]]) {
      gl.enableVertexAttribArray(loc[name]);
      gl.vertexAttribPointer(loc[name], size, gl.FLOAT, false, 28, offset);
    }
    gl.uniform1f(loc.turn, turn);
    gl.drawArrays(gl.TRIANGLES, 0, item.count);
  }
  function draw() {
    if (canvas.closest('[hidden]') || !canvas.clientWidth) return;
    const size = Math.round(canvas.clientWidth * Math.min(devicePixelRatio || 1, 2));
    if (size !== canvas.width) {
      canvas.width = canvas.height = size;
      gl.viewport(0, 0, size, size);
    }
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.uniform1f(loc.grip, held);
    drawMesh(body, 0);
    drawMesh(ring, -rotation * Math.PI / 180);
    drawMesh(gasket, 0);
    drawMesh(glass, 0);
    drawMesh(marker, -rotation * Math.PI / 180);
    canvas.dataset.angle = rotation.toFixed(2);
    canvas.dataset.renderer = 'webgl-mesh';
    canvas.dataset.held = String(held);
  }
  function rotate(a) {
    cancelAnimationFrame(settleId);
    clearTimeout(settleTimer);
    if (rotation === a) return;
    rotation = a;
    draw();
  }
  function settle(from, to) {
    cancelAnimationFrame(settleId);
    clearTimeout(settleTimer);
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) {
      rotate(to);
      return;
    }
    const start = performance.now();
    function frame(now) {
      const t = Math.max(0, Math.min(1, (now - start) / 130));
      rotation = from + (to - from) * (1 - (1 - t) ** 3);
      draw();
      if (t < 1) settleId = requestAnimationFrame(frame);
    }
    settleId = requestAnimationFrame(frame);
    // Hidden WKWebViews may suspend animation frames. A single completion timer
    // ends the bounded presentation without an idle loop or any duration change.
    settleTimer = setTimeout(() => rotate(to), 140);
  }
  return {
    display,
    rotate,
    settle,
    redraw: draw,
    interrupt() {
      cancelAnimationFrame(settleId);
      clearTimeout(settleTimer);
      settleId = 0;
      return rotation;
    },
    grip(on) {
      const next = on ? 1 : 0;
      if (held === next) return;
      held = next;
      draw();
    }
  };
}
