/* Things that sit on the desk: notes (posts) and props (mug, books, plant, lamp...).
   Props are built from stacked layers, so they have real thickness and show their sides as the camera tilts. */
(function(){
'use strict';
var NN=window.NN, el=NN.el, S=NN.scene;
var AMB='#0b1224';
/* a colour that darkens toward the room's blue as the object leaves the light: --lit is set per object */
function lc(c){return 'color-mix(in srgb,'+c+' calc(var(--lit,1)*100%),'+AMB+')';}
NN.lc=lc;
function px(n){return n+'px';}
function css(e,o){for(var k in o)e.style[k]=o[k];return e;}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}

/* ───────── notes ───────── */
NN.langOf = function(p){return p.lang||'English';};
NN.noteText = function(p,showOriginal){return (p.tr&&!showOriginal)?p.tr:p.text;};
NN.lensTape = function(name,cls){
  var b=el('button','tape'+(cls?' '+cls:'')); b.type='button'; b.textContent=name; b.dataset.lens=name;
  b.style.setProperty('--c',NN.lensColor(name)); b.style.setProperty('--tr',((name.length*7%5)-2)*.45+'deg');
  b.setAttribute('aria-label','Lens: '+name); return b;
};
NN.buildNote = function(p){
  var c=NN.colorOf(p.algo), who=NN.PEOPLE[p.by], algo=(NN.bySlug[p.algo]||{}).name||'';
  var b=el('div'); b.tabIndex=0; b.setAttribute('role','button');
  b.setAttribute('aria-label','Note by '+who.name+' in '+algo+'. Open it.');
  b.style.setProperty('--hue',c.h); b.style.setProperty('--ink-name',c.ink);
  var h='<div class="who"><span class="nm">'+esc(who.name)+'</span><span class="in">in '+esc(algo)+'</span></div>';
  if(p.kind==='polaroid') h='<div class="photo" style="--photo:'+NN.PHOTOS[p.photo||'dawn']+'"></div>'+h;
  h+='<p class="tx">'+esc(NN.noteText(p))+'</p>';
  if(p.tr) h+='<div class="tr" aria-label="Translated from '+esc(p.lang)+'">⇄ from '+esc(p.lang)+'</div>';
  h+='<div class="foot"></div>';
  b.innerHTML=h;
  var foot=b.querySelector('.foot');
  p.lenses.forEach(function(l){foot.appendChild(NN.lensTape(l));});
  foot.appendChild(el('span','stat','♥ '+p.likes+' &nbsp;✎ '+p.comments));
  if(p.tape){var w=el('i','washi'); w.style.setProperty('--wr',((p.id%5)-2)*2+'deg'); b.appendChild(w);}
  if(p.kind==='sticky') b.appendChild(el('i','curl'));
  b.appendChild(el('i','paper-grain'));
  b.appendChild(el('i','sheen'));
  b.appendChild(el('i','dim'));
  return {id:'n'+p.id,type:'note',cls:p.kind,x:p.x,y:p.y,r:p.r,h:p.h,body:b,post:p,drag:true};
};

/* ───────── prop helpers ───────── */
function layer(parent,o){var d=el('div','stack-layer');css(d,o);parent.appendChild(d);return d;}
function disc(parent,d,z,bg,extra){
  var e=layer(parent,{width:px(d),height:px(d),left:px(-d/2),top:px(-d/2),borderRadius:'50%',background:bg,transform:'translateZ('+z+'px)'});
  if(extra)css(e,extra); return e;}
function box3d(w,h,d,faces){ // w x h footprint, d tall; top face at z=d. Faces: top,south,north,east,west (css backgrounds)
  var c=el('div','box'); css(c,{position:'absolute',left:0,top:0,width:px(w),height:px(h),transformStyle:'preserve-3d'});
  function f(bg,st){var e=el('div','f');css(e,st);e.style.background=bg;c.appendChild(e);return e;}
  f(faces.top,{left:0,top:0,width:px(w),height:px(h),transform:'translateZ('+d+'px)'});
  f(faces.south,{left:0,top:px(h),width:px(w),height:px(d),transformOrigin:'0 0',transform:'translateZ('+d+'px) rotateX(-90deg)'});
  f(faces.north,{left:0,top:0,width:px(w),height:px(d),transformOrigin:'0 0',transform:'rotateX(90deg)'});
  f(faces.east,{left:px(w),top:0,width:px(d),height:px(h),transformOrigin:'0 0',transform:'translateZ('+d+'px) rotateY(90deg)'});
  f(faces.west,{left:0,top:0,width:px(d),height:px(h),transformOrigin:'0 0',transform:'rotateY(-90deg)'});
  return c;}
function prop(id,x,y,r,h,body,extra){
  var it={id:id,type:'prop',cls:'dragprop',x:x,y:y,r:r,h:h,body:body,clone:true,drag:true};
  for(var k in extra||{})it[k]=extra[k]; return it;}
function stage3(w,h){var b=el('div'); css(b,{width:px(w),height:px(h),transformStyle:'preserve-3d'}); return b;}

/* ───────── mug ───────── */
NN.buildMug = function(){
  var b=stage3(150,100), cx=50, cy=50, root=el('div'); css(root,{position:'absolute',left:px(cx),top:px(cy),transformStyle:'preserve-3d'}); b.appendChild(root);
  var lx='calc(50% + var(--lx,-.4)*30%)', ly='calc(50% + var(--ly,-.4)*30%)';
  // handle first so the cup hides its root
  for(var i=0;i<8;i++){
    var z=8+i*4; layer(root,{left:px(36),top:px(-24),width:px(40),height:px(48),border:'8px solid '+lc(i%7===0?'#173a66':'#24518b'),borderRadius:'22px',transform:'translateZ('+z+'px)',boxSizing:'border-box'});
  }
  for(var j=0;j<15;j++){
    var shade=.52-j*.034;
    disc(root,92,j*4,'radial-gradient(circle at '+lx+' '+ly+','+lc('#5b93d2')+' 0,'+lc('#2d62a3')+' 52%,'+lc('#1c4478')+' 100%),linear-gradient(rgba(0,6,20,'+shade.toFixed(2)+'),rgba(0,6,20,'+shade.toFixed(2)+'))',
      {boxShadow:'0 0 0 .6px rgba(0,8,24,.35)'});
  }
  // enamel rim, wall, coffee below the rim
  disc(root,92,60,lc('#2d62a3'),{boxShadow:'0 0 0 .6px rgba(0,8,24,.35)'});
  for(var k2=0;k2<3;k2++) layer(root,{width:'92px',height:'92px',left:'-46px',top:'-46px',borderRadius:'50%',border:'6px solid '+lc('#eef2f6'),transform:'translateZ('+(60+k2*3)+'px)',boxSizing:'border-box',background:'transparent'});
  disc(root,78,52,'radial-gradient(circle at '+lx+' '+ly+',#a8714a 0,#5a3520 24%,#2b180e 78%)',{boxShadow:'inset 0 0 0 3px rgba(255,236,210,.14)'});
  var crema=disc(root,34,53,'radial-gradient(circle at 40% 38%,rgba(230,190,150,.55),rgba(230,190,150,0) 70%)'); crema.style.left='-26px'; crema.style.top='-24px';
  // steam, very faint
  for(var s=0;s<3;s++){var st=disc(root,26+s*8,86+s*22,'radial-gradient(circle,rgba(255,244,230,.20),rgba(255,244,230,0) 68%)',{filter:'blur(4px)',left:px(-13+s*9-6),top:px(-13-s*7)}); st.className+=' steam'; st.style.animationDelay=(s*-2.4)+'s';}
  return prop('mug',-232,-196,0,64,b,{noShadowClone:false});
};

/* ───────── books ───────── */
NN.buildBooks = function(){
  var b=stage3(200,150);
  function pagesV(){return 'repeating-linear-gradient(180deg,'+lc('#efe9d6')+' 0 2px,'+lc('#cfc7ae')+' 2px 3px)';}
  function pagesH(){return 'repeating-linear-gradient(90deg,'+lc('#efe9d6')+' 0 2px,'+lc('#cfc7ae')+' 2px 3px)';}
  function book(w,h,d,base,rot,left,top,col,deep,title){
    var wrap=layer(b,{left:px(left),top:px(top),width:px(w),height:px(h),transformStyle:'preserve-3d',transform:'translateZ('+base+'px) rotate('+rot+'deg)'});
    var top_='radial-gradient(circle at calc(50% + var(--lx,-.3)*40%) calc(50% + var(--ly,-.3)*40%),rgba(255,255,255,.22),rgba(255,255,255,0) 60%),repeating-linear-gradient(45deg,rgba(0,0,0,.07) 0 1px,transparent 1px 3px),linear-gradient(135deg,'+lc(col)+','+lc(deep)+')';
    var bx=box3d(w,h,d,{top:top_,south:pagesV(),north:pagesV(),east:pagesH(),west:'linear-gradient(180deg,'+lc(col)+','+lc(deep)+')'});
    wrap.appendChild(bx);
    if(title){
      var t=el('div'); css(t,{position:'absolute',left:'18%',top:'20%',width:'64%',padding:'7px 6px',background:'linear-gradient(180deg,'+lc('#efe4c4')+','+lc('#d9ca9d')+')',color:'#2b2113',font:'700 11.5px/1.15 Bitter,serif',textAlign:'center',transform:'translateZ('+(d+.5)+'px)',boxShadow:'0 1px 2px rgba(0,0,0,.4)',letterSpacing:'.01em'});
      t.textContent=title; bx.appendChild(t);
      var gl=el('div'); css(gl,{position:'absolute',left:'8%',right:'8%',top:'8%',bottom:'8%',border:'1px solid rgba(232,195,106,.7)',transform:'translateZ('+(d+.4)+'px)'}); bx.appendChild(gl);
    }
    return wrap;
  }
  book(176,124,26,0,-3,10,18,'#9a3430','#6c2020','A Field Guide to Everyday Light');
  book(160,114,20,26,6,4,26,'#2a4573','#1a2c4b','Regular Expressions, Gently');
  book(142,102,16,46,-9,26,22,'#2f6049','#1d3d2e','');
  // ribbon bookmark hanging off the middle book
  var rb=layer(b,{left:'138px',top:'112px',width:'8px',height:'34px',background:lc('#c0392b'),transform:'translateZ(30px) rotate(12deg)',clipPath:'polygon(0 0,100% 0,100% 100%,50% 82%,0 100%)'});
  return prop('books',-496,-300,-4,62,b);
};

/* ───────── pencils ───────── */
NN.buildPencil = function(id,x,y,r,col,len){
  len=len||196;
  var b=stage3(len,12);
  function row(z,hh,top,shaft){
    var d=layer(b,{left:0,top:px(top),width:px(len),height:px(hh),transform:'translateZ('+z+'px)',display:'flex',transformStyle:'flat'});
    var parts=[['16px',lc('#e8a0b0')+','+lc('#cf7e92'),0],['11px','linear-gradient(90deg,'+lc('#cfd5dc')+' 0 25%,'+lc('#8f98a3')+' 25% 50%,'+lc('#cfd5dc')+' 50% 75%,'+lc('#8f98a3')+' 75%)',1],['auto',shaft,2],['26px',lc('#e6c79a')+','+lc('#d6ae78'),3],['6px',lc('#3a3f48')+','+lc('#23262d'),4]];
    parts.forEach(function(p){
      var s=el('div'); s.style.flex=p[0]==='auto'?'1':'0 0 '+p[0];
      s.style.background=p[1].indexOf('linear-gradient')===0?p[1]:'linear-gradient(180deg,'+p[1]+')';
      if(p[2]===3) s.style.clipPath='polygon(0 0,100% 38%,100% 62%,0 100%)';
      if(p[2]===4){s.style.clipPath='polygon(0 38%,100% 46%,100% 54%,0 62%)';s.style.marginLeft='-1px';}
      d.appendChild(s);});
  }
  row(0,12,0,'linear-gradient(180deg,'+lc(col[0])+','+lc(col[1])+')');
  row(2.2,8,2,'linear-gradient(180deg,'+lc(col[2])+','+lc(col[0])+')');
  row(4.2,4,4,'linear-gradient(180deg,'+lc(col[3])+','+lc(col[2])+')');
  return prop(id,x,y,r,5,b);
};

/* ───────── tape roll ───────── */
NN.buildTape = function(){
  var b=stage3(130,96), root=el('div'); css(root,{position:'absolute',left:'48px',top:'48px',transformStyle:'preserve-3d'}); b.appendChild(root);
  var strip=layer(b,{left:'74px',top:'60px',width:'54px',height:'22px',background:'repeating-linear-gradient(90deg,rgba(255,255,255,.28) 0 4px,rgba(255,255,255,0) 4px 8px),'+lc('#7bc7a4'),transform:'translateZ(1px) rotate(14deg)',transformOrigin:'0 50%',clipPath:'polygon(0 0,100% 0,96% 25%,100% 50%,96% 75%,100% 100%,0 100%)'});
  for(var i=0;i<6;i++){
    layer(root,{width:'84px',height:'84px',left:'-42px',top:'-42px',borderRadius:'50%',boxSizing:'border-box',transform:'translateZ('+(i*2.6)+'px)',
      background:'radial-gradient(circle,transparent 0 16px,'+lc('#d8c9a2')+' 16.5px 20px,'+lc(i===5?'#8fd6b3':'#64b793')+' 20.5px 41px,transparent 41.5px)'});
  }
  layer(root,{width:'84px',height:'84px',left:'-42px',top:'-42px',borderRadius:'50%',transform:'translateZ(16px)',
    background:'repeating-radial-gradient(circle,rgba(255,255,255,.14) 0 1.5px,rgba(255,255,255,0) 1.5px 4px)',WebkitMask:'radial-gradient(circle,transparent 0 17px,#000 18px 41px,transparent 42px)',mask:'radial-gradient(circle,transparent 0 17px,#000 18px 41px,transparent 42px)'});
  return prop('tape',-340,430,0,16,b);
};

/* ───────── eraser, clips, ruler ───────── */
NN.buildEraser = function(){
  var b=stage3(52,26);
  var bx=box3d(52,26,13,{top:'linear-gradient(90deg,'+lc('#2f63b4')+' 0 56%,'+lc('#f4f1ec')+' 56%)',south:'linear-gradient(90deg,'+lc('#244f93')+' 0 56%,'+lc('#d9d5cc')+' 56%)',north:'linear-gradient(90deg,'+lc('#244f93')+' 0 56%,'+lc('#d9d5cc')+' 56%)',east:lc('#d9d5cc'),west:lc('#244f93')});
  b.appendChild(bx); return prop('eraser',286,300,-18,13,b);
};
NN.buildClip = function(id,x,y,r,col){
  var b=el('div'); css(b,{width:'58px',height:'26px'});
  b.innerHTML='<svg viewBox="0 0 58 26" width="58" height="26" fill="none" stroke-linecap="round" stroke-linejoin="round"><path d="M8 20V8.5Q8 3 14 3H44Q54 3 54 11T44 19H20Q14.5 19 14.5 14V10" stroke="'+col+'" stroke-width="2.4"/><path d="M8 20V8.5Q8 3 14 3H44" stroke="rgba(255,255,255,.7)" stroke-width=".8"/></svg>';
  b.style.filter='brightness(calc(.3 + var(--lit,1)*.7))';
  return prop(id,x,y,r,2.5,b);
};
NN.buildRuler = function(){
  var b=el('div'); css(b,{width:'430px',height:'48px',borderRadius:'3px',
    background:'repeating-linear-gradient(90deg,rgba(20,34,58,.85) 0 1px,transparent 1px 10px) 0 100%/100% 9px no-repeat,repeating-linear-gradient(90deg,rgba(20,34,58,.95) 0 1.4px,transparent 1.4px 50px) 0 100%/100% 17px no-repeat,linear-gradient(135deg,rgba(214,236,255,.32),rgba(170,208,240,.16))',
    boxShadow:'inset 0 0 0 1px rgba(255,255,255,.45),inset 0 1px 0 rgba(255,255,255,.8)'});
  b.style.filter='brightness(calc(.3 + var(--lit,1)*.7))';
  return prop('ruler',-40,560,-6,3.5,b,{clone:false});
};

/* ───────── succulent: leaves tilt up in rings, so it is a little bowl of depth ───────── */
NN.buildPlant = function(){
  var b=stage3(170,170), root=el('div'); css(root,{position:'absolute',left:'85px',top:'85px',transformStyle:'preserve-3d'}); b.appendChild(root);
  var lx='calc(50% + var(--lx,-.4)*30%)', ly='calc(50% + var(--ly,-.4)*30%)';
  for(var i=0;i<9;i++) disc(root,92,i*3.4,'radial-gradient(circle at '+lx+' '+ly+','+lc('#c3ccd6')+','+lc('#8d98a6')+' 70%,'+lc('#6b7683')+')',{boxShadow:'0 0 0 .5px rgba(0,0,0,.25)'});
  disc(root,80,30,'radial-gradient(circle,'+lc('#3a2a20')+','+lc('#241a14')+')');
  function ring(n,len,wid,rz,tilt,z,rot0,cols){
    for(var k=0;k<n;k++){
      var a=rot0+k*(360/n);
      var lf=layer(root,{left:0,top:px(-wid/2),width:px(len),height:px(wid),transformOrigin:'0 50%',
        transform:'translateZ('+z+'px) rotateZ('+a+'deg) translateX('+rz+'px) rotateY('+(-tilt)+'deg)',
        borderRadius:'12% 100% 100% 12% / 50% 50% 50% 50%',
        background:'linear-gradient(90deg,'+lc(cols[0])+','+lc(cols[1])+' 62%,'+lc(cols[2])+')',boxShadow:'inset 0 1px 0 rgba(255,255,255,.25)'});
    }
  }
  ring(11,50,22,6,10,32,0,['#356f55','#5fae86','#d98fa4']);
  ring(9,42,19,4,26,36,16,['#3f7e60','#76c39a','#e3a0b2']);
  ring(7,32,16,2,42,40,8,['#4a8e6c','#8fd4ab','#eeb2c0']);
  ring(5,22,13,0,58,44,30,['#5aa07c','#a3dfbb','#f4c2cd']);
  disc(root,10,50,'radial-gradient(circle,'+lc('#cfeedb')+','+lc('#8fcfa8')+')');
  return prop('plant',568,298,0,50,b);
};

/* ───────── the lamp: the one light source ───────── */
NN.buildLamp = function(){
  var L=S.lamp;
  var root=el('div'); css(root,{position:'absolute',left:0,top:0,width:0,height:0,transformStyle:'preserve-3d'});
  function cyl(parent,d,n,zs,fn){for(var i=0;i<n;i++) disc(parent,d,i*zs,fn(i,n));}
  var baseEl=el('div'); css(baseEl,{position:'absolute',left:px(L.bx),top:px(L.by),transformStyle:'preserve-3d'}); root.appendChild(baseEl);
  var bsh=el('div'); css(bsh,{position:'absolute',left:px(L.bx-62),top:px(L.by-62),width:'124px',height:'124px',borderRadius:'50%',background:'rgba(2,4,8,.7)',filter:'blur(9px)',transform:'translateZ(1px)'}); root.insertBefore(bsh,baseEl);
  cyl(baseEl,104,6,3,function(i,n){return 'radial-gradient(circle at calc(50% + var(--lx,-.4)*26%) calc(50% + var(--ly,-.4)*26%),#4b5463,#272d38 62%,#161a22)';});
  disc(baseEl,64,19,'radial-gradient(circle at 38% 34%,#8a94a6,#3b4351 70%)',{boxShadow:'0 0 0 2px rgba(0,0,0,.25)'});
  var seg1=armBar(root,'#7d8798'), seg2=armBar(root,'#8d97a8');
  var armSh=el('div'); css(armSh,{position:'absolute',left:0,top:0,height:'16px',marginTop:'-8px',background:'rgba(2,4,8,.5)',filter:'blur(6px)',transformOrigin:'0 50%',transform:'translateZ(1px)'}); root.insertBefore(armSh,baseEl);
  var knee=el('div'); css(knee,{position:'absolute',left:0,top:0,transformStyle:'preserve-3d'}); root.appendChild(knee);
  for(var k=0;k<4;k++) disc(knee,26-k*3,k*4-6,'radial-gradient(circle at 38% 34%,#b6bfcc,#59627a 80%)');
  var head=el('div','lamp-head'); css(head,{position:'absolute',left:0,top:0,transformStyle:'preserve-3d'}); root.appendChild(head);
  var glow=disc(head,122,-3,'radial-gradient(circle,#fff6dc 0,#ffd88f 50%,#ffb457 100%)',{boxShadow:'0 0 34px 8px rgba(255,196,110,.7)'}); glow.className+=' bulb lamp-head';
  for(var h2=0;h2<5;h2++) disc(head,112-h2*2,h2*3.2,'radial-gradient(circle at calc(50% + var(--lx,-.4)*30%) calc(50% + var(--ly,-.4)*30%),#6a7384,#2c323d 60%,#171b23)',{boxShadow:'0 0 0 .6px rgba(0,0,0,.4)'});
  disc(head,92,16,'radial-gradient(circle at calc(50% + var(--lx,-.4)*34%) calc(50% + var(--ly,-.4)*34%),#8d97a8,#3a4250 62%,#232933)',{boxShadow:'inset 0 0 0 4px rgba(255,255,255,.07),0 0 0 1.5px rgba(0,0,0,.35)'});
  var sw=disc(head,30,17,'radial-gradient(circle at 40% 36%,#ffe6b0,#d79a3f)',{boxShadow:'inset 0 0 0 2px rgba(0,0,0,.25)'}); sw.className+=' lamp-head';
  head.querySelectorAll('.stack-layer').forEach(function(n){n.classList.add('lamp-head');});

  var P0=[L.bx,L.by,22], L1=330, L2=330;
  function armPose(){
    // the arm clips onto the rim of the head, above it, so no layers cut through each other
    var ddx=P0[0]-L.x, ddy=P0[1]-L.y, dl=Math.hypot(ddx,ddy)||1;
    var H=[L.x+ddx/dl*50,L.y+ddy/dl*50,L.z+19], d=[H[0]-P0[0],H[1]-P0[1],H[2]-P0[2]], D=Math.hypot(d[0],d[1],d[2])||1, u=[d[0]/D,d[1]/D,d[2]/D];
    var M=[P0[0]+d[0]/2,P0[1]+d[1]/2,P0[2]+d[2]/2], hh=Math.sqrt(Math.max(0,L1*L1-(D/2)*(D/2)));
    var dot=u[2], n=[-u[0]*dot,-u[1]*dot,1-u[2]*dot], nl=Math.hypot(n[0],n[1],n[2])||1; n=[n[0]/nl,n[1]/nl,n[2]/nl];
    var K=[M[0]+n[0]*hh,M[1]+n[1]*hh,M[2]+n[2]*hh];
    return {H:H,K:K};
  }
  function pose(bar,A,B){
    var dx=B[0]-A[0],dy=B[1]-A[1],dz=B[2]-A[2], len=Math.hypot(dx,dy,dz), phi=Math.atan2(dy,dx)/Math.PI*180, pitch=Math.atan2(dz,Math.hypot(dx,dy))/Math.PI*180;
    bar.style.width=len.toFixed(1)+'px'; bar.style.transform='translate3d('+A[0].toFixed(1)+'px,'+A[1].toFixed(1)+'px,'+A[2].toFixed(1)+'px) rotateZ('+phi.toFixed(2)+'deg) rotateY('+(-pitch).toFixed(2)+'deg)';
  }
  var it={id:'lamp',type:'lamp',custom:true,x:0,y:0,r:0,h:0,body:root,drag:true,bulbEl:glow};
  it.update=function(L){
    var p=armPose(); pose(seg1,P0,p.K); pose(seg2,p.K,p.H);
    knee.style.transform='translate3d('+p.K[0].toFixed(1)+'px,'+p.K[1].toFixed(1)+'px,'+p.K[2].toFixed(1)+'px)';
    head.style.transform='translate3d('+L.x.toFixed(1)+'px,'+L.y.toFixed(1)+'px,'+(L.z-8)+'px)';
    var dx=L.x-P0[0],dy=L.y-P0[1]; armSh.style.width=Math.hypot(dx,dy).toFixed(0)+'px';
    armSh.style.transform='translate3d('+(P0[0]+0)+'px,'+(P0[1]+0)+'px,1px) rotateZ('+(Math.atan2(dy,dx)/Math.PI*180).toFixed(2)+'deg)';
    armSh.style.opacity=(.25*L.on+.1).toFixed(2);
    glow.style.opacity=(.12+.88*L.on).toFixed(2); glow.style.boxShadow='0 0 '+(34*L.on|0)+'px '+(8*L.on|0)+'px rgba(255,196,110,'+(.7*L.on).toFixed(2)+')';
    var lx=-Math.sign(dx)*.3, ly=-.4; root.style.setProperty('--lx',lx); root.style.setProperty('--ly',ly);
  };
  function armBar(parent,col){
    var bar=el('div','lamp-part'); css(bar,{height:'12px',marginTop:'-6px',transformStyle:'preserve-3d'});
    var a=el('div'); css(a,{position:'absolute',left:0,top:0,right:0,bottom:0,background:'linear-gradient(180deg,#b7c0ce,'+col+' 40%,#475062)',borderRadius:'6px',boxShadow:'0 0 0 .6px rgba(0,0,0,.4)'});
    var v=el('div'); css(v,{position:'absolute',left:0,top:0,right:0,bottom:0,background:'linear-gradient(90deg,#9aa4b4,'+col+' 40%,#454e60)',borderRadius:'6px',transform:'rotateX(90deg)'});
    bar.appendChild(a); bar.appendChild(v); parent.appendChild(bar); return bar;
  }
  return it;
};

/* ───────── nick-nacks: small things you can put on the desk or take off again ───────── */
function pip(n){
  var P={1:[[50,50]],2:[[28,28],[72,72]],3:[[26,26],[50,50],[74,74]],4:[[28,28],[72,28],[28,72],[72,72]],5:[[26,26],[74,26],[50,50],[26,74],[74,74]],6:[[28,24],[72,24],[28,50],[72,50],[28,76],[72,76]]}[n];
  return P.map(function(q){return 'radial-gradient(circle at '+q[0]+'% '+q[1]+'%,#1d1d22 0 9%,transparent 10%)';}).join(',')+',linear-gradient(145deg,'+lc('#fbf8f0')+','+lc('#e0dbcb')+')';
}
/* two dice. Tap them and they roll. */
NN.buildDice = function(){
  var b=stage3(124,80), tops=[], wraps=[];
  function die(left,top,rot,f){
    var wrap=layer(b,{left:px(left),top:px(top),width:'34px',height:'34px',transformStyle:'preserve-3d',transform:'rotate('+rot+'deg)'});
    var bx=box3d(34,34,34,{top:pip(f[0]),south:pip(f[1]),north:pip(7-f[1]),east:pip(f[2]),west:pip(7-f[2])});
    [].forEach.call(bx.children,function(c){c.style.borderRadius='6px';});
    wrap.appendChild(bx); tops.push(bx.children[0]); wraps.push(wrap);
  }
  die(14,18,-14,[4,2,3]); die(66,30,22,[5,3,1]);
  function roll(){
    var a=1+Math.floor(Math.random()*6), c=1+Math.floor(Math.random()*6);
    wraps.forEach(function(w){w.classList.remove('rolling'); void w.offsetWidth; w.classList.add('rolling');});
    setTimeout(function(){ tops[0].style.background=pip(a); tops[1].style.background=pip(c); },300);
    setTimeout(function(){ wraps.forEach(function(w){w.classList.remove('rolling');}); },720);
    NN.toast&&NN.toast('Rolled '+a+' and '+c+(a===c?'. Doubles.':'.'));
  }
  return prop('nick-dice',0,0,0,34,b,{onTap:roll});
};
/* a glass paperweight with a pressed flower inside */
NN.buildWeight = function(){
  var b=stage3(110,110), root=el('div'); css(root,{position:'absolute',left:'55px',top:'55px',transformStyle:'preserve-3d'}); b.appendChild(root);
  var lx='calc(50% + var(--lx,-.4)*28%)', ly='calc(50% + var(--ly,-.4)*28%)';
  disc(root,84,0,'radial-gradient(circle,'+lc('#c4dcea')+' 0,'+lc('#84b4cf')+' 70%,'+lc('#4c8099')+')',{boxShadow:'0 0 0 .6px rgba(0,20,40,.35)'});
  for(var k=0;k<7;k++) layer(root,{width:'22px',height:'12px',left:'-1px',top:'-6px',borderRadius:'60% 100% 100% 60%',background:'linear-gradient(90deg,'+lc('#f8bfd2')+','+lc('#e5708f')+')',transformOrigin:'0 50%',transform:'translateZ(5px) rotate('+(k*51+12)+'deg)'});
  disc(root,10,6,'radial-gradient(circle,'+lc('#ffe27a')+','+lc('#dc9c1c')+')');
  for(var i=0;i<10;i++){ var rr=84*Math.sqrt(1-Math.pow(i/10.5,2)); disc(root,rr,7+i*3.4,'radial-gradient(circle at '+lx+' '+ly+',rgba(255,255,255,.55) 0,rgba(210,236,250,.15) 24%,rgba(120,180,215,.1) 70%,rgba(60,120,170,.22))'); }
  disc(root,18,40,'radial-gradient(circle,rgba(255,255,255,.95),rgba(255,255,255,0) 70%)',{left:'-26px',top:'-30px'});
  return prop('nick-weight',0,0,0,42,b);
};
/* a rubber duck, seen from above. Squeak. */
NN.buildDuck = function(){
  var b=stage3(116,100);
  function svg(top){
    var f=function(c,d){return 'style="fill:'+lc(top?c:d)+'"';};
    var h='<svg viewBox="0 0 116 100" width="116" height="100" style="display:block;overflow:visible">'+
      '<path d="M18 50Q6 46 8 36Q20 40 26 46Z" '+f('#f4c21c','#b98a08')+'/>'+
      '<ellipse cx="50" cy="52" rx="35" ry="27" '+f('#f8cf2e','#b98a08')+'/>'+
      '<circle cx="84" cy="48" r="18" '+f('#f8cf2e','#b98a08')+'/>';
    if(top) h+='<path d="M96 40Q112 44 112 49Q112 55 96 56Q101 48 96 40Z" style="fill:'+lc('#f08a24')+'"/>'+
      '<path d="M28 40Q50 28 70 44Q50 62 28 60Z" style="fill:'+lc('#eeb90e')+';stroke:'+lc('#c08e06')+';stroke-width:1.5"/>'+
      '<circle cx="88" cy="40" r="2.8" style="fill:#1b1b22"/><circle cx="88" cy="57" r="2.8" style="fill:#1b1b22"/><ellipse cx="62" cy="40" rx="14" ry="6" style="fill:rgba(255,255,255,.3)"/>';
    return h+'</svg>';
  }
  for(var i=0;i<6;i++){ var l=layer(b,{left:0,top:0,width:'116px',height:'100px',transform:'translateZ('+(i*2.6)+'px)'}); l.innerHTML=svg(i===5); }
  return prop('nick-duck',0,0,0,18,b,{onTap:function(){ NN.toast&&NN.toast('Squeak.'); }});
};
/* a brass desk bell. Ding. */
NN.buildBell = function(){
  var b=stage3(110,110), root=el('div'); css(root,{position:'absolute',left:'55px',top:'55px',transformStyle:'preserve-3d'}); b.appendChild(root);
  var lx='calc(50% + var(--lx,-.4)*32%)', ly='calc(50% + var(--ly,-.4)*32%)';
  function brass(){return 'radial-gradient(circle at '+lx+' '+ly+','+lc('#fff1b4')+' 0,'+lc('#e4b444')+' 32%,'+lc('#a87a1a')+' 72%,'+lc('#6c4a0c')+')';}
  for(var i=0;i<3;i++) disc(root,92,i*2,brass(),{boxShadow:'0 0 0 .6px rgba(60,36,0,.4)'});
  var dome=el('div'); css(dome,{position:'absolute',left:0,top:0,transformStyle:'preserve-3d'}); root.appendChild(dome);
  for(var j=0;j<9;j++){ var rr=64*Math.sqrt(1-Math.pow(j/9.6,2)); disc(dome,rr,8+j*2.6,brass(),{boxShadow:'0 0 0 .5px rgba(60,36,0,.3)'}); }
  disc(dome,14,32,brass()); disc(dome,7,35,'radial-gradient(circle,'+lc('#fff6cc')+','+lc('#d9a63a')+')');
  return prop('nick-bell',0,0,0,36,b,{onTap:function(it){ var d=dome; d.classList.remove('ringing'); void d.offsetWidth; d.classList.add('ringing'); setTimeout(function(){d.classList.remove('ringing');},700); NN.toast&&NN.toast('Ding!'); }});
};
/* a framed photograph lying on the desk */
NN.buildFrame = function(){
  var b=stage3(132,106), wood=function(a,c){return 'linear-gradient(180deg,'+lc(a)+','+lc(c)+')';};
  var bx=box3d(114,88,9,{top:'#000',south:wood('#8a5a2e','#5c3a1c'),north:wood('#8a5a2e','#5c3a1c'),east:wood('#7a4f28','#4e3018'),west:wood('#7a4f28','#4e3018')});
  var t=bx.children[0]; t.style.boxSizing='border-box'; t.style.border='8px solid #8a5a2e'; t.style.borderRadius='2px';
  t.style.background='linear-gradient(115deg,rgba(255,255,255,.3) 0 16%,rgba(255,255,255,0) 17%),'+NN.PHOTOS.sea;
  t.style.boxShadow='inset 0 0 0 5px rgba(243,236,220,.96),inset 0 0 8px 5px rgba(0,0,0,.25)';
  t.style.filter='brightness(calc(.3 + var(--lit,1)*.7))';
  css(bx,{left:'9px',top:'9px'}); b.appendChild(bx);
  return prop('nick-frame',0,0,0,9,b);
};
/* a little barrel cactus in a clay pot, with one flower. It did warn you. */
NN.buildCactus = function(){
  var b=stage3(100,100), root=el('div'); css(root,{position:'absolute',left:'50px',top:'50px',transformStyle:'preserve-3d'}); b.appendChild(root);
  var lx='calc(50% + var(--lx,-.4)*28%)', ly='calc(50% + var(--ly,-.4)*28%)';
  for(var i=0;i<5;i++) disc(root,66-i*1.4,i*3.2,'radial-gradient(circle at '+lx+' '+ly+','+lc('#dc8460')+','+lc('#a95430')+' 70%,'+lc('#7a3a1e')+')');
  disc(root,72,16,'radial-gradient(circle at '+lx+' '+ly+','+lc('#e89870')+','+lc('#b25c36')+')');
  disc(root,58,17,'radial-gradient(circle,'+lc('#3d2b1f')+','+lc('#271a12')+')');
  var prof=[40,43,44,42,38,32,25,17];
  prof.forEach(function(r,k){ disc(root,r,19+k*3.4,'radial-gradient(circle at '+lx+' '+ly+',rgba(255,255,255,.28),rgba(255,255,255,0) 55%),repeating-conic-gradient(from 0deg,'+lc('#43945a')+' 0 11.25deg,'+lc('#2a6a3c')+' 11.25deg 22.5deg)',{boxShadow:'0 0 0 .5px rgba(0,30,10,.3)'}); });
  disc(root,30,46,'radial-gradient(circle,rgba(255,250,214,.9) 0 1.2px,transparent 1.8px) 0 0/7px 7px');
  for(var k=0;k<5;k++) layer(root,{width:'16px',height:'9px',left:'0',top:'-4.5px',borderRadius:'50% 100% 100% 50%',background:'linear-gradient(90deg,'+lc('#f7b7cc')+','+lc('#e4608a')+')',transformOrigin:'0 50%',transform:'translateZ(52px) rotate('+(k*72)+'deg)'});
  disc(root,7,53,'radial-gradient(circle,'+lc('#ffe27a')+','+lc('#dc9c1c')+')');
  return prop('nick-cactus',0,0,0,52,b,{onTap:function(){ NN.toast&&NN.toast('Ow. It did warn you.'); }});
};
NN.NICKS = [
  {id:'dice',name:'Dice',hint:'tap to roll',x:262,y:-214,r:8,build:NN.buildDice},
  {id:'weight',name:'Paperweight',hint:'glass and a flower',x:-268,y:34,r:0,build:NN.buildWeight},
  {id:'duck',name:'Rubber duck',hint:'tap for a squeak',x:34,y:166,r:-18,build:NN.buildDuck},
  {id:'cactus',name:'Cactus',hint:'small and sharp',x:-130,y:-292,r:0,build:NN.buildCactus},
  {id:'bell',name:'Desk bell',hint:'tap to ring',x:590,y:-104,r:0,build:NN.buildBell},
  {id:'frame',name:'Photo frame',hint:'a view of the sea',x:-70,y:306,r:-6,build:NN.buildFrame}
];
NN.nickById = function(id){ for(var i=0;i<NN.NICKS.length;i++) if(NN.NICKS[i].id===id) return NN.NICKS[i]; return null; };
/* put one on the desk. Without a spot it goes where the camera is looking. */
NN.addNick = function(id,spot){
  var d=NN.nickById(id); if(!d||S.byId['nick-'+id]) return null;
  var it=d.build(); it.x=spot?spot.x:d.x; it.y=spot?spot.y:d.y; it.r=spot?spot.r:d.r;
  S.add(it); S.dirtyLight=true; return it;
};
NN.removeNick = function(id){ var it=S.byId['nick-'+id]; if(it) S.remove(it); };

})();
