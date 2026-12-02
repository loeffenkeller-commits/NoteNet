/* Events: a lawn. MonoQuestion is a chalkboard on an easel, TheTalk is the notice board with a little roof,
   Monoplace (18+) is the striped tent. Day is full sun with dappled shade under two big trees. Night is moonlight,
   fireflies and a string of lights. Everything stands on the grass with real height, so tilting the screen moves it. */
(function(){
'use strict';
var NN=window.NN,el=NN.el,st=NN.state,clamp=NN.clamp,px=NN.px,plane=NN.plane,solid=NN.solid,lathe=NN.lathe,quad=NN.quad,stand=NN.stand;
function rnd(n){var x=Math.sin(n*12.9898)*43758.5453;return x-Math.floor(x);}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
function grp(parent,x,y,z,rot,cls){
  var g=el('div','og '+(cls||'')); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(x)+','+px(y)+','+px(z||0)+')'+(rot?' rotateZ('+rot+'deg)':'');
  parent.appendChild(g); return g;
}
function shade(g,x,y,w,h,rad){ return plane(g,'lsh',{x:x+9,y:y+11,z:.4,w:w,h:h,css:'border-radius:'+(rad||6)+'px'}); }

NN.rooms.builders.events=function(){
  var r=NN.makeRoom('events',{axis:'xy',baseRx:34,label:'Events: the lawn',cls:'lawn',skin:'paper',amp:.9});
  r.wash=el('div','lwash'); r.wash.setAttribute('aria-hidden','true'); r.el.insertBefore(r.wash,r.fx);
  r.sun=el('div','lsun'); r.sun.setAttribute('aria-hidden','true'); r.el.insertBefore(r.sun,r.fx);
  r.bulbs=[];

  r.build=function(){
    r.world.innerHTML=''; r.bulbs=[];
    var railW=document.getElementById('rail').offsetWidth||72, availW=innerWidth-railW-6;
    r.zoom=clamp(Math.min(availW/372,innerHeight/860),.7,1.4);
    var w=r.world;
    /* the ground */
    plane(w,'grass',{x:-600,y:-700,z:0,w:1200,h:1400});
    plane(w,'mow',{x:-600,y:-700,z:.1,w:1200,h:1400});
    var dap=plane(w,'dapple',{x:-440,y:-640,z:.3,w:760,h:640});
    var dap2=plane(w,'dapple d2',{x:-60,y:90,z:.3,w:620,h:620});
    stones(w);
    /* things you can tap */
    tent(w,-104,-262);
    board(w,94,-150);
    easel(w,-16,74);
    blanket(grp(w,118,292,.6,-9));
    flowers(w);
    bunting(w);
    trees(w);
    r.setBounds(-200,200,-90,200); r.panTo(r.pan.x,r.pan.y);
    r.onTheme(NN.isDay());
  };

  function stones(w){
    var pts=[[-70,470],[-40,410],[-62,350],[-28,300],[-48,244],[-14,196],[-30,150]];
    pts.forEach(function(p,i){
      var a=44+rnd(i)*14, b=32+rnd(i+3)*8, g=grp(w,p[0],p[1],0,(rnd(i+7)-.5)*40);
      plane(g,'lsh',{x:-a/2+5,y:-b/2+6,z:.3,w:a,h:b,css:'border-radius:50%'});
      plane(g,'stone',{x:-a/2,y:-b/2,z:.8,w:a,h:b,css:'border-radius:46% 54% 50% 50%/55% 50% 50% 45%'});
    });
  }

  /* ───────── MonoQuestion: the chalkboard ───────── */
  function easel(w,x,y){
    var BW=150,BH=186,leg=70,Hs=BH+16+leg;
    var base=grp(w,x,y,0); base.style.transform+=' rotateX(7deg)';
    shade(base,-BW/2-6,-10,BW+12,34,10);
    var g=stand(base,-BW/2,0,Hs);
    plane(g,'cbleg',{x:-4,y:BH+8,z:-10,w:9,h:leg+2,rot:'rotateZ(9deg)'}); plane(g,'cbleg',{x:BW-5,y:BH+8,z:-10,w:9,h:leg+2,rot:'rotateZ(-9deg)'});
    plane(g,'cbleg back',{x:BW/2-4,y:BH+8,z:-40,w:9,h:leg,rot:'rotateX(0deg)'});
    plane(g,'cbframe',{x:-9,y:-9,z:0,w:BW+18,h:BH+18});
    var b=plane(g,'cbboard',{x:0,y:0,z:3,w:BW,h:BH,html:'<small>MonoQuestion</small><p>'+esc(NN.MONTHLY.question)+'</p><i></i><em>Tap to answer</em>'});
    b.dataset.act='mq'; b.tabIndex=0; b.setAttribute('role','button'); b.setAttribute('aria-label','MonoQuestion: '+NN.MONTHLY.question+' Open to answer.');
    solid(g,-11,BH+9,16,BW+22,8,16,{front:true,top:true,bottom:true},'cbtray');
    plane(g,'chalk',{x:20,y:BH+5.5,z:11,w:20,h:4});plane(g,'chalk c2',{x:BW-52,y:BH+5.5,z:9,w:15,h:4});
  }

  /* ───────── TheTalk: the notice board under a little roof ───────── */
  function board(w,x,y){
    var BW=140,BH=96,top=26,Hs=top+BH+46;
    shade(w,x-BW/2-4,y-4,BW+8,30,6);
    var g=stand(w,x-BW/2,y,Hs);
    solid(g,-8,0,6,11,Hs,12,{front:true,left:true,right:true},'npost'); solid(g,BW-3,0,6,11,Hs,12,{front:true,left:true,right:true},'npost');
    var roof='background-size:18px 100%';
    quad(g,'roof',{p:[-10,0,-2],u:[1,0,0],lu:BW+20,v:[0,.62,.78],lv:34}); quad(g,'roof',{p:[-10,0,-2],u:[1,0,0],lu:BW+20,v:[0,.62,-.78],lv:34});
    plane(g,'ngable',{x:-2,y:0,z:-1,w:BW+4,h:top+4,css:'clip-path:polygon(50% 0,100% 100%,0 100%)'});
    var cork=plane(g,'ncork',{x:0,y:top,z:2,w:BW,h:BH});
    var cards='', slug=st.joined.filter(function(s){return NN.THETALK[s];}), shown=slug.slice(0,3);
    shown.forEach(function(s){
      var c=NN.bySlug[s], rows=NN.THETALK[s].slice(0,3).map(function(q,i){return '<span>'+(i+1)+' '+esc((NN.PEOPLE[q[0]]||{name:q[0]}).name)+'</span>';}).join('');
      cards+='<div class="ncard" style="--c:'+c.css+'"><b>'+esc(c.name)+'</b>'+rows+'</div>';
    });
    cork.innerHTML='<h4>TheTalk</h4><div class="ncards">'+cards+'</div>';
    cork.dataset.act='tt'; cork.tabIndex=0; cork.setAttribute('role','button'); cork.setAttribute('aria-label','TheTalk: this month’s standings. Open to vote.');
    plane(g,'pin',{x:10,y:top+6,z:6,w:6,h:6,css:'border-radius:50%'}); plane(g,'pin',{x:BW-16,y:top+6,z:6,w:6,h:6,css:'border-radius:50%'});
    r.boardRidge={g:g,x:BW/2,y:0,z:-2,H:Hs,wx:x,wy:y};
  }

  /* ───────── Monoplace: the tent ───────── */
  function tent(w,x,y){
    var TW=136,TH=100,D=128;
    shade(w,x-TW/2,y-D+10,TW+14,D+10,10);
    var g=stand(w,x-TW/2,y,TH);
    var L=Math.hypot(TW/2,TH);
    quad(g,'tslope',{p:[TW/2,0,0],u:[-TW/2,TH,0],lu:L,v:[0,0,-1],lv:D}); quad(g,'tslope r',{p:[TW/2,0,0],u:[TW/2,TH,0],lu:L,v:[0,0,-1],lv:D});
    var f=plane(g,'tfront',{x:0,y:0,z:0,w:TW,h:TH});
    plane(g,'tdoor',{x:TW/2-22,y:34,z:.8,w:44,h:TH-34});
    plane(g,'tflap',{x:TW/2-26,y:32,z:1.4,w:20,h:TH-32,css:'clip-path:polygon(0 0,100% 0,100% 100%,0 100%)'});
    plane(g,'tflap r',{x:TW/2+6,y:32,z:1.4,w:20,h:TH-32});
    var sg=plane(g,'tsign',{x:TW/2-46,y:TH-34,z:14,w:92,h:30,html:'<b>Monoplace</b><small>18+ only</small>'});
    sg.dataset.act='mp'; sg.tabIndex=0; sg.setAttribute('role','button'); sg.setAttribute('aria-label','Monoplace, 18 and over. Open the answers.');
    var door=plane(g,'tdoor hit',{x:TW/2-22,y:34,z:2,w:44,h:TH-34,css:'background:transparent'}); door.dataset.act='mp';
    plane(g,'tpole',{x:TW/2-1.5,y:-40,z:-4,w:3,h:42});
    plane(g,'tflag',{x:TW/2+1.5,y:-40,z:-4,w:24,h:15,css:'clip-path:polygon(0 0,100% 50%,0 100%)'});
    r.tentTop={x:x,y:y-D/2,z:TH+40};
  }

  /* ───────── the picnic ───────── */
  function blanket(g){
    plane(g,'lsh',{x:-112,y:-82,z:.4,w:232,h:178,css:'border-radius:4px'});
    plane(g,'gingham',{x:-114,y:-88,z:.9,w:232,h:178});
    // basket
    shade(g,-66,-52,86,64,6);
    solid(g,-66,-52,30,84,58,30,{front:'linear-gradient(rgba(0,0,0,.25),rgba(0,0,0,.1)),var(--wick)',bottom:'var(--wick)',left:'var(--wick)',right:'var(--wick)'},'bask');
    plane(g,'lid',{x:-70,y:-56,z:33,w:92,h:66,css:'border-radius:3px;background:linear-gradient(135deg,rgba(255,255,255,.2),rgba(0,0,0,.14)),var(--wick);box-shadow:0 2px 3px rgba(0,0,0,.35)'});
    plane(g,'cloth',{x:-34,y:-56,z:34,w:34,h:66,css:'background:repeating-linear-gradient(0deg,#c4413a 0 8px,#f6efdc 8px 16px)'});
    lathe(g,-24,4,34,[[26,0,'transparent','border:4px solid #8a6a38;box-sizing:border-box;border-bottom-color:transparent;border-left-color:transparent'],[26,5,'transparent','border:4px solid #a07d46;box-sizing:border-box;border-bottom-color:transparent;border-left-color:transparent'],[26,10,'transparent','border:4px solid #8a6a38;box-sizing:border-box;border-bottom-color:transparent;border-left-color:transparent']]);
    // apples, a bottle and a plate
    [[44,30],[62,16]].forEach(function(a,i){ lathe(g,a[0],a[1],0,[[8,.8,'radial-gradient(circle at 36% 30%,#ff9a7a,#c8322a 60%,#7a1410)'],[9.5,3,'radial-gradient(circle at 36% 30%,#ff9a7a,#c8322a 60%,#7a1410)'],[9.5,6,'radial-gradient(circle at 36% 30%,#ffb090,#d2382e 60%,#7a1410)'],[7,9,'radial-gradient(circle at 36% 30%,#ff9a7a,#b52a22 70%)'],[2,11,'#3a2a14']]); });
    shade(g,70,-40,26,26,13);
    var bt=[]; for(var i=0;i<10;i++) bt.push([9,i*3.4,'radial-gradient(circle at 36% 30%,#6fcf8a,#1f6b40 60%,#0c3a22)']); bt.push([4.2,34,'radial-gradient(circle,#2a8a52,#0c3a22)']); bt.push([4.2,40,'#1c1008']);
    lathe(g,82,-28,0,bt);
    lathe(g,30,-48,0,[[22,.8,'radial-gradient(circle,#fff,#e5e0d4 75%)'],[16,1.6,'radial-gradient(circle,#f4f0e6,#fff)']]);
  }
  function flowers(w){
    var cols=['#fff','#ffd54a','#f48fb1','#ffffff','#b39ddb','#ffe0a0'];
    for(var i=0;i<16;i++){
      var x=(rnd(i+21)-.5)*900, y=(rnd(i+41)-.5)*1000, hh=22+rnd(i+5)*26;
      if(Math.abs(x)<150&&y>-300&&y<200) x+=(x<0?-170:170);
      var g=stand(w,x,y,hh);
      plane(g,'stem',{x:-1,y:0,z:0,w:2,h:hh});
      var f=lathe(w,x,y,hh,[[6.2,0,cols[i%6]],[2.8,.8,i%3?'#e8b92a':'#c8561a']]);
    }
  }
  function bunting(w){
    // a string of flags from the tent pole to the board roof, sagging in the middle
    var A=[-104+1.5, -262-64, 140], B=[94, -150-48, 150], Mx=(A[0]+B[0])/2, My=(A[1]+B[1])/2, Mz=Math.min(A[2],B[2])-20;
    function seg(P,Q,n,k){
      var dx=Q[0]-P[0], dy=Q[1]-P[1], dz=Q[2]-P[2], lu=Math.hypot(dx,dy,dz);
      var q=quad(w,'bunt',{p:P,u:[dx,dy,dz],lu:lu,v:[0,0,-1],lv:22});
      var html='<s></s>', cnt=Math.round(lu/17); var cs=NN.COMMUNITIES;
      for(var i=0;i<cnt;i++){ var c=cs[(i*7+k*11+3)%cs.length]; html+='<i style="background:hsl('+c[4]+' '+Math.min(c[5],70)+'% '+clamp(c[6]-4,40,62)+'%)"></i>'; }
      q.innerHTML=html;
      for(var j=0;j<cnt;j+=2){ var b=el('b','bulbpt'); b.style.left=((j+.5)/cnt*100)+'%'; q.appendChild(b); r.bulbs.push(b); }
    }
    seg(A,[Mx,My,Mz],8,0); seg([Mx,My,Mz],B,8,1);
  }
  function trees(w){
    [[-250,-350,200,206],[270,420,180,186]].forEach(function(t,ti){
      var x=t[0],y=t[1],zc=t[2],R=t[3];
      var sl=[]; for(var i=0;i<14;i++) sl.push([22-i*.4,i*12,'radial-gradient(circle at 36% 30%,#8a6a48,#4a3322 60%,#2a1c12)']);
      lathe(w,x,y,0,sl);
      plane(w,'canshadow',{x:x+40-R*.95,y:y+54-R*.95,z:.3,w:R*1.9,h:R*1.9,css:'border-radius:50%'});
      var g=grp(w,x,y,zc);
      for(var i=0;i<20;i++){
        var a=rnd(i+ti*30)*6.283, d=Math.sqrt(rnd(i+ti*30+7))*R*.7, s=96+rnd(i+11)*70;
        var layer=Math.floor(i/7), bx=Math.cos(a)*d, by=Math.sin(a)*d;
        plane(g,'leafb',{x:bx-s/2,y:by-s/2,z:layer*16+rnd(i+3)*10,w:s,h:s,css:'--l:'+(rnd(i+9)).toFixed(2)});
      }
    });
  }

  /* ───────── light ───────── */
  r.onTheme=function(day){
    r.el.classList.toggle('night',!day);
    r.bulbs.forEach(function(b){ b.classList.toggle('on',!day); });
  };
  r.tick=function(dt,now){
    // night: every bulb on the string gets a warm glow laid over the screen (the dark wash would otherwise dim it)
    if(NN.isDay()){ if(r.glowHost) r.glowHost.style.display='none'; return; }
    if(!r.glowHost){ r.glowHost=el('div','lglows'); r.glowHost.setAttribute('aria-hidden','true'); r.el.insertBefore(r.glowHost,r.fx); r.glowEls=[]; }
    r.glowHost.style.display='block';
    for(var i=0;i<r.bulbs.length;i++){
      var g=r.glowEls[i]; if(!g){ g=el('i'); r.glowHost.appendChild(g); r.glowEls[i]=g; }
      var b=r.bulbs[i].getBoundingClientRect(), fl=.82+.18*Math.sin(now/420+i*1.7);
      g.style.transform='translate('+(b.left+b.width/2-28).toFixed(1)+'px,'+(b.top+b.height/2-28).toFixed(1)+'px) scale('+((r.zoom||1)*fl).toFixed(3)+')';
    }
  };
  r.act=function(t){
    var a=t.dataset.act; if(a==='mq') NN.openMonthly('mq'); else if(a==='tt') NN.openMonthly('tt'); else if(a==='mp') NN.openMonthly('mp');
  };
  r.el.addEventListener('keydown',function(e){ if((e.key==='Enter'||e.key===' ')&&e.target.dataset&&e.target.dataset.act){ e.preventDefault(); r.act(e.target); } });
  r.resize=function(){ var x=r.pan.x,y=r.pan.y; r.build(); r.panTo(x,y); };
  r.resizeIfNeeded=function(){ if(r.stale){ r.stale=false; r.resize(); } };
  r.enter=function(){ if(r._fresh) r._fresh=false; else r.build(); };
  r.build(); r._fresh=true;
  NN.particles(r,{n:40,day:[255,255,244,.6],night:[205,255,130,1],vy:-.003,vx:.006,size:1.2,flicker:900,sw:2300});
  return r;
};
})();
