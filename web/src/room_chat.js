/* Chat: a grandmother's mail and writing desk. Every room is an envelope in a pigeonhole.
   The desk is seen from above at an angle. The pigeonhole cabinet stands up at the back, built from the same
   planes as the library but turned upright, so it has real depth: you look through each cubby at the envelope inside.
   Night is one green lamp. Day is a window with a lace curtain. */
(function(){
'use strict';
var NN=window.NN,el=NN.el,st=NN.state,clamp=NN.clamp,px=NN.px,plane=NN.plane,solid=NN.solid,lathe=NN.lathe;
function rnd(n){var x=Math.sin(n*12.9898)*43758.5453;return x-Math.floor(x);}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
function grp(parent,x,y,z,rot,cls){
  var g=el('div','og '+(cls||'')); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(x)+','+px(y)+','+px(z||0)+')'+(rot?' rotateZ('+rot+'deg)':'');
  parent.appendChild(g); return g;
}
function shade(g,x,y,w,h,rad){ return plane(g,'ssh',{x:x+7,y:y+9,z:.5,w:w,h:h,css:'border-radius:'+(rad||5)+'px'}); }
function lace(){
  return 'url("data:image/svg+xml;utf8,'+encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="46" height="46"><g fill="none" stroke="rgba(52,36,20,.34)" stroke-width="1.5"><circle cx="23" cy="23" r="11"/><circle cx="23" cy="23" r="4.5"/><path d="M0 23h8M38 23h8M23 0v8M23 38v8"/></g><g fill="rgba(52,36,20,.3)"><circle cx="0" cy="0" r="3"/><circle cx="46" cy="0" r="3"/><circle cx="0" cy="46" r="3"/><circle cx="46" cy="46" r="3"/></g></svg>')+'")';
}

NN.rooms.builders.chat=function(){
  var r=NN.makeRoom('chat',{axis:'xy',baseRx:41,label:'Chat: the mail desk',cls:'mail',skin:'letter',amp:.85});
  var LAMP={x:-122,y:-100};
  r.build=function(){
    r.world.innerHTML='';
    var railW=document.getElementById('rail').offsetWidth||72, availW=innerWidth-railW-6;
    r.zoom=clamp(Math.min(availW/372,innerHeight/860),.7,1.4);
    var viewW=availW/r.zoom, W=Math.round(clamp(viewW-14,280,440)), world=r.world;
    /* the room: wallpaper behind, the desk below */
    var gw=3000, wallH=1100;
    var wg=grp(world,0,-640,wallH,0,'wallg'); wg.style.transform+=' rotateX(-90deg)';
    plane(wg,'wallpaper',{x:-gw/2,y:0,z:0,w:gw,h:wallH});
    // a framed picture and a clock hang on the wall, so it feels like somebody's room
    plane(wg,'pic',{x:-W/2-140,y:300,z:4,w:96,h:124,html:'<i></i>'});
    plane(wg,'pic r2',{x:W/2+60,y:360,z:4,w:76,h:96,html:'<i></i>'});
    plane(world,'mdesk',{x:-760,y:-640,z:0,w:1520,h:1400});
    plane(world,'mapron',{x:-760,y:760,z:0,w:1520,h:60,rot:'rotateX(-90deg)'});
    plane(world,'mdeskshine',{x:-760,y:-640,z:.2,w:1520,h:1400});
    /* leather blotter, tooled in gold */
    var bl=grp(world,0,134,0,-2); plane(bl,'blotter',{x:-150,y:-106,z:.5,w:300,h:212});
    plane(bl,'bltr',{x:-150,y:-106,z:.6,w:300,h:212});
    /* things on the desk */
    pad(grp(world,-10,130,1,-4));
    inkwell(grp(world,120,60,0,0)); pen(grp(world,70,98,3.4,-62));
    teacup(grp(world,122,246,0,0));
    stamps(grp(world,-104,256,0.8,7));
    glasses(grp(world,-6,334,0,-12));
    bundle(grp(world,-146,52,0,8));
    lamp(grp(world,LAMP.x,LAMP.y,0,0));
    /* the pigeonholes stand at the back */
    r.org={}; organizer(world,W);
    /* light: the day window is a patch on the desk; the night lamp is a glow laid over the screen at the lamp's position */
    r.panes=plane(world,'mpanes',{x:-380,y:-290,z:.9,w:600,h:740,rot:'rotateZ(-8deg) skewX(-12deg)'});
    r.onTheme(NN.isDay());
    r.setBounds(-210,210,-70,300); r.panTo(r.pan.x,r.pan.y);
  };

  function organizer(world,W){
    var P=9, DT=5, BT=7, GH=34, DH=44, Dd=62, cols=4;
    NN.api.rooms().then(function(rooms){
      var n=rooms.length, rows=Math.max(2,Math.ceil(n/cols)), cw=(W-2*P-(cols-1)*DT)/cols, rh=Math.round(clamp(cw*1.45,92,128));
      var H=GH+rows*(rh+BT)+DH+8, oy=-244;
      var g=el('div','org'); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(-W/2)+','+px(oy)+','+px(H)+') rotateX(-90deg)';
      world.appendChild(g); r.org.g=g; r.org.H=H; r.org.D=Dd;
      // carcase
      plane(g,'obk',{x:P,y:GH,z:-Dd,w:W-2*P,h:H-GH,});
      solid(g,0,0,0,P,H,Dd,{front:true,right:true},'opost'); solid(g,W-P,0,0,P,H,Dd,{front:true,left:true},'opost');
      solid(g,-5,0,8,W+10,GH,Dd+8,{front:true,bottom:true},'ogal');
      plane(g,'ocrest',{x:W/2-34,y:-14,z:6,w:68,h:16,css:'border-radius:34px 34px 0 0/16px 16px 0 0'});
      solid(g,-5,H-DH+4,8,W+10,DH,Dd+8,{front:true},'obase');
      for(var rr=0;rr<rows;rr++){
        var y0=GH+rr*(rh+BT);
        solid(g,P,y0+rh,0,W-2*P,BT,Dd,{front:true,top:true,bottom:true},'oshelf');
        for(var c=1;c<cols;c++) solid(g,P+c*(cw+DT)-DT,y0,0,DT,rh,Dd,{front:true,left:true,right:true},'odiv');
      }
      // little drawers along the bottom
      var dn=4, dw=(W-2*P-(dn-1)*4)/dn;
      for(var d=0;d<dn;d++){
        var dx=P+d*(dw+4), dy=GH+rows*(rh+BT)+2;
        plane(g,'odrw',{x:dx,y:dy,z:2,w:dw,h:DH-6});
        lathe(g,dx+dw/2,dy+(DH-6)/2,3,[[5.4,0,'radial-gradient(circle at 36% 30%,#fff3b8,#c9a54a 55%,#7a5a1a)'],[3.2,2.4,'radial-gradient(circle at 36% 30%,#fff3b8,#c9a54a 60%)']]);
        plane(g,'olabel',{x:dx+dw/2-14,y:dy+3,z:3,w:28,h:7});
      }
      // envelopes
      rooms.forEach(function(rm,i){
        var rr2=Math.floor(i/cols), cc=i%cols, x0=P+cc*(cw+DT), y0=GH+rr2*(rh+BT);
        var ew=Math.round(cw-18), eh=Math.round(Math.min(rh-8,ew*1.3)), ex=x0+(cw-ew)/2, ey=y0+rh-eh;
        var col=rm.algo?NN.colorOf(rm.algo).css:(rm.mine?'hsl('+rm.hue+' 52% 34%)':(rm.adult?'hsl(350 58% 30%)':'hsl(214 22% 38%)'));
        // an older letter tucked in behind, for depth
        if(rnd(i+2)>.35) plane(g,'env ghost',{x:ex+(rnd(i)-.5)*8,y:ey+5,z:-Dd+22,w:ew,h:eh-5,rot:'rotateZ('+((rnd(i+9)-.5)*8).toFixed(1)+'deg)',css:'transform-origin:50% 100%'});
        var e=plane(g,'env'+(rm.online>=50?' air':''),{x:ex,y:ey,z:-26,w:ew,h:eh,rot:'rotateZ('+((rnd(i+4)-.5)*5).toFixed(1)+'deg)',css:'transform-origin:50% 100%;--c:'+col,
          html:'<i class="flap"></i><i class="stamp"></i><i class="wax"></i><b>'+esc(rm.name)+'</b><small>'+(rm.adult?'18+ · ':'')+rm.online+' here</small>'});
        e.dataset.act='room'; e.dataset.id=rm.id; e.tabIndex=0; e.setAttribute('role','button'); e.setAttribute('aria-label','Open the letter: '+rm.name+(rm.adult?', 18 and over':'')+', '+rm.online+' here');
        e.style.fontSize=clamp(ew/(Math.max(rm.name.replace(/^The /,'').length,5)*.46),8.5,17).toFixed(1)+'px';
      });
    });
  }

  /* ───────── things on the desk ───────── */
  function pad(g){
    shade(g,-62,-82,124,166,3);
    plane(g,'padsheet',{x:-62,y:-82,z:.8,w:124,h:166,html:'<p>Dear friends,</p><p>the kettle is on and the door is open. Pull up a chair, read what you like, and write back when you are ready.</p><p class="s">With love,</p>'});
    plane(g,'padsheet pb',{x:-58,y:-86,z:.5,w:124,h:166,rot:'rotateZ(3deg)'});
  }
  function inkwell(g){
    shade(g,-18,-18,36,36,18);
    lathe(g,0,0,0,[[17,0,'#14213d'],[17,3,'radial-gradient(circle at 36% 30%,#6f86c8,#1a2a52 60%,#0a1226)'],[17,7,'radial-gradient(circle at 36% 30%,#6f86c8,#1a2a52 60%,#0a1226)'],[17,11,'radial-gradient(circle at 36% 30%,#7b92d4,#22346a 60%,#0a1226)'],[17,14,'radial-gradient(circle at 36% 30%,#8aa0de,#27407f 60%)'],[9,17,'radial-gradient(circle at 36% 30%,#d5e0ff,#5a76c4)'],[10.5,20,'radial-gradient(circle at 36% 30%,#fff0b0,#c9a54a 60%,#7a5a1a)'],[7,22.5,'radial-gradient(circle,#1a2a52,#050a18)']]);
  }
  function pen(g){
    shade(g,-52,-4,104,9,4);
    plane(g,'penbody',{x:-52,y:-4.5,z:0,w:96,h:9,css:'border-radius:5px 3px 3px 5px;background:linear-gradient(180deg,#566090,#10132a 45%,#06081a);box-shadow:inset 0 1px 0 rgba(255,255,255,.35)'});
    plane(g,'penband',{x:-8,y:-4.6,z:.4,w:5,h:9.2,css:'background:linear-gradient(180deg,#fff3b8,#b8923a)'});
    plane(g,'pennib',{x:44,y:-3,z:0,w:14,h:6,css:'clip-path:polygon(0 0,100% 50%,0 100%);background:linear-gradient(180deg,#fff3b8,#a98532)'});
  }
  function teacup(g){
    plane(g,'doily',{x:-58,y:-58,z:.3,w:116,h:116,css:'border-radius:50%'});
    shade(g,-34,-34,70,70,35);
    lathe(g,0,0,0,[[35,.6,'radial-gradient(circle at 36% 30%,#fff,#e8e2d6 70%,#cfc7b6)'],[33,1.4,'radial-gradient(circle,#f4efe4,#dcd4c2)']]);
    lathe(g,26,0,5,[[9,0,'transparent','border:4.5px solid #f4efe4;box-sizing:border-box'],[9,3,'transparent','border:4.5px solid #ebe5d8;box-sizing:border-box'],[9,6,'transparent','border:4.5px solid #f4efe4;box-sizing:border-box']]);
    var sl=[]; for(var i=0;i<=8;i++) sl.push([23,2+i*2,'radial-gradient(circle at 36% 30%,#fff,#ece6da 60%,#d4ccba)']);
    lathe(g,0,0,0,sl);
    lathe(g,0,0,0,[[20,17.5,'radial-gradient(circle at 40% 36%,#d99a58,#9b5a22 70%,#6d3a12)'],[22.5,18.4,'transparent','border:2px solid #fff;box-sizing:border-box;border-radius:50%']]);
    plane(g,'wisp',{x:-8,y:-9,z:19,w:16,h:30,rot:'rotateX(-40deg)'}); plane(g,'wisp w2',{x:2,y:-3,z:19,w:12,h:26,rot:'rotateX(-40deg)'});
  }
  function stamps(g){
    shade(g,-60,-44,120,84,2);
    var cols=['#b4423a','#2f6b8f','#d1a93d','#3f7d52','#7a4a8f','#c9663a'];
    plane(g,'stsheet',{x:-60,y:-44,z:0,w:120,h:84});
    for(var i=0;i<6;i++){ var cx=-56+(i%3)*38, cy=-40+Math.floor(i/3)*40;
      plane(g,'st',{x:cx,y:cy,z:.5,w:34,h:36,css:'--c:'+cols[i]}); }
  }
  function glasses(g){
    shade(g,-44,-14,88,28,12);
    [-20,20].forEach(function(cx){ plane(g,'lens',{x:cx-15,y:-15,z:2.5,w:30,h:30,css:'border-radius:50%'}); });
    plane(g,'bridge',{x:-6,y:-3,z:2.5,w:12,h:2.4,css:'background:#c9a54a;border-radius:2px'});
    plane(g,'temple',{x:-36,y:-12,z:2.5,w:3,h:44,rot:'rotateZ(8deg)',css:'background:#a98532'}); plane(g,'temple',{x:35,y:-12,z:2.5,w:3,h:44,rot:'rotateZ(-8deg)',css:'background:#a98532'});
  }
  function bundle(g){
    shade(g,-38,-24,76,48,3);
    solid(g,-38,-24,10,76,48,10,{front:'linear-gradient(90deg,transparent 0 40%,rgba(160,40,36,.9) 40% 44%,transparent 44%),linear-gradient(180deg,transparent 0 46%,rgba(160,40,36,.9) 46% 50%,transparent 50%),linear-gradient(160deg,#f6eedb,#e0d2b2)',bottom:'repeating-linear-gradient(0deg,#f0e7d3 0 2px,#cdbf9f 2px 3px)',left:'#cfc2a2',right:'#bfb190'},'bun');
  }
  function seal(g){
    shade(g,-14,-14,28,28,14);
    lathe(g,0,0,0,[[11,.6,'radial-gradient(circle at 36% 30%,#d65a5a,#8a1e24 65%,#5a1015)'],[12,1.4,'radial-gradient(circle at 36% 30%,#e26a6a,#9a2a2f 65%,#5a1015)'],[7.5,2.4,'radial-gradient(circle at 36% 30%,#a02a30,#7a161c)']]);
    plane(g,'rod',{x:12,y:-3,z:.5,w:54,h:7,rot:'rotateZ(14deg)',css:'background:linear-gradient(180deg,#d65a5a,#6a1218);border-radius:3px'});
  }
  function lamp(g){
    shade(g,-34,-30,70,60,28);
    lathe(g,0,0,0,[[26,0,'#1d3a2c'],[24,2,'radial-gradient(circle at 36% 30%,#d9b560,#7a5a1a)'],[22,4,'radial-gradient(circle at 36% 30%,#d9b560,#7a5a1a)']]);
    plane(g,'lstem',{x:-3.5,y:-3.5,z:0,w:7,h:7,css:'border-radius:50%;background:radial-gradient(circle at 36% 30%,#fff3b8,#a98532)'});
    var z=[[31,44],[29,48],[25,53],[19,58],[11,62]];
    lathe(g,0,0,0,z.map(function(q){return [q[0],q[1],'radial-gradient(circle at 36% 30%,rgba(160,230,180,.95),rgba(30,110,76,.92) 55%,rgba(10,60,40,.95))'];}));
    lathe(g,0,0,0,[[7,62,'radial-gradient(circle at 36% 30%,#fff3b8,#b8923a)'],[3,64,'#8a6a2c']]);
    r.lampEl=plane(g,'lamptop',{x:-1,y:-1,z:50,w:2,h:2});
    plane(g,'lstem2',{x:-2,y:-2,z:5,w:4,h:4,css:'background:#a98532;border-radius:50%'});
  }

  r.glow=el('div','nglow'); r.glow.setAttribute('aria-hidden','true'); r.el.insertBefore(r.glow,r.fx);
  r.tick=function(){
    if(!r.lampEl||NN.isDay()) return;
    var b=r.lampEl.getBoundingClientRect(), gs=r.zoom||1;
    r.glow.style.setProperty('--gx',(b.left+b.width/2).toFixed(0)+'px'); r.glow.style.setProperty('--gy',(b.top+b.height/2).toFixed(0)+'px'); r.glow.style.setProperty('--gs',gs.toFixed(2));
  };
  r.onTheme=function(day){
    if(!r.panes) return;
    r.panes.style.display=day?'block':'none';
    r.el.style.setProperty('--lace',lace());
  };
  r.act=function(t){ if(t.dataset.act==='room') NN.openRoom(t.dataset.id); };
  r.el.addEventListener('keydown',function(e){ if((e.key==='Enter'||e.key===' ')&&e.target.dataset&&e.target.dataset.act){ e.preventDefault(); r.act(e.target); } });
  r.resize=function(){ var x=r.pan.x,y=r.pan.y; r.build(); r.panTo(x,y); };
  r.resizeIfNeeded=function(){ if(r.stale){ r.stale=false; r.resize(); } };
  r.org={};
  function key(){ return st.joined.join('|')+'#'+(st.books||[]).map(function(b){return b.id+b.name+b.hue;}).join('|'); }
  var lastKey=key();
  r.refreshBooks=function(){ lastKey=key(); r.resize(); };
  r.enter=function(){ if(key()!==lastKey) r.refreshBooks(); };
  r.build();
  NN.particles(r,{n:36,day:[255,250,236,.5],night:[255,214,150,.8],vy:-.004,vx:.003});
  return r;
};
})();
