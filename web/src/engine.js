/* The desk scene: a CSS 3D world with one real light (the lamp).
   Coordinates: world origin is the middle of the desk, x right, y down, z up (px).  */
(function(){
'use strict';
var NN = window.NN = window.NN || {};

/* ───────── small helpers ───────── */
var $ = function(s,r){return (r||document).querySelector(s);};
var el = function(tag,cls,html){var n=document.createElement(tag);if(cls)n.className=cls;if(html!=null)n.innerHTML=html;return n;};
var clamp = function(v,a,b){return v<a?a:v>b?b:v;};
var rad = Math.PI/180;
NN.$ = $; NN.el = el; NN.clamp = clamp;
NN.reduced = !!(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);

/* communities (real list from the database) */
NN.bySlug = {}; NN.byName = {};
NN.COMMUNITIES.forEach(function(r){
  var c={id:r[0],slug:r[1],name:r[2],cat:r[3],h:r[4],s:r[5],l:r[6]};
  c.css='hsl('+c.h+' '+c.s+'% '+c.l+'%)'; c.ink='hsl('+c.h+' 58% 26%)'; c.deep='hsl('+c.h+' 46% 30%)';
  NN.bySlug[c.slug]=c; NN.byName[c.name.toLowerCase()]=c;
});
NN.colorOf = function(slug){return NN.bySlug[slug]||{h:215,css:'#7d8aa3',ink:'#2b3650',deep:'#3a4766'};};
NN.lensColor = function(name){var c=NN.byName[String(name).toLowerCase()];return c?c.css:'#8a96ad';};

/* ───────── procedural textures (no image files) ───────── */
function svgURI(s){return 'url("data:image/svg+xml;utf8,'+encodeURIComponent(s)+'")';}
(function textures(){
  var r=document.documentElement.style;
  r.setProperty('--tex-wood',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="640" height="640"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.0026 0.09" numOctaves="5" seed="11" stitchTiles="stitch"/><feColorMatrix values="0.92 0 0 0 0.02  0.58 0 0 0 0.01  0.32 0 0 0 0  0 0 0 0 1"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
  r.setProperty('--tex-paper',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="220" height="220"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.85" numOctaves="3" seed="4" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 .42  0 0 0 0 .36  0 0 0 0 .28  1.6 0 0 0 -.62"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
  r.setProperty('--tex-grain',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="260" height="260"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.7" numOctaves="2" seed="9" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 0  0 0 0 0 .06  0 0 0 0 .04  1.1 0 0 0 -.38"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
})();

/* ───────── scene state ───────── */
var S = NN.scene = {
  W:2500, H:2000,
  focus:{x:6,y:-60}, vel:{x:0,y:0}, shift:36,
  tilt:{rx:15,ry:0}, baseRx:5.5,
  ptr:{rx:0,ry:0}, gyro:{rx:0,ry:0,on:false},
  zoom:1, zm:1, zmT:1, focusT:null, railW:72, overview:false, push:0, pushTarget:0,
  lamp:{x:70,y:-222,z:278,on:0,switch:true,bx:350,by:-300},
  day:false, sun:{x:-900,y:-760,z:900,on:1}, paused:false,
  items:[], byId:{}, dirtyCam:true, dirtyLight:true,
  reveal: NN.reduced?1:0, last:0, mode:{desk:true,custom:true},
  dragging:false
};

/* ───────── build the world ───────── */
S.init = function(){
  S.stage=$('#stage'); S.camera=$('#camera'); S.world=$('#world');
  var W=S.W,H=S.H, hw=W/2, hh=H/2, T=64;
  // floor far below the desk: you only see it past the edge, and it sells the distance
  var floor=el('div','floor'); floor.style.cssText='position:absolute;left:-3600px;top:-3000px;width:7200px;height:6000px;transform:translateZ(-640px);'+
    'background:radial-gradient(ellipse at 50% 50%,#1b2030,#0a0d14 60%),var(--tex-grain);';
  S.world.appendChild(floor);
  // desk slab edges
  [['top:'+hh+'px;left:'+(-hw)+'px;width:'+W+'px;height:'+T+'px;transform-origin:0 0;transform:rotateX(-90deg);'],
   ['top:'+(-hh)+'px;left:'+(-hw)+'px;width:'+W+'px;height:'+T+'px;transform-origin:0 0;transform:translateZ('+(-T)+'px) rotateX(90deg);'],
   ['top:'+(-hh)+'px;left:'+hw+'px;width:'+T+'px;height:'+H+'px;transform-origin:0 0;transform:rotateY(90deg);'],
   ['top:'+(-hh)+'px;left:'+(-hw)+'px;width:'+T+'px;height:'+H+'px;transform-origin:0 0;transform:translateZ('+(-T)+'px) rotateY(-90deg);']
  ].forEach(function(c,i){
    var e=el('div'); e.style.cssText='position:absolute;'+c[0]+'background:linear-gradient('+(i%2?'0deg':'180deg')+',#4a2f1b,#170d06);';
    if(i>1) e.style.background='linear-gradient(90deg,'+(i==2?'#3a2415,#170d06':'#170d06,#3a2415')+')';
    S.world.appendChild(e);
  });
  var desk=el('div','desk'); desk.style.cssText='left:'+(-hw)+'px;top:'+(-hh)+'px;width:'+W+'px;height:'+H+'px';
  var mat=el('div','mat'); mat.style.cssText='left:'+(hw-780-50)+'px;top:'+(hh-590+30)+'px';
  mat.appendChild(el('div','arc')); mat.appendChild(el('div','arc b'));
  desk.appendChild(mat);
  // stains and smudges: the desk has been used
  [[-300,-140,92,'ring'],[420,300,76,'ring'],[-560,120,60,'ring']].forEach(function(d){
    var n=el('div','decal ring'); n.style.cssText='left:'+(hw+d[0]-d[2]/2)+'px;top:'+(hh+d[1]-d[2]/2)+'px;width:'+d[2]+'px;height:'+d[2]+'px';desk.appendChild(n);});
  [[160,-60,160,70,-14],[-120,420,200,80,22],[640,-120,120,60,8]].forEach(function(d){
    var n=el('div','decal smudge'); n.style.cssText='left:'+(hw+d[0]-d[2]/2)+'px;top:'+(hh+d[1]-d[3]/2)+'px;width:'+d[2]+'px;height:'+d[3]+'px;transform:rotate('+d[4]+'deg)';desk.appendChild(n);});
  S.pool=el('div','pool'); S.pool2=el('div','pool2'); S.pool3=el('div','pool3'); desk.appendChild(S.pool); desk.appendChild(S.pool2); desk.appendChild(S.pool3);
  S.patch=el('div','sunpatch'); S.patch.style.cssText='left:'+(hw-560)+'px;top:'+(hh-720)+'px'; desk.appendChild(S.patch);
  S.desk=desk; S.world.appendChild(desk);
  S.resize();
};

S.resize = function(){
  var w=innerWidth,h=innerHeight;
  S.zoom = clamp(Math.min(w,h*.62)/390,.95,1.28);
  var rl=$('#rail'); S.railW=rl?rl.offsetWidth:72; S.shift=(S.railW/2)/S.zoom;
  var c=$('#motes'); if(c){var dpr=Math.min(2,devicePixelRatio||1); c.width=w*dpr; c.height=h*dpr; c.style.width=w+'px'; c.style.height=h+'px'; S.dpr=dpr;}
  S.items.forEach(S.measure);
  S.dirtyCam=S.dirtyLight=true;
};

/* ───────── items ───────── */
/* item: {id,type,x,y,r,h,body,clone,drag,hue} — body is an element; shadow is a blurred silhouette cast from the lamp */
S.add = function(it){
  var obj=el('div','obj '+it.type+(it.cls?' '+it.cls:''));
  obj.dataset.id=it.id;
  var sh=el('div','shadow');
  obj.appendChild(sh);
  var b=it.body; b.classList.add('body'); obj.appendChild(b);
  it.obj=obj; it.sh=sh; it.lift=0; it.dim=b.querySelector(':scope > .dim');
  it.h = it.h==null?6:it.h; it.r=it.r||0;
  obj.style.setProperty('--h',it.h+'px'); obj.style.setProperty('--hz',it.h+'px');
  S.world.appendChild(obj);
  S.items.push(it); S.byId[it.id]=it;
  place(it); S.measure(it);
  return it;
};
S.measure = function(it){
  if(it.custom) return;                 // lamp positions its own parts
  var b=it.body, w=b.offsetWidth, h=b.offsetHeight;
  if(!w){ return; }
  it.w=w; it.hh=h;
  b.style.left=(-w/2)+'px'; b.style.top=(-h/2)+'px';
  var s=it.sh; s.style.left=(-w/2)+'px'; s.style.top=(-h/2)+'px'; s.style.width=w+'px'; s.style.height=h+'px';
  var br=getComputedStyle(b).borderRadius; s.style.borderRadius=br&&br!=='0px'?br:'3px';
  if(it.clone && !it.cloned){            // silhouette shadow for odd shapes: a black copy of the body
    it.cloned=true; s.style.background='none'; s.style.borderRadius='0';
    var c=b.cloneNode(true); c.removeAttribute('id'); c.classList.remove('body'); c.setAttribute('aria-hidden','true');
    c.style.cssText='position:absolute;left:0;top:0;width:'+w+'px;height:'+h+'px;transform-style:flat;filter:brightness(0);pointer-events:none';
    s.appendChild(c);
  }
};
function place(it){
  it.obj.style.transform='translate3d('+it.x+'px,'+it.y+'px,0) rotate('+it.r+'deg)';
}
S.place = place;
S.remove = function(it){ var i=S.items.indexOf(it); if(i>=0) S.items.splice(i,1); delete S.byId[it.id]; if(it.obj&&it.obj.parentNode) it.obj.parentNode.removeChild(it.obj); };
S.setH = function(it,h){ it.h=h; it.obj.style.setProperty('--h',h+'px'); it.obj.style.setProperty('--hz',h+'px'); };
/* zoom out to see the whole desk, and back. The camera eases there; the focus is where the notes are. */
S.setOverview = function(on){
  on=!!on; if(on===S.overview) return; S.overview=on;
  if(on){
    S.prevFocus={x:S.focus.x,y:S.focus.y};
    var x0=1e9,x1=-1e9,y0=1e9,y1=-1e9;
    S.items.forEach(function(it){ if(it.type==='lamp'||it.type==='heart') return;
      var hw=(it.w||120)/2+50, hh=(it.hh||100)/2+50; x0=Math.min(x0,it.x-hw); x1=Math.max(x1,it.x+hw); y0=Math.min(y0,it.y-hh); y1=Math.max(y1,it.y+hh); });
    if(x0>x1){x0=-500;x1=500;y0=-400;y1=400;}
    var vw=innerWidth-S.railW, vh=innerHeight, fit=Math.min(vw/((x1-x0)*S.zoom),vh/((y1-y0)*S.zoom));
    S.zmT=clamp(fit*.96,.16,.7); S.focusT={x:(x0+x1)/2,y:(y0+y1)/2};
  } else { S.zmT=1; S.focusT=S.prevFocus||null; }
  S.dirtyCam=true;
};

/* the light model */
var R2=470*470;
function brightness(x,y){
  if(S.day){ var sx=x-S.sun.x, sy=y-S.sun.y, J=1/(1+(sx*sx+sy*sy)/2250000), px=x+120, py=y+260;
    return clamp(.55+.6*J*.74+.07*Math.exp(-(px*px+py*py)/144400),0,1); }
  var L=S.lamp, dx=x-L.x, dy=y-L.y, I=1/(1+(dx*dx+dy*dy)/R2);
  var on=L.on, b=(0.20+0.84*I);
  return clamp(b*on+0.07*(1-on),0,1);
}
function tint(b){
  var t=b*b*(3-2*b), a=S.day?[150,164,196]:[58,74,118], c=S.day?[255,252,244]:[255,244,226];
  return 'rgb('+((a[0]+(c[0]-a[0])*t)|0)+','+((a[1]+(c[1]-a[1])*t)|0)+','+((a[2]+(c[2]-a[2])*t)|0)+')';
}
function lightItem(it){
  if(it.custom) return;
  var L=S.day?S.sun:S.lamp, dx=it.x-L.x, dy=it.y-L.y, d=Math.sqrt(dx*dx+dy*dy)||1;
  var H=(it.h+it.lift)*(it.type==='note'?2.1:1.15)+3, k=H/Math.max(60,L.z-H);
  var off=Math.min(d*k, 9+H*1.3), ux=dx/d, uy=dy/d;
  var a=-it.r*rad, ca=Math.cos(a), sa=Math.sin(a);
  var sx=ux*off, sy=uy*off, lx=sx*ca-sy*sa, ly=sx*sa+sy*ca;
  var b=brightness(it.x,it.y);
  // a note's shadow falls on whatever is just below it (the desk or another note); props cast onto the wood
  var sz=it.type==='note'?Math.max(1.5,it.h-.6):1;
  it.sh.style.transform='translate3d('+lx.toFixed(1)+'px,'+ly.toFixed(1)+'px,'+sz.toFixed(1)+'px)';
  it.sh.style.setProperty('--sb',(S.day?(2+H*.34+off*.1):(1.1+H*.24+off*.09)).toFixed(1)+'px');
  it.sh.style.setProperty('--sa',S.day?(.34+.16*b).toFixed(2):(clamp(.46+.5*b,0,.92)*(.3+.7*L.on)).toFixed(2));
  if(it.dim) it.dim.style.backgroundColor=tint(b);
  else { var t=b*b*(3-2*b); it.obj.style.setProperty('--lit',(0.16+0.84*t).toFixed(3)); }
  var tx=-ux, ty=-uy; it.obj.style.setProperty('--lx',(tx*ca-ty*sa).toFixed(2)); it.obj.style.setProperty('--ly',(tx*sa+ty*ca).toFixed(2));
}
S.relight = function(){
  var L=S.lamp, Q=S.day?S.sun:L;
  S.desk.style.setProperty('--lpx',(Q.x+S.W/2)+'px'); S.desk.style.setProperty('--lpy',(Q.y+S.H/2)+'px');
  if(S.day){ S.pool.style.opacity=1; S.pool2.style.opacity=0; S.pool3.style.opacity=0; S.patch.style.opacity=1; }
  else { S.pool.style.opacity = (0.4+0.6*L.on).toFixed(2); S.pool3.style.opacity=(1-L.on).toFixed(2);
    S.pool2.style.opacity = L.on.toFixed(2); S.patch.style.opacity=0; }
  for(var i=0;i<S.items.length;i++) lightItem(S.items[i]);
  if(S.lampItem && S.lampItem.update) S.lampItem.update(L);
  S.dirtyLight=false;
};
S.lightOne = lightItem;
S.setDay = function(d){ d=!!d; if(S.day===d) return; S.day=d; S.dirtyLight=true; S.dirtyCam=true; };

/* ───────── camera ───────── */
S.applyCamera = function(){
  var t=S.tilt, z=S.zoom*S.zm, sh=(S.railW/2)/z; S.shift=sh;
  S.camera.style.transform='translate3d(0,0,'+S.push.toFixed(1)+'px) rotateX('+t.rx.toFixed(2)+'deg) rotateY('+t.ry.toFixed(2)+'deg) scale3d('+z+','+z+','+z+')';
  S.world.style.transform='translate3d('+(-S.focus.x+S.shift).toFixed(1)+'px,'+(-S.focus.y).toFixed(1)+'px,0)';
  S.dirtyCam=false;
};
S.clampFocus = function(){
  S.focus.x=clamp(S.focus.x,-S.W/2+260,S.W/2-260); S.focus.y=clamp(S.focus.y,-S.H/2+300,S.H/2-300);
};
S.lampScreen = function(){
  var h=S.lampItem&&S.lampItem.bulbEl; if(!h) return null;
  var r=h.getBoundingClientRect(); return {x:r.left+r.width/2,y:r.top+r.height/2};
};

/* ───────── dust in the light ───────── */
var motes=[];
function initMotes(){
  motes=[]; var n=NN.reduced?36:72;
  for(var i=0;i<n;i++) motes.push({x:Math.random(),y:Math.random(),d:Math.random(),p:Math.random()*6.28,s:.4+Math.random()*.9});
}
function drawMotes(t,dt){
  var c=$('#motes'); if(!c||!S.dpr) return;
  var g=c.getContext('2d'), w=c.width, h=c.height, dpr=S.dpr, ls=S.lampPx;
  g.clearRect(0,0,w,h); g.globalCompositeOperation='lighter';
  var tx=S.tilt.ry, ty=S.tilt.rx-S.baseRx;
  for(var i=0;i<motes.length;i++){
    var m=motes[i];
    if(!NN.reduced){
      m.y-=dt*.006*m.s*(0.4+m.d); m.x+=Math.sin(t/3100+m.p)*dt*.004*m.s;
      if(m.y<-.05){m.y=1.05;m.x=Math.random();} if(m.x<-.05)m.x=1.05; if(m.x>1.05)m.x=-.05;
    }
    var px=m.x*innerWidth + (-tx*m.d*7)*S.zoom, py=m.y*innerHeight + (ty*m.d*7)*S.zoom;
    var near=1; if(ls){var dx=px-ls.x,dy=py-ls.y; near=1/(1+(dx*dx+dy*dy)/(380*380));}
    if(S.day) near=.6;
    var a=(.05+.9*near)*(S.day?.55:(.25+.75*S.lamp.on))*(.35+.65*Math.abs(Math.sin(t/1700+m.p)));
    if(a<.02) continue;
    var r=(1.1+m.d*3.2)*dpr, grad=g.createRadialGradient(px*dpr,py*dpr,0,px*dpr,py*dpr,r*2.2);
    grad.addColorStop(0,(S.day?'rgba(255,255,248,':'rgba(255,226,170,')+(a*(0.5+m.d*.5)*(S.day?.7:1)).toFixed(3)+')'); grad.addColorStop(1,S.day?'rgba(255,255,248,0)':'rgba(255,214,150,0)');
    g.fillStyle=grad; g.beginPath(); g.arc(px*dpr,py*dpr,r*2.2,0,6.283); g.fill();
  }
}

/* ───────── the loop ───────── */
function flick(t){ // the lamp clicks on: a few stutters, then steady
  var k=[[0,0],[.16,0],[.2,.55],[.25,.1],[.31,.75],[.36,.3],[.44,.9],[.52,.62],[.7,1],[1,1]];
  for(var i=1;i<k.length;i++) if(t<=k[i][0]){var a=k[i-1],b=k[i],u=(t-a[0])/(b[0]-a[0]);return a[1]+(b[1]-a[1])*u;}
  return 1;
}
var lastLampSwitch=1;
function tick(now){
  requestAnimationFrame(tick);
  if(!S.mode.desk||S.paused) return;
  var dt=Math.min(.05,(now-(S.last||now))/1000)||.016; S.last=now;
  var L=S.lamp;
  // lamp reveal / switch
  if(S.reveal<1){
    S.reveal=Math.min(1,S.reveal+dt/2.4);
    L.on=flick(S.reveal)*(L.switch?1:0); S.dirtyLight=true;
    S.baseRx=5.5+10.5*Math.pow(1-S.reveal,2.2);
  } else {
    var goal=L.switch?1:0; if(Math.abs(L.on-goal)>.002){L.on+=(goal-L.on)*(1-Math.exp(-dt*7)); S.dirtyLight=true;} else if(L.on!==goal){L.on=goal;S.dirtyLight=true;}
  }
  // inertia
  if(!S.dragging && (Math.abs(S.vel.x)>2||Math.abs(S.vel.y)>2)){
    S.focus.x+=S.vel.x*dt; S.focus.y+=S.vel.y*dt; var f=Math.pow(.0009,dt); S.vel.x*=f; S.vel.y*=f; S.clampFocus(); S.dirtyCam=true;
  }
  if(Math.abs(S.zmT-S.zm)>.002){ S.zm+=(S.zmT-S.zm)*(1-Math.exp(-dt*6)); S.dirtyCam=true; } else if(S.zm!==S.zmT){ S.zm=S.zmT; S.dirtyCam=true; }
  if(S.focusT){ var fx=S.focusT.x-S.focus.x, fy=S.focusT.y-S.focus.y;
    if(Math.abs(fx)+Math.abs(fy)<1){ S.focus.x=S.focusT.x; S.focus.y=S.focusT.y; S.focusT=null; } else { var kf=1-Math.exp(-dt*6); S.focus.x+=fx*kf; S.focus.y+=fy*kf; }
    S.dirtyCam=true; }
  // tilt: pointer or gyro, plus a very small idle drift so depth is visible without input
  var sway=NN.reduced?0:Math.sin(now/3400)*.55, swayY=NN.reduced?0:Math.sin(now/4700+1.3)*.8;
  var amp=S.pushTarget<0?.45:1;
  var trx=S.baseRx+(S.ptr.rx+S.gyro.rx)*amp+sway, try_=(S.ptr.ry+S.gyro.ry)*amp+swayY;
  var k=1-Math.exp(-dt*5);
  var nrx=S.tilt.rx+(trx-S.tilt.rx)*k, nry=S.tilt.ry+(try_-S.tilt.ry)*k;
  if(Math.abs(nrx-S.tilt.rx)>.004||Math.abs(nry-S.tilt.ry)>.004){S.tilt.rx=nrx;S.tilt.ry=nry;S.dirtyCam=true;}
  var np=S.push+(S.pushTarget-S.push)*(1-Math.exp(-dt*5)); if(Math.abs(np-S.push)>.05){S.push=np;S.dirtyCam=true;}
  if(S.dirtyLight) S.relight();
  if(S.dirtyCam){ S.applyCamera();
    var ls=S.lampScreen(); S.lampPx=ls;
    if(ls){ var rs=document.documentElement.style;
      rs.setProperty('--hx',ls.x.toFixed(0)+'px'); rs.setProperty('--hy',ls.y.toFixed(0)+'px');
      var bl=$('#bloom'); bl.style.setProperty('--bx',ls.x.toFixed(0)+'px'); bl.style.setProperty('--by',ls.y.toFixed(0)+'px'); bl.style.setProperty('--bo',(S.day?0:L.on*.95).toFixed(2));
    }
  } else { var bl2=$('#bloom'); if(bl2) bl2.style.setProperty('--bo',(S.day?0:L.on*.95).toFixed(2)); }
  drawMotes(now,dt);
}

/* ───────── input: pan, hold-to-pick-up, tilt ───────── */
var g=null;
function worldDelta(d){return d/(S.zoom*S.zm);}
function onDown(e){
  if(e.button>0||!S.mode.desk) return;
  var ob=e.target.closest&&e.target.closest('.obj'), it=ob?S.byId[ob.dataset.id]:null;
  g={id:e.pointerId,x0:e.clientX,y0:e.clientY,lx:e.clientX,ly:e.clientY,t0:performance.now(),item:it,target:e.target,mode:'wait',moved:0,hist:[]};
  S.stage.setPointerCapture&&S.stage.setPointerCapture(e.pointerId);
  S.vel.x=S.vel.y=0; S.focusT=null;
  if(it && it.type==='lamp'){
    var onHead=e.target.closest('.lamp-head');
    if(onHead && S.mode.custom){ g.mode='drag'; g.item=it; S.stage.classList.add('panning'); }
    else if(onHead) g.mode='wait';
  } else if(it && S.mode.custom && it.drag!==false){
    g.hold=setTimeout(function(){ if(g&&g.mode==='wait'){ g.mode='drag'; it.lift=1; it.obj.classList.add('lift'); it.lift=52; S.dirtyLight=true; if(navigator.vibrate)try{navigator.vibrate(8);}catch(_){} } },230);
  }
}
function onMove(e){
  if(e.pointerType==='mouse' && !g){ // hover parallax: the world follows where you look
    if(!NN.reduced){ var nx=e.clientX/innerWidth-.5, ny=e.clientY/innerHeight-.5; S.ptr.ry=-nx*9; S.ptr.rx=ny*7; }
    return;
  }
  if(!g||e.pointerId!==g.id) return;
  var dx=e.clientX-g.lx, dy=e.clientY-g.ly; g.lx=e.clientX; g.ly=e.clientY;
  g.moved=Math.max(g.moved,Math.hypot(e.clientX-g.x0,e.clientY-g.y0));
  if(g.mode==='wait'){ if(g.moved>8){ clearTimeout(g.hold); g.mode='pan'; S.stage.classList.add('panning'); S.dragging=true; } else return; }
  if(g.mode==='pan'){
    S.focus.x-=worldDelta(dx); S.focus.y-=worldDelta(dy); S.clampFocus(); S.dirtyCam=true;
    var n=performance.now(); g.hist.push([n,S.focus.x,S.focus.y]); while(g.hist.length>6||(g.hist.length>1&&n-g.hist[0][0]>120)) g.hist.shift();
  } else if(g.mode==='drag'){
    var it=g.item;
    if(it.type==='lamp'){ S.moveLamp(S.lamp.x+worldDelta(dx), S.lamp.y+worldDelta(dy)); }
    else { it.x+=worldDelta(dx); it.y+=worldDelta(dy); place(it); lightItem(it); }
  }
}
function onUp(e){
  if(!g||e.pointerId!==g.id) return;
  clearTimeout(g.hold); S.stage.classList.remove('panning');
  if(g.mode==='pan'||g.mode==='drag') onMove(e);   // apply a final move that the browser may have coalesced
  var it=g.item, dt=performance.now()-g.t0;
  if(g.mode==='pan'){
    S.dragging=false;
    if(g.hist.length>1){ var a=g.hist[0], b=g.hist[g.hist.length-1], T=(b[0]-a[0])/1000; if(T>0){ S.vel.x=clamp((b[1]-a[1])/T,-2600,2600); S.vel.y=clamp((b[2]-a[2])/T,-2600,2600);} }
  } else if(g.mode==='drag'){
    if(it.type==='lamp'){ if(g.moved<=6&&dt<500) S.toggleLamp(); else NN.saveLayout&&NN.saveLayout(); }
    else { it.lift=0; it.obj.classList.remove('lift'); S.dirtyLight=true; NN.saveLayout&&NN.saveLayout(); }
  } else if(g.mode==='wait' && g.moved<=8 && dt<600){
    var chip=g.target&&g.target.closest&&g.target.closest('.tape[data-lens]');
    if(chip && NN.onLens){ NN.onLens(chip.dataset.lens); }
    else if(it && it.type==='lamp'){ S.toggleLamp(); }
    else if(it && it.onTap){ it.onTap(it); }
  }
  g=null;
}
S.moveLamp = function(x,y){
  var L=S.lamp, dx=x-L.bx, dy=y-L.by, d=Math.hypot(dx,dy), max=560;
  if(d>max){ x=L.bx+dx/d*max; y=L.by+dy/d*max; }
  L.x=x; L.y=y; S.dirtyLight=true;
};
S.toggleLamp = function(){ S.lamp.switch=!S.lamp.switch; S.reveal=1; document.body.classList.toggle('lamp-off',!S.lamp.switch); S.dirtyLight=true; NN.toast&&NN.toast(S.lamp.switch?'Lamp on':'Lamp off'); };

S.start = function(){
  S.init(); initMotes();
  var st=S.stage;
  st.addEventListener('pointerdown',onDown); st.addEventListener('pointermove',onMove);
  st.addEventListener('pointerup',onUp); st.addEventListener('pointercancel',onUp);
  st.addEventListener('pointerleave',function(e){ if(e.pointerType==='mouse'&&!g){S.ptr.rx=S.ptr.ry=0;} });
  st.addEventListener('wheel',function(e){ if(!S.mode.desk) return; e.preventDefault();
    var dx=e.shiftKey?e.deltaY:e.deltaX, dy=e.shiftKey?0:e.deltaY;
    S.focusT=null; S.focus.x+=dx/(S.zoom*S.zm); S.focus.y+=dy/(S.zoom*S.zm); S.clampFocus(); S.dirtyCam=true; },{passive:false});
  addEventListener('keydown',function(e){
    if(!S.mode.desk||document.body.classList.contains('sheets-open')) return;
    var t=e.target; if(t&&/INPUT|TEXTAREA|SELECT/.test(t.tagName)) return;
    var m={ArrowLeft:[-70,0],ArrowRight:[70,0],ArrowUp:[0,-70],ArrowDown:[0,70]}[e.key]; if(!m) return;
    e.preventDefault(); S.focus.x+=m[0]; S.focus.y+=m[1]; S.clampFocus(); S.dirtyCam=true; });
  addEventListener('resize',function(){ clearTimeout(S._rz); S._rz=setTimeout(S.resize,120); });
  if(document.fonts&&document.fonts.ready) document.fonts.ready.then(function(){ S.items.forEach(S.measure); S.dirtyLight=true; });
  // phone tilt (Android starts at once; iPhone needs a tap, see Me)
  NN.enableGyro = function(){
    function go(){ addEventListener('deviceorientation',function(ev){
      if(ev.beta==null||NN.reduced) return; S.gyro.on=true;
      S.gyro.rx=clamp((ev.beta-48)*.32,-9,9); S.gyro.ry=clamp(-(ev.gamma||0)*.32,-10,10); }); }
    try{
      if(window.DeviceOrientationEvent&&typeof DeviceOrientationEvent.requestPermission==='function')
        return DeviceOrientationEvent.requestPermission().then(function(r){ if(r==='granted') go(); return r; });
      go(); return Promise.resolve('granted');
    }catch(err){ return Promise.resolve('denied'); }
  };
  if(!(window.DeviceOrientationEvent&&typeof DeviceOrientationEvent.requestPermission==='function')) try{ NN.enableGyro(); }catch(_){}
  if(NN.reduced){ S.reveal=1; S.lamp.on=1; S.baseRx=5.5; S.tilt.rx=5.5; }
  requestAnimationFrame(tick);
};

/* handy for testing from the console: NN.debug.tilt(0,-8) */
NN.debug = {
  tilt:function(rx,ry){S.ptr.rx=rx-S.baseRx;S.ptr.ry=ry;},
  focus:function(x,y){S.focus.x=x;S.focus.y=y;S.clampFocus();S.dirtyCam=true;},
  lamp:function(x,y){S.moveLamp(x,y);},
  settle:function(){S.reveal=1;S.lamp.on=S.lamp.switch?1:0;S.baseRx=5.5;S.dirtyLight=true;S.dirtyCam=true;}
};
})();
