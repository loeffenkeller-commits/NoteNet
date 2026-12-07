/* Rooms. Each tab on the left rail (Views, Chat, Events, Me) is its own little world.
   They share one rig: a perspective box, a camera that tilts with the pointer or the phone,
   drag-to-pan with inertia, and a tap handler for anything marked data-act.
   The desk is left alone: a room fades in over it and the desk goes to sleep behind it. */
(function(){
'use strict';
var NN=window.NN,$=NN.$,el=NN.el,S=NN.scene,st=NN.state,clamp=NN.clamp;
var R=NN.rooms={list:{},cur:null,sheetOpen:false,ptr:{rx:0,ry:0},running:false,last:0,builders:{}};
var host=$('#rooms'), body=document.body;

/* ───────── theme: day or night ───────── */
function svgURI(s){return 'url("data:image/svg+xml;utf8,'+encodeURIComponent(s)+'")';}
(function woods(){
  var r=document.documentElement.style;
  function wood(name,vertical,freq,oct,seed,m){
    var f=vertical?freq.split(' ').reverse().join(' '):freq;
    r.setProperty(name,svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="520" height="520"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="'+f+'" numOctaves="'+oct+'" seed="'+seed+'" stitchTiles="stitch"/><feColorMatrix values="'+m+'"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
  }
  // birch: pale, fine grain. dark oak: open, deep brown with a red cast.
  var birch='0.55 0 0 0 0.66  0.50 0 0 0 0.56  0.42 0 0 0 0.38  0 0 0 0 1';
  var oak='0.46 0 0 0 0.01  0.27 0 0 0 0.006  0.155 0 0 0 0.004  0 0 0 0 1';
  wood('--tex-birch-h',false,'0.0035 0.13',4,5,birch); wood('--tex-birch-v',true,'0.0035 0.13',4,5,birch);
  wood('--tex-oak-h',false,'0.003 0.075',5,23,oak);    wood('--tex-oak-v',true,'0.003 0.075',5,23,oak);
  r.setProperty('--tex-lawn',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="420" height="420"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.05 0.9" numOctaves="3" seed="8" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 .08  0 0 0 0 .22  0 0 0 0 .04  0.3 1.9 0 0 -.74"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
  r.setProperty('--tex-clouds',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="640" height="640"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.006" numOctaves="4" seed="3" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 .02  0 0 0 0 .08  0 0 0 0 .02  1.5 0 0 0 -.45"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
  r.setProperty('--tex-leather',svgURI('<svg xmlns="http://www.w3.org/2000/svg" width="180" height="180"><filter id="f" x="0" y="0" width="100%" height="100%"><feTurbulence type="turbulence" baseFrequency="0.55" numOctaves="2" seed="14" stitchTiles="stitch"/><feColorMatrix values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  .9 0 0 0 -.3"/></filter><rect width="100%" height="100%" filter="url(#f)"/></svg>'));
})();
NN.isDay=function(){return body.dataset.theme==='day';};
var mqLight=window.matchMedia?matchMedia('(prefers-color-scheme: light)'):null;
NN.applyTheme=function(){
  var t=st.theme||'auto', day=t==='day'||(t==='auto'&&!!(mqLight&&mqLight.matches));
  body.dataset.theme=day?'day':'night'; S.setDay(day);
  var m=document.querySelector('meta[name=theme-color]'); if(m) m.setAttribute('content',day?'#cfd6df':'#080b12');
  Object.keys(R.list).forEach(function(k){var r=R.list[k]; if(r.onTheme) r.onTheme(day);});
};
if(mqLight&&mqLight.addEventListener) mqLight.addEventListener('change',function(){ if((st.theme||'auto')==='auto') NN.applyTheme(); });

/* ───────── helpers shared by every room ───────── */
function px(n){return (Math.round(n*10)/10)+'px';}
NN.px=px;
/* a flat rectangle placed in 3D: pos(x,y,z) is its top-left corner. rot is a transform suffix. */
NN.plane=function(parent,cls,o){
  var d=el('div','f3 '+(cls||'')); var t='translate3d('+px(o.x||0)+','+px(o.y||0)+','+px(o.z||0)+')';
  if(o.rot) t+=' '+o.rot;
  d.style.cssText='width:'+px(o.w)+';height:'+px(o.h)+';transform:'+t+';'+(o.css||'');
  if(o.html) d.innerHTML=o.html; if(parent) parent.appendChild(d); return d;
};
/* rotation presets for planes that start at their top-left corner (transform-origin 0 0):
   FLOOR lies flat and runs away from the viewer, WALL_L/WALL_R run into the depth */
NN.R_FLOOR='rotateX(-90deg)'; NN.R_SIDE='rotateY(90deg)';

/* a solid block: front face at z, running back by d. faces = {front,top,bottom,left,right} (css backgrounds).
   Coordinates are the front-top-left corner. Returns the planes so callers can tag them. */
NN.solid=function(parent,x,y,z,w,h,d,faces,cls){
  var out={};
  function bg(f){return typeof f==='string'?'background:'+f:'';}  // true = styled by a css class
  if(faces.front) out.front=NN.plane(parent,'front '+(cls||''),{x:x,y:y,z:z,w:w,h:h,css:bg(faces.front)});
  if(faces.top) out.top=NN.plane(parent,'top '+(cls||''),{x:x,y:y,z:z,w:w,h:d,rot:'rotateX(-90deg)',css:bg(faces.top)});
  if(faces.bottom) out.bottom=NN.plane(parent,'bottom '+(cls||''),{x:x,y:y+h,z:z,w:w,h:d,rot:'rotateX(-90deg)',css:bg(faces.bottom)});
  if(faces.left) out.left=NN.plane(parent,'left '+(cls||''),{x:x,y:y,z:z,w:d,h:h,rot:'rotateY(90deg)',css:bg(faces.left)});
  if(faces.right) out.right=NN.plane(parent,'right '+(cls||''),{x:x+w,y:y,z:z,w:d,h:h,rot:'rotateY(90deg)',css:bg(faces.right)});
  return out;
};
/* any parallelogram in 3D: origin p, two directions u and v, with lengths lu and lv (used for roofs and slopes) */
NN.quad=function(parent,cls,o){
  function nm(a){var l=Math.hypot(a[0],a[1],a[2])||1;return [a[0]/l,a[1]/l,a[2]/l];}
  var u=nm(o.u), v=nm(o.v), n=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]], p=o.p;
  var m=[u[0],u[1],u[2],0,v[0],v[1],v[2],0,n[0],n[1],n[2],0,p[0],p[1],p[2],1].map(function(q){return +q.toFixed(5);}).join(',');
  var d=el('div','f3 '+(cls||'')); d.style.cssText='width:'+px(o.lu)+';height:'+px(o.lv)+';transform:matrix3d('+m+');'+(o.css||'');
  if(parent) parent.appendChild(d); return d;
};
/* a group that stands upright: its own x is right, y is down, z is towards the front. Origin = top-left of the front, base on the ground at height h. */
NN.stand=function(parent,x,y,h,rot){
  var g=el('div','stand'); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(x)+','+px(y)+','+px(h)+') rotateX(-90deg)'+(rot?' rotateX('+rot+'deg)':'');
  parent.appendChild(g); return g;
};
/* a disc made of thin slices, so round things (a globe, a cup, a pot) have real depth */
NN.lathe=function(parent,cx,cy,z0,slices){ // slices: [[radius,dz,background,extraCss]]
  var g=el('div','lathe'); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(cx)+','+px(cy)+','+px(z0)+')';
  slices.forEach(function(s){ var d=el('div','f3'); d.style.cssText='width:'+px(s[0]*2)+';height:'+px(s[0]*2)+';border-radius:50%;margin:'+px(-s[0])+' 0 0 '+px(-s[0])+';transform:translateZ('+px(s[1])+');background:'+s[2]+';'+(s[3]||''); g.appendChild(d); });
  parent.appendChild(g); return g;
};

NN.makeRoom=function(id,o){
  o=o||{};
  var r={id:id,o:o,tilt:{rx:o.baseRx||0,ry:0},pan:{x:0,y:0,vx:0,vy:0,minX:0,maxX:0,minY:0,maxY:0},dirty:true,w:0,h:0,t:0};
  r.el=el('section','room r3'+(o.cls?' '+o.cls:'')); r.el.dataset.room=id; r.el.setAttribute('aria-label',o.label||id);
  r.dolly=el('div','dolly'); r.cam=el('div','cam'); r.world=el('div','world3');
  r.dolly.appendChild(r.cam); r.cam.appendChild(r.world); r.el.appendChild(r.dolly);
  r.fx=el('div','rfx'); r.fx.setAttribute('aria-hidden','true'); r.fx.innerHTML='<div class="rvig"></div><div class="tsA"></div><div class="tsB"></div>'; r.el.appendChild(r.fx);
  host.appendChild(r.el);
  r.setBounds=function(a,b,c,d){var p=r.pan;p.minX=a;p.maxX=b;p.minY=c;p.maxY=d;p.x=clamp(p.x,a,b);p.y=clamp(p.y,c,d);r.dirty=true;};
  r.panTo=function(x,y){r.pan.x=clamp(x,r.pan.minX,r.pan.maxX);r.pan.y=clamp(y,r.pan.minY,r.pan.maxY);r.dirty=true;};
  wire(r); return r;
};

function wire(r){
  var e=r.el, g=null, axis=r.o.axis||'none';
  e.addEventListener('pointerdown',function(ev){
    if(ev.button>0) return;
    if(ev.target.closest&&ev.target.closest('input,textarea,select,[data-nopan]')) return;
    g={id:ev.pointerId,x0:ev.clientX,y0:ev.clientY,lx:ev.clientX,ly:ev.clientY,t0:performance.now(),target:ev.target,moved:0,pan:false,hist:[]};
    r.pan.vx=r.pan.vy=0;
    if(axis!=='none'){ try{e.setPointerCapture(ev.pointerId);}catch(_){} }
  });
  e.addEventListener('pointermove',function(ev){
    if(ev.pointerType==='mouse'&&!g){
      if(!NN.reduced){ var nx=ev.clientX/innerWidth-.5, ny=ev.clientY/innerHeight-.5; R.ptr.ry=-nx*9; R.ptr.rx=ny*7; }
      return;
    }
    if(!g||ev.pointerId!==g.id) return;
    var dx=ev.clientX-g.lx, dy=ev.clientY-g.ly; g.lx=ev.clientX; g.ly=ev.clientY;
    g.moved=Math.max(g.moved,Math.hypot(ev.clientX-g.x0,ev.clientY-g.y0));
    if(!g.pan){ if(g.moved>8&&axis!=='none'){ g.pan=true; e.classList.add('panning'); } else return; }
    var p=r.pan; if(axis.indexOf('x')>=0) p.x=clamp(p.x-dx,p.minX,p.maxX); if(axis.indexOf('y')>=0) p.y=clamp(p.y-dy,p.minY,p.maxY); r.dirty=true;
    var n=performance.now(); g.hist.push([n,p.x,p.y]); while(g.hist.length>6||(g.hist.length>1&&n-g.hist[0][0]>120)) g.hist.shift();
  });
  function up(ev){
    if(!g||ev.pointerId!==g.id) return;
    e.classList.remove('panning'); var dt=performance.now()-g.t0, p=r.pan;
    if(g.pan){
      if(g.hist.length>1){ var a=g.hist[0], b=g.hist[g.hist.length-1], T=(b[0]-a[0])/1000; if(T>0){ p.vx=clamp((b[1]-a[1])/T,-2600,2600); p.vy=clamp((b[2]-a[2])/T,-2600,2600);} }
    } else if(g.moved<=8&&dt<650&&ev.type==='pointerup'){
      var t=g.target&&g.target.closest&&g.target.closest('[data-act]');
      /* a finger's hit test can miss small planes in 3D (it answers with the .dolly), so ask the point directly */
      if(!t&&document.elementsFromPoint){ var hits=document.elementsFromPoint(ev.clientX,ev.clientY); for(var i=0;i<hits.length&&!t;i++){ var h=hits[i]; if(h.closest&&e.contains(h)) t=h.closest('[data-act]'); } }
      if(t&&r.act) r.act(t);
    }
    g=null;
  }
  e.addEventListener('pointerup',up); e.addEventListener('pointercancel',up);
  e.addEventListener('pointerleave',function(ev){ if(ev.pointerType==='mouse'&&!g){R.ptr.rx=R.ptr.ry=0;} });
  e.addEventListener('wheel',function(ev){
    if(axis==='none') return; var p=r.pan;
    if(ev.target.closest&&ev.target.closest('[data-nopan]')) return;
    ev.preventDefault();
    if(axis.indexOf('y')>=0) p.y=clamp(p.y+ev.deltaY,p.minY,p.maxY); if(axis.indexOf('x')>=0) p.x=clamp(p.x+(ev.shiftKey?ev.deltaY:ev.deltaX),p.minX,p.maxX); r.dirty=true;
  },{passive:false});
  e.addEventListener('keydown',function(ev){
    if(axis==='none') return; var t=ev.target; if(t&&/INPUT|TEXTAREA|SELECT/.test(t.tagName)) return;
    if(document.body.classList.contains('sheets-open')) return;
    var m={ArrowUp:[0,-90],ArrowDown:[0,90],ArrowLeft:[-90,0],ArrowRight:[90,0],PageUp:[0,-500],PageDown:[0,500]}[ev.key]; if(!m) return;
    ev.preventDefault(); r.panTo(r.pan.x+m[0],r.pan.y+m[1]);
  });
}

/* ───────── small particle layer (dust, pollen, fireflies) ───────── */
NN.particles=function(r,cfg){
  var c=el('canvas','rparts'); c.setAttribute('aria-hidden','true'); r.el.insertBefore(c,r.fx);
  var P=[], n=NN.reduced?Math.round(cfg.n/2):cfg.n, dpr=Math.min(2,devicePixelRatio||1);
  for(var i=0;i<n;i++) P.push({x:Math.random(),y:Math.random(),d:Math.random(),p:Math.random()*6.28,s:.4+Math.random()*.9});
  function size(){ c.width=innerWidth*dpr; c.height=innerHeight*dpr; c.style.width=innerWidth+'px'; c.style.height=innerHeight+'px'; }
  size(); r.partResize=size;
  r.parts=function(t,dt){
    var g=c.getContext('2d'), w=c.width, h=c.height, day=NN.isDay(), col=day?cfg.day:cfg.night; if(!col){g.clearRect(0,0,w,h);return;}
    g.clearRect(0,0,w,h); g.globalCompositeOperation=day&&cfg.dayBlend?cfg.dayBlend:'lighter';
    for(var i=0;i<P.length;i++){
      var m=P[i];
      if(!NN.reduced){ m.y+=dt*(cfg.vy||-.006)*m.s*(.4+m.d); m.x+=(Math.sin(t/(cfg.sw||3100)+m.p)*(cfg.vx||.004)+(cfg.drift||0))*dt*m.s;
        if(m.y<-.05) m.y=1.05; if(m.y>1.05) m.y=-.05; if(m.x<-.05) m.x=1.05; if(m.x>1.05) m.x=-.05; }
      var px_=m.x*innerWidth+(-r.tilt.ry*m.d*8), py_=m.y*innerHeight+((r.tilt.rx-(r.o.baseRx||0))*m.d*8);
      var a=col[3]*(cfg.flicker?(.2+.8*Math.abs(Math.sin(t/(cfg.flicker*(.6+m.s))+m.p*3))):(.35+.65*Math.abs(Math.sin(t/1700+m.p))));
      if(a<.02) continue;
      var rad=(cfg.size||1.1)*(1+m.d*2.6)*dpr, gr=g.createRadialGradient(px_*dpr,py_*dpr,0,px_*dpr,py_*dpr,rad*2.2);
      gr.addColorStop(0,'rgba('+col[0]+','+col[1]+','+col[2]+','+(a*(.5+m.d*.5)).toFixed(3)+')'); gr.addColorStop(1,'rgba('+col[0]+','+col[1]+','+col[2]+',0)');
      g.fillStyle=gr; g.beginPath(); g.arc(px_*dpr,py_*dpr,rad*2.2,0,6.283); g.fill();
    }
  };
};

/* ───────── the loop that runs while a room is open ───────── */
function frame(now){
  if(!R.cur&&!R.fading){ R.running=false; return; }
  requestAnimationFrame(frame);
  var dt=Math.min(.05,(now-(R.last||now))/1000)||.016; R.last=now;
  var r=R.cur||R.fading; if(!r) return;
  var p=r.pan;
  if(Math.abs(p.vx)>2||Math.abs(p.vy)>2){ var f=Math.pow(.0009,dt); p.x=clamp(p.x+p.vx*dt,p.minX,p.maxX); p.y=clamp(p.y+p.vy*dt,p.minY,p.maxY); p.vx*=f; p.vy*=f; r.dirty=true; }
  var sway=NN.reduced?0:Math.sin(now/3400)*.55, swayY=NN.reduced?0:Math.sin(now/4700+1.3)*.8, amp=(R.sheetOpen?.45:1)*(r.o.amp==null?1:r.o.amp);
  var trx=(r.o.baseRx||0)+(R.ptr.rx+S.gyro.rx)*amp+sway*amp, try_=(r.o.baseRy||0)+(R.ptr.ry+S.gyro.ry)*amp+swayY*amp, k=1-Math.exp(-dt*5);
  var nrx=r.tilt.rx+(trx-r.tilt.rx)*k, nry=r.tilt.ry+(try_-r.tilt.ry)*k;
  if(Math.abs(nrx-r.tilt.rx)>.004||Math.abs(nry-r.tilt.ry)>.004||r.dirty){
    r.tilt.rx=nrx; r.tilt.ry=nry;
    var zz=r.zoom||1; r.cam.style.transform='rotateX('+nrx.toFixed(2)+'deg) rotateY('+nry.toFixed(2)+'deg)'+(zz!==1?' scale3d('+zz+','+zz+','+zz+')':'');
  }
  if(r.dirty){
    var sx=(document.getElementById('rail').offsetWidth||72)/2/(r.zoom||1);
    r.world.style.transform='translate3d('+px(sx-p.x)+','+px(-p.y)+',0)'; r.dirty=false; if(r.onPan) r.onPan(p);
  }
  if(r.tick) r.tick(dt,now);
  if(r.parts) r.parts(now,dt);
}
function run(){ if(!R.running){ R.running=true; R.last=0; requestAnimationFrame(frame); } }

/* ───────── in and out ───────── */
NN.rooms.has=function(id){return !!R.builders[id];};
NN.enterRoom=function(id){
  var b=R.builders[id]; if(!b) return;
  var r=R.list[id]; if(!r){ r=R.list[id]=b(); r.id=id; if(r.onTheme) r.onTheme(NN.isDay()); }
  if(R.cur&&R.cur!==r) hide(R.cur,true);
  R.cur=r; R.fading=null; if(r.resizeIfNeeded) r.resizeIfNeeded();
  body.classList.add('in-room'); body.dataset.room=id;
  void r.el.offsetWidth; r.el.classList.add('show');
  clearTimeout(R._rdy); R._rdy=setTimeout(function(){ if(R.cur===r&&!r.o.keepDesk){ S.paused=true; body.classList.add('room-ready'); } },460);
  if(r.enter) r.enter(); run(); if(NN.updateRail) NN.updateRail();
};
function hide(r,quick){
  r.el.classList.remove('show'); if(r.leave) r.leave(); R.fading=r;
  setTimeout(function(){ if(R.fading===r) R.fading=null; },700);
}
NN.leaveRoom=function(){
  var r=R.cur; if(!r) return;
  clearTimeout(R._rdy); S.paused=false; S.last=0; body.classList.remove('room-ready'); body.classList.remove('in-room'); delete body.dataset.room;
  S.dirtyCam=S.dirtyLight=true;
  R.cur=null; hide(r); if(NN.updateRail) NN.updateRail();
};
/* books or your name changed: rebuild the rooms that show them */
NN.refreshBooks=function(){ Object.keys(R.list).forEach(function(k){ var r=R.list[k]; if(r.refreshBooks) r.refreshBooks(); }); };
/* sheets above a room push it back a little */
NN.rooms.sheetState=function(open){ R.sheetOpen=open; Object.keys(R.list).forEach(function(k){R.list[k].el.classList.toggle('back',open);}); };
addEventListener('resize',function(){
  clearTimeout(R._rs); R._rs=setTimeout(function(){ Object.keys(R.list).forEach(function(k){var r=R.list[k]; if(r.partResize) r.partResize(); if(r===R.cur){ if(r.resize) r.resize(); } else r.stale=true; }); },160);
});
})();
