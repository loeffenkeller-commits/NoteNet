/* Me: a phone on a table. It slides in from the bottom-left corner, settles in the middle, then the camera
   drops straight down onto it until the screen fills yours. The settings are real, they live on that screen,
   and every row pushes a new page the way a phone does. */
(function(){
'use strict';
var NN=window.NN,el=NN.el,st=NN.state,S=NN.scene,clamp=NN.clamp,px=NN.px,plane=NN.plane,lathe=NN.lathe;
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
function lerp(a,b,u){return a+(b-a)*u;}
function ease(u){return u<.5?4*u*u*u:1-Math.pow(-2*u+2,3)/2;}
function grp(parent,x,y,z,rot){
  var g=el('div','og'); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(x)+','+px(y)+','+px(z||0)+')'+(rot?' rotateZ('+rot+'deg)':'');
  parent.appendChild(g); return g;
}
var W=306,H=640,D=9,RAD=46,SB=9;
var ICON={
  sun:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.8v2.6M12 18.6v2.6M2.8 12h2.6M18.6 12h2.6M5.5 5.5l1.8 1.8M16.7 16.7l1.8 1.8M5.5 18.5l1.8-1.8M16.7 7.3l1.8-1.8"/></svg>',
  moon:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M19.5 14.6A8 8 0 0 1 9.4 4.5a8 8 0 1 0 10.100 10.100z"/></svg>',
  half:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="8.4"/><path d="M12 3.6v16.800a8.400 8.400 0 0 0 0-16.800z" fill="currentColor"/></svg>',
  phone:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="7" y="2.8" width="10" height="18.400" rx="2.600"/><path d="M10.800 18.300h2.400"/></svg>',
  desk:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="5.500" width="18" height="13" rx="2.200"/><path d="M7 9.500h5M7 13h3.200"/><circle cx="16.300" cy="13.200" r="2.200"/></svg>',
  globe:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/></svg>',
  tag:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.500 12.500V4.500h8l9 9-8 8z"/><circle cx="8" cy="9" r="1.300"/></svg>',
  heart:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20.500C5 15 2.500 11.500 2.500 8 2.500 5.400 4.500 3.500 7 3.500c2 0 3.900 1.200 5 3 1.100-1.800 3-3 5-3 2.500 0 4.500 1.900 4.500 4.500 0 3.500-2.500 7-9.500 12.500z"/></svg>',
  chev:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 5l7 7-7 7"/></svg>',
  back:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg>',
  check:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.500l4.500 4.500L19 7.500"/></svg>'
};
var THEMES=[['auto','Auto','Follows your device.','half'],['day','Day','Sunlight and pale birch.','sun'],['night','Night','Moonlight and dark oak.','moon']];
var MODES=[['custom-desk','Custom desk','Depth, light, and a desk you can rearrange.'],['standard-desk','Standard desk','The same desk, fixed in place.'],
           ['custom-plain','Custom plain','No depth. You can still move the buttons.'],['standard-plain','Standard plain','No depth, nothing to move.']];
function modeName(m){for(var i=0;i<MODES.length;i++)if(MODES[i][0]===m)return MODES[i][1];return m;}

NN.rooms.builders.me=function(){
  var r=NN.makeRoom('me',{axis:'none',baseRx:32,label:'Me: your phone and its settings',cls:'mroom',skin:'phone',amp:.6});
  r.wash=el('div','mewash'); r.wash.setAttribute('aria-hidden','true'); r.el.insertBefore(r.wash,r.fx);
  r.sunl=el('div','mesun'); r.sunl.setAttribute('aria-hidden','true'); r.el.insertBefore(r.sunl,r.fx);
  r.glow=el('div','meglow'); r.glow.setAttribute('aria-hidden','true'); r.el.insertBefore(r.glow,r.fx);
  r.done=false; r.t0=0;

  r.build=function(){
    var w=r.world; w.innerHTML='';
    var railW=document.getElementById('rail').offsetWidth||72, availW=innerWidth-railW-6;
    r.zF=clamp(Math.min((availW-6)/W,(innerHeight-(innerWidth>700?96:14))/H),.55,1.3);
    r.zS=clamp(Math.min(availW/(W*1.3),innerHeight/(H*1.15)),.42,.9);
    r.cx=railW/2+innerWidth/2; r.cy=innerHeight/2;
    r.el.style.setProperty('--gx',r.cx+'px'); r.el.style.setProperty('--gy',r.cy+'px'); r.el.style.setProperty('--gr',Math.round(H*r.zF*.8)+'px');
    plane(w,'mtable',{x:-760,y:-860,z:0,w:1520,h:1700});
    plane(w,'mtshine',{x:-760,y:-860,z:.2,w:1520,h:1700});
    props(w);
    r.shad=grp(w,0,0,0); plane(r.shad,'mshad',{x:-W/2+6,y:-H/2+12,z:.5,w:W,h:H,css:'border-radius:'+RAD+'px'});
    plane(r.shad,'mshad s2',{x:-W/2+1,y:-H/2+3,z:.7,w:W,h:H,css:'border-radius:'+RAD+'px'});
    r.ph=grp(w,0,0,0); chassis(r.ph);
    r.scr=plane(r.ph,'pscr ptr',{x:-W/2+SB,y:-H/2+SB,z:D+.5,w:W-2*SB,h:H-2*SB,css:'border-radius:'+(RAD-SB)+'px'});
    r.scr.dataset.nopan='1';
    plane(r.ph,'psheen',{x:-W/2+SB,y:-H/2+SB,z:D+1.4,w:W-2*SB,h:H-2*SB,css:'border-radius:'+(RAD-SB)+'px'});
    ui(r);
    r.apply(r.done?1:0,r.done?1:0);
    r.onTheme(NN.isDay());
  };

  function props(w){
    // a pencil, a notebook and a mug, so the table belongs to somebody
    var pe=grp(w,-210,-330,0,-24);
    plane(pe,'lsh2',{x:-70,y:-3,z:.4,w:150,h:11,css:'border-radius:5px'});
    plane(pe,'pencil',{x:-74,y:-5,z:2.4,w:124,h:10,css:'border-radius:1px'});
    plane(pe,'pnib',{x:50,y:-5,z:2.4,w:24,h:10,css:'clip-path:polygon(0 0,100% 50%,0 100%)'});
    plane(pe,'plead',{x:68,y:-1.6,z:2.5,w:6,h:3.2,css:'clip-path:polygon(0 0,100% 50%,0 100%)'});
    plane(pe,'pera',{x:-82,y:-5,z:2.4,w:10,h:10,css:'border-radius:2px'});
    var nb=grp(w,215,-300,0,9);
    plane(nb,'lsh2',{x:-96,y:-128,z:.4,w:200,h:262,css:'border-radius:6px'});
    for(var i=0;i<4;i++) plane(nb,'npage',{x:-99+i*.5,y:-130+i*.7,z:1+i*1.2,w:198,h:260,css:'border-radius:3px'});
    plane(nb,'ncover',{x:-102,y:-134,z:6.4,w:198,h:262,css:'border-radius:5px'});
    plane(nb,'nlabel',{x:-62,y:-86,z:7,w:118,h:54,html:'<b>Notes</b><small>do not lose</small>'});
    for(var j=0;j<9;j++) plane(nb,'nring',{x:-108,y:-118+j*28,z:7,w:16,h:8,css:'border-radius:4px'});
    var mg=grp(w,205,330,0);
    plane(mg,'lsh2',{x:-44,y:-40,z:.4,w:100,h:100,css:'border-radius:50%'});
    lathe(mg,0,0,2,[[44,0,'radial-gradient(circle at 36% 30%,#f4efe4,#cfc6b4 70%,#a79e8a)'],[44,10,'radial-gradient(circle at 36% 30%,#f9f5ea,#d8cfbc 70%)'],[34,10.4,'radial-gradient(circle at 40% 34%,#5b3a22,#2a160a 75%)'],[33,10.8,'radial-gradient(circle at 40% 34%,#6b4528,#2a160a 80%)']]);
    plane(mg,'mhandle',{x:40,y:-12,z:4,w:26,h:24,css:'border-radius:50%;border:7px solid #d8cfbc;box-sizing:border-box;background:transparent'});
    var ring=grp(w,-250,330,0); plane(ring,'ringstain',{x:-40,y:-40,z:.3,w:80,h:80,css:'border-radius:50%'});
  }

  function chassis(g){
    for(var i=0;i<6;i++){
      var l=24+i*7;
      plane(g,'pedge',{x:-W/2,y:-H/2,z:.4+i*(D-.4)/6,w:W,h:H,css:'border-radius:'+RAD+'px;background:linear-gradient(135deg,hsl(215 8% '+(l+26)+'%),hsl(215 8% '+(l+4)+'%) 48%,hsl(215 8% '+(l+16)+'%))'});
    }
    // buttons on the sides
    plane(g,'pbtn',{x:W/2-.5,y:-150,z:3.2,w:4,h:76,css:'border-radius:2px'});
    plane(g,'pbtn',{x:-W/2-3.5,y:-170,z:3.2,w:4,h:44,css:'border-radius:2px'});
    plane(g,'pbtn',{x:-W/2-3.5,y:-110,z:3.2,w:4,h:44,css:'border-radius:2px'});
    plane(g,'pbtn',{x:-W/2-3.5,y:-208,z:3.2,w:4,h:18,css:'border-radius:2px'});
    plane(g,'pface',{x:-W/2+.5,y:-H/2+.5,z:D,w:W-1,h:H-1,css:'border-radius:'+(RAD-.5)+'px'});
  }

  /* where the phone is, for u1 = slide (0..1) and u2 = settle and straighten (0..1) */
  r.apply=function(u1,u2){
    var x=lerp(-350,0,u1), y=lerp(660,0,u1), rot=lerp(-36,-4,u1)+4*u2, z=Math.sin(u1*Math.PI)*16;
    r.ph.style.transform='translate3d('+px(x)+','+px(y)+','+px(z)+') rotateZ('+rot.toFixed(2)+'deg)';
    r.shad.style.transform='translate3d('+px(x+z*.5)+','+px(y+z*.7)+',0) rotateZ('+rot.toFixed(2)+'deg)';
    r.zoom=lerp(r.zS,r.zF,u2); r.o.baseRx=lerp(32,0,u2); r.dirty=true;
    r.el.style.setProperty('--gk',u1.toFixed(3));
  };
  r.tick=function(dt,now){
    if(r.done) return;
    var t=now-r.t0, u1=ease(clamp(t/950,0,1)), u2=ease(clamp((t-1250)/900,0,1));
    r.apply(u1,u2);
    if(u2>=1){ r.done=true; r.el.classList.add('zoomed'); }
  };
  r.enter=function(){
    if(r._fresh){ r._fresh=false; } else r.build();
    r.t0=performance.now(); r.done=!!NN.reduced; r.el.classList.toggle('zoomed',r.done);
    if(r.done) r.apply(1,1); else r.apply(0,0);
    if(r.home) r.home();
  };
  r.resize=function(){ r.build(); };
  r.resizeIfNeeded=function(){ if(r.stale){ r.stale=false; r.build(); } };
  r.onTheme=function(day){ r.el.classList.toggle('night',!day); };
  r.leave=function(){ r.done=false; };
  r.build(); r._fresh=true;
  r.el.addEventListener('keydown',function(e){ if(e.key==='Escape'&&r.back&&!document.body.classList.contains('sheets-open')){ if(r.depth&&r.depth()>1){ e.preventDefault(); r.back(); } } });
  NN.particles(r,{n:26,day:[255,250,230,.5],night:[190,210,255,.7],vy:-.002,vx:.004,size:1,sw:3600});
  return r;
};

/* ───────── what is on the screen ───────── */
function ui(r){
  var host=r.scr; host.innerHTML='';
  var d=new Date(), stat=el('div','pstat'); stat.innerHTML='<b>'+esc(d.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'}).replace(/\s?[AP]M/i,''))+'</b><i class="pcam"></i><span class="pbat" aria-hidden="true"><u></u></span>';
  var pages=el('div','ppages'), bar=el('button','phbar'); bar.type='button'; bar.setAttribute('aria-label','Back to the first page of settings');
  host.appendChild(stat); host.appendChild(pages); host.appendChild(bar);
  var stack=[];
  function rootRow(o){ return row(o); }
  function row(o){
    var b=el(o.go||o.sw||o.radio?'button':'div','prow'); if(b.tagName==='BUTTON') b.type='button';
    var left='';
    if(o.icon) left+='<i class="pchip" style="--c:'+(o.color||'#6b7385')+'">'+ICON[o.icon]+'</i>';
    b.innerHTML=left+'<span class="ptxt"><b>'+esc(o.label)+'</b>'+(o.small?'<small>'+esc(o.small)+'</small>':'')+'</span>'+(o.value?'<em>'+esc(o.value)+'</em>':'')+(o.go?ICON.chev:'')+(o.radio?'<u class="pck">'+ICON.check+'</u>':'')+(o.sw?'<s class="psw"><i></i></s>':'');
    if(o.go) b.addEventListener('click',o.go);
    if(o.radio){ b.setAttribute('role','radio'); b.setAttribute('aria-checked',o.on?'true':'false'); }
    if(o.sw){ b.setAttribute('role','switch'); b.setAttribute('aria-checked',o.on?'true':'false'); b.addEventListener('click',function(){ var v=b.getAttribute('aria-checked')!=='true'; b.setAttribute('aria-checked',v?'true':'false'); o.sw(v); }); }
    return b;
  }
  function group(parent,rows,note){
    var g=el('div','pgrp'); rows.forEach(function(x){g.appendChild(x);}); parent.appendChild(g);
    if(note){ var n=el('p','pnote'); n.textContent=note; parent.appendChild(n); }
    return g;
  }
  function radios(parent,items,cur,pick,note){
    var g=el('div','pgrp'); g.setAttribute('role','radiogroup'); var rows=[];
    items.forEach(function(it){
      var b=row({label:it[1],small:it[2],radio:true,on:it[0]===cur,icon:it[3]}); b.addEventListener('click',function(){ rows.forEach(function(x){x.setAttribute('aria-checked',x===b?'true':'false');}); pick(it[0]); }); rows.push(b); g.appendChild(b);
    });
    parent.appendChild(g); if(note){ var n=el('p','pnote'); n.textContent=note; parent.appendChild(n); }
  }
  function open(title,build,from){
    var p=el('section','ppg in'), body=el('div','pbody'); p.setAttribute('aria-label',title);
    var head=el('header','phead');
    if(stack.length){ var bk=el('button','pback'); bk.type='button'; bk.innerHTML=ICON.back+'<span>'+esc(from||'Settings')+'</span>'; bk.addEventListener('click',back); head.appendChild(bk); }
    var h=el('h2','ptitle'); h.textContent=title; h.tabIndex=-1; head.appendChild(h);
    p.appendChild(head); p.appendChild(body); build(body,p);
    var prev=stack[stack.length-1]; if(prev) prev.classList.add('under');
    pages.appendChild(p); stack.push(p); void p.offsetWidth; p.classList.remove('in');
    if(stack.length>1){ try{h.focus({preventScroll:true});}catch(e){} }
    return p;
  }
  function back(){
    if(stack.length<2) return; var p=stack.pop(); p.classList.add('out'); setTimeout(function(){p.remove();},380);
    var prev=stack[stack.length-1]; prev.classList.remove('under'); if(stack.length===1) paintMain(prev.querySelector('.pbody'));
  }
  r.back=back; r.depth=function(){return stack.length;};
  r.home=function(){ while(stack.length>1){ var p=stack.pop(); p.remove(); } if(stack[0]){ stack[0].classList.remove('under'); paintMain(stack[0].querySelector('.pbody')); stack[0].scrollTop=0; } };
  bar.addEventListener('click',function(){ while(stack.length>1) back(); });

  function paintMain(body){
    body.innerHTML='';
    var col=st.nameColorOn&&st.nameColor?NN.colorOf(st.nameColor).css:'#58657d', cn=st.nameColor?NN.colorOf(st.nameColor).name:null;
    var me=el('div','pme'); me.innerHTML='<i class="pav" style="--c:'+col+'">'+esc((st.name||'?').charAt(0).toUpperCase())+'</i><span><b>'+esc(st.name)+'</b><small>@'+esc(st.user)+' · '+st.joined.length+' views joined</small></span>';
    body.appendChild(me);
    var th=THEMES.filter(function(t){return t[0]===(st.theme||'auto');})[0];
    group(body,[
      row({icon:'tag',color:'#7a8bd0',label:'Your name',value:st.name,go:rename})
    ]);
    group(body,[
      row({icon:'sun',color:'#e0a02a',label:'Appearance',value:th[1],go:appearance}),
      row({icon:'phone',color:'#4a7fd4',label:'Screen style',value:modeName(st.mode),go:screenStyle})
    ]);
    group(body,[
      row({icon:'desk',color:'#b4764a',label:'Your desk',value:st.mix?'Mixed':'One view',go:desk}),
      row({icon:'globe',color:'#2f9b8a',label:'Language',value:st.language,go:language})
    ]);
    group(body,[
      row({icon:'tag',color:cn?col:'#8a7aa8',label:'Name color',value:cn||'None',go:nameColor}),
      row({icon:'heart',color:'#d24a62',label:'LoveNote',value:st.sentLoveNote===NN.MONTHLY.month?'Sent':'1 to send',go:love})
    ]);
    var f=el('p','pnote pfoot'); f.textContent='Everything here is saved on this device for now.'; body.appendChild(f);
  }
  function rename(){ open('Your name',function(b){
    var f=el('input','pfield'); f.type='text'; f.maxLength=30; f.value=st.name==='You'?'':st.name; f.placeholder='Your name'; f.setAttribute('aria-label','Your name'); b.appendChild(f);
    var s=el('button','pbtn2'); s.type='button'; s.textContent='Save name';
    s.addEventListener('click',function(){ NN.api.setName(f.value).then(function(v){ NN.toast('Hello, '+v+'. Your library has your name on it now.'); NN.refreshBooks&&NN.refreshBooks(); back(); }).catch(function(e){NN.toast(e.message);}); });
    b.appendChild(s);
    var n=el('p','pnote'); n.textContent='Your library and your shelf carry this name. Your @username stays as it is.'; b.appendChild(n);
  }); }
  function appearance(){ open('Appearance',function(b){
    radios(b,THEMES,st.theme||'auto',function(v){ st.theme=v; NN.saveState(); NN.applyTheme(); },'Day and night change every room: the wood, the light and the weather.');
  }); }
  function screenStyle(){ open('Screen style',function(b){
    radios(b,MODES,st.mode,function(v){
      NN.setMode(v);
      if(v.indexOf('plain')>=0){ NN.toast('Plain screens are on. Tabs open as simple lists.'); }
    },'Desk styles have depth and rooms. Plain styles are flat and light.');
  }); }
  function desk(){ open('Your desk',function(b){
    group(b,[
      row({label:'Mix views',small:'Show notes from every view together. Off shows only one.',sw:function(v){st.mix=v;if(v)st.only=null;else if(!st.only)st.only=st.joined[0]||null;NN.saveState();NN.applyFilter();},on:st.mix}),
      row({label:'Lamp',small:'The lamp on the desk, switched from here.',sw:function(v){if(v!==S.lamp.switch)S.toggleLamp();},on:S.lamp.switch})
    ]);
    var tl=el('button','pbtn2'); tl.type='button'; tl.textContent='Tilt with my phone';
    tl.addEventListener('click',function(){NN.enableGyro&&NN.enableGyro().then(function(x){NN.toast(x==='granted'?'Move your phone to look around.':'Tilt is not available here.');});}); b.appendChild(tl);
    var rl=el('button','pbtn2 soft'); rl.type='button'; rl.textContent='Put everything back'; rl.addEventListener('click',function(){try{localStorage.removeItem('nn.layout');}catch(e){} location.reload();}); b.appendChild(rl);
    var n=el('p','pnote'); n.textContent='Put everything back resets where you moved the desk and the rail buttons.'; b.appendChild(n);
  }); }
  function language(){ open('Language',function(b){
    var g=el('div','pgrp'); g.setAttribute('role','radiogroup'); var rows=[];
    NN.LANGS.forEach(function(l){ var x=row({label:l,radio:true,on:l===st.language}); x.addEventListener('click',function(){ rows.forEach(function(y){y.setAttribute('aria-checked',y===x?'true':'false');}); st.language=l; NN.saveState(); NN.refreshNotes(); NN.toast('Reading in '+l); }); rows.push(x); g.appendChild(x); });
    b.appendChild(g); var n=el('p','pnote'); n.textContent='Notes in other languages are translated for you. The original is one tap away.'; b.appendChild(n);
  }); }
  function nameColor(){ open('Name color',function(b){
    var jn=st.nameColor?NN.colorOf(st.nameColor):null;
    if(jn){
      var card=el('div','pme small'); card.innerHTML='<i class="pav" style="--c:'+jn.css+'">'+esc((st.name||'?').charAt(0).toUpperCase())+'</i><span><b>'+esc(jn.name)+'</b><small>Worn for 7 days or more</small></span>'; b.appendChild(card);
      group(b,[row({label:'Show my name in '+jn.name+' color',sw:function(v){st.nameColorOn=v;NN.saveState();},on:st.nameColorOn})],'You wear this color in chat and answers. It lapses after 4 months without activity there.');
    } else { var n=el('p','pnote'); n.textContent='Join a view for 7 days and you can wear its color on your name in chat.'; b.appendChild(n); }
  }); }
  function love(){ open('LoveNote',function(b){
    radios(b,[['Single','Single'],['Dating','Dating'],['Married','Married']],st.relationship,function(v){st.relationship=v;NN.saveState();},'Dating or married limits LoveNotes to your close friends. You get one heart a month, anonymous or signed.');
    var s=el('button','pbtn2'); s.type='button'; s.textContent='Send a LoveNote'; s.addEventListener('click',function(){NN.openSendLove();}); b.appendChild(s);
    var h=el('button','pbtn2 soft'); h.type='button'; h.textContent='Drop the demo heart on my desk'; h.addEventListener('click',function(){ NN.leaveRoom(); NN.closeSheets(); setTimeout(function(){NN.dropHeart(true);},500); }); b.appendChild(h);
  }); }

  open('Settings',function(b){ paintMain(b); });
}
})();
