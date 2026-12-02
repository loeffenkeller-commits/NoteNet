/* Views: a library. Every view is a book. The wall of shelves is real depth: boards you can see the top
   and underside of, a back panel far behind the books, posts with inner faces, and books with spines, tops and sides.
   Day is birch and sage plaster with window light. Night is dark oak with warm strip lights under every board. */
(function(){
'use strict';
var NN=window.NN,el=NN.el,S=NN.scene,st=NN.state,clamp=NN.clamp,px=NN.px,plane=NN.plane,solid=NN.solid;
var D=72, POST=16, ROWH=180, BOARD=16, GAP=1;
function rnd(n){var x=Math.sin(n*12.9898)*43758.5453;return x-Math.floor(x);}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}

function spec(c){
  var n=c.name.length;
  return {c:c,w:Math.round(clamp(27+Math.min(n,16)*.7+rnd(c.id)*9,29,48)),h:Math.round(clamp(106+n*4.2+rnd(c.id+3)*30,112,168)),
    bd:Math.round(D-16-rnd(c.id+7)*14),zf:-Math.round(3+rnd(c.id+11)*7),fin:c.id%3};
}
function bookEl(b,x,yTop,joined,lean,cat){
  var c=b.c, hsl=function(l,s){return 'hsl('+c.h+' '+Math.min(c.s,s||54)+'% '+l+'%)';};
  var bg=hsl(clamp(c.l-18,27,44)), bgd=hsl(clamp(c.l-34,14,30));
  var w=b.w,h=b.h,bd=b.bd, wr=el('div','bk f'+b.fin+(joined?' out':'')); wr.dataset.slug=c.slug;
  wr.style.cssText='left:0;top:0;transform-origin:'+(lean?w:0)+'px '+(lean?h:0)+'px;--bg:'+bg+';--bgd:'+bgd+';--w:'+w+'px;--h:'+h+'px;transform:translate3d('+px(x)+','+px(yTop)+','+px(b.zf+(joined?11:0))+')'+(lean?' rotateZ('+lean+'deg)':'');
  var fs=clamp(w*.36,9.5,13.5); fs=Math.min(fs,(h-40)/(c.name.length*.66)); fs=Math.max(8,fs);
  var sp=plane(wr,'sp',{x:0,y:0,z:0,w:w,h:h,html:'<span style="font-size:'+fs.toFixed(1)+'px">'+esc(c.name)+'</span>'+(joined?'<i class="rib"></i>':'')});
  sp.dataset.act='view'; sp.dataset.slug=c.slug; sp.tabIndex=0; sp.setAttribute('role','button');
  sp.setAttribute('aria-label',c.name+', '+NN.catName(cat)+(joined?' (joined)':''));
  plane(wr,'tp',{x:0,y:0,z:0,w:w,h:bd,rot:'rotateX(-90deg)'});
  return wr;
}

NN.rooms.builders.views=function(){
  var r=NN.makeRoom('views',{axis:'y',baseRx:2.5,label:'Views: the library',cls:'lib',skin:'book'});
  var books=[], bounds={top:-200,bot:0};

  r.build=function(){
    r.world.innerHTML=''; books=[];
    var railW=document.getElementById('rail').offsetWidth||72, availW=innerWidth-railW-6;
    var bw=Math.round(clamp(availW-8,300,820)), inner=bw-2*POST-6, x0=-inner/2;
    /* lay the books out: each category starts a new row */
    var rows=[];
    NN.CATS.forEach(function(cat){
      var row=null;
      NN.COMMUNITIES.filter(function(q){return q[3]===cat[0];}).forEach(function(q){
        var b=spec(NN.bySlug[q[1]]); b.cat=cat[0];
        if(!row||row.used+b.w+GAP>inner-4){ row={cat:cat,first:!row,items:[],used:4}; rows.push(row); }
        row.items.push(b); row.used+=b.w+GAP;
      });
    });
    var H=rows.length*ROWH, wd=Math.max(2400,bw+1600);
    /* the room behind the shelves */
    plane(r.world,'wall',{x:-wd/2,y:-640,z:-D-46,w:wd,h:H+1700});
    plane(r.world,'back',{x:-bw/2+POST,y:-34,z:-D,w:bw-2*POST,h:H+34,css:'--rows:'+ROWH+'px'});
    /* posts: front, inner face, and a little moulding */
    solid(r.world,-bw/2,-34,0,POST,H+34+46,D,{front:true,right:true},'post');
    solid(r.world,bw/2-POST,-34,0,POST,H+34+46,D,{front:true,left:true},'post');
    /* crown moulding and base */
    solid(r.world,-bw/2-10,-40,16,bw+20,16,D+16,{front:true,bottom:true},'crown');
    solid(r.world,-bw/2-4,-26,8,bw+8,26,D+8,{front:true,bottom:true},'crown2');
    solid(r.world,-bw/2-6,H,10,bw+12,46,D+10,{front:true,top:true},'plinth');
    /* rug and floor in front of the case */
    plane(r.world,'floor',{x:-wd/2,y:H+46,z:10,w:wd,h:900,rot:'rotateX(90deg)'});
    plane(r.world,'rug',{x:-bw/2-30,y:H+46,z:60,w:bw+60,h:520,rot:'rotateX(90deg)'});
    /* boards, strip lights, books */
    rows.forEach(function(row,ri){
      var rowTop=ri*ROWH, boardTop=rowTop+ROWH-BOARD, x=x0;
      var bd=solid(r.world,-bw/2+POST-1,boardTop,0,bw-2*POST+2,BOARD,D,{front:true,top:true,bottom:true},'board');
      plane(r.world,'strip',{x:-bw/2+POST,y:rowTop,z:1,w:bw-2*POST,h:74});
      if(row.first){
        var pl=plane(r.world,'plate',{x:-bw/2+POST+8,y:boardTop+2,z:2,w:0,h:12,html:'<span>'+esc(row.cat[1])+'</span>'}); pl.style.width='auto';
      }
      var n=row.items.length, left=inner-row.used+4, leanLast=left>=26&&left<48;
      row.items.forEach(function(b,i){
        var joined=st.joined.indexOf(b.c.slug)>=0, lean=(i===n-1&&leanLast)?7:0;
        var wr=bookEl(b,x,boardTop-b.h,joined,lean,row.cat[0]); r.world.appendChild(wr); books.push({b:b,el:wr,row:ri});
        x+=b.w+GAP;
      });
      if(left>=70) decor(r.world,['globe','plant','stack','frame','clock'][ri%5],x+Math.min(left/2,46),boardTop,ri);
    });
    /* a hanging catalogue card is the search */
    var sw=Math.min(bw-30,380), sg=el('div','sign'); sg.dataset.nopan='1';
    sg.innerHTML='<b>Views</b><input type="search" placeholder="Search views" aria-label="Search views" autocomplete="off"><p class="smsg" aria-live="polite">Pulled-out books are the views you have joined.</p>';
    var s3=plane(r.world,'signp',{x:-sw/2,y:-218,z:26,w:sw,h:112}); s3.appendChild(sg);
    [-sw/2+22,sw/2-22].forEach(function(cx){ plane(r.world,'chain',{x:cx,y:-760,z:26,w:2,h:544}); });
    /* light falling across everything */
    r.veil=plane(r.world,'veil',{x:-wd/2,y:-640,z:70,w:wd,h:H+1700});
    r.bw=bw; r.H=H; r.rows=rows;
    var input=sg.querySelector('input'), msg=sg.querySelector('.smsg');
    input.addEventListener('input',function(){ search(input.value,msg); });
    var viewH=innerHeight; bounds.top=-260; bounds.bot=H+46+300;
    r.setBounds(0,0,bounds.top+viewH/2-6,Math.max(bounds.top+viewH/2-6,bounds.bot-viewH/2));
    if(!r._init){ r._init=true; r.pan.y=r.pan.minY; } r.panTo(0,r.pan.y);
    r.onTheme(NN.isDay());
  };

  function search(q,msg){
    var v=(q||'').toLowerCase().trim(), hits={}, viaAlias=[];
    if(v){
      books.forEach(function(o){var c=o.b.c; if(c.name.toLowerCase().indexOf(v)>=0||c.slug.indexOf(v.replace(/\s+/g,'-'))>=0) hits[c.slug]=1;});
      NN.ALIASES.forEach(function(a){ if(a[0].indexOf(v)>=0||v.indexOf(a[0])>=0){ if(!hits[a[1]]) hits[a[1]]=2; viaAlias.push([a[2],a[1],a[0]]); } });
    }
    var first=null;
    books.forEach(function(o){ var on=!v||hits[o.b.c.slug]; o.el.classList.toggle('dim',!on); if(v&&on&&first==null) first=o; });
    var seen={},names=[]; viaAlias.sort(function(x,y){return x[0]-y[0];}).forEach(function(a){if(!seen[a[1]]){seen[a[1]]=1;names.push(NN.bySlug[a[1]].name);}});
    msg.textContent=!v?'Pulled-out books are the views you have joined.':names.length?'“'+q.trim()+'” is also searched under '+names.join(', ')+'.':(Object.keys(hits).length?Object.keys(hits).length+' found.':'Nothing matches. Try a broader word.');
    if(first) r.glide=first.row*ROWH+ROWH/2-40;
  }

  r.act=function(t){ if(t.dataset.act==='view') NN.openAlgorithm(t.dataset.slug); };
  r.el.addEventListener('keydown',function(e){ if((e.key==='Enter'||e.key===' ')&&e.target.dataset&&e.target.dataset.act){ e.preventDefault(); r.act(e.target); } });
  r.tick=function(dt){
    if(r.glide!=null){ var d=r.glide-r.pan.y; if(Math.abs(d)<2){ r.panTo(0,r.glide); r.glide=null; } else r.panTo(0,r.pan.y+d*(1-Math.exp(-dt*7))); }
  };
  r.resize=function(){ var y=r.pan.y; r.build(); r.panTo(0,y); };
  r.resizeIfNeeded=function(){ if(r.stale){ r.stale=false; r.resize(); } };
  r.refreshJoined=function(){ var y=r.pan.y; r.build(); r.panTo(0,y); };
  r.enter=function(){ r.refreshJoinedIfChanged(); };
  var lastJoined=st.joined.join('|');
  r.refreshJoinedIfChanged=function(){ var j=st.joined.join('|'); if(j!==lastJoined){ lastJoined=j; r.refreshJoined(); } };
  r.onTheme=function(day){
    if(!r.veil) return;
    var rows=r.rows||[], bgs=[];
    if(day){
      bgs.push('linear-gradient(112deg,rgba(255,248,222,0) 0 12%,rgba(255,248,222,.17) 12% 30%,rgba(255,248,222,0) 30% 36%,rgba(255,248,222,.13) 36% 50%,rgba(255,248,222,0) 50% 100%)');
      bgs.push('linear-gradient(180deg,rgba(255,252,240,.10),rgba(255,252,240,0) 40%)');
    } else {
      bgs.push('radial-gradient(ellipse 60% 5% at 50% 0%,rgba(255,200,130,.24),rgba(255,200,130,0))');
      bgs.push('linear-gradient(180deg,rgba(6,12,10,.0),rgba(6,12,10,.28))');
    }
    r.veil.style.background=bgs.join(',');
  };
  r.build();
  NN.particles(r,{n:46,day:[255,250,236,.55],night:[255,214,150,.9],vy:-.004,vx:.003});
  return r;
};

/* ───────── things that sit on the shelves ───────── */
function decor(parent,kind,x,y,seed){
  var g=el('div','dec '+kind); g.style.cssText='position:absolute;left:0;top:0;transform-style:preserve-3d;transform:translate3d('+px(x)+','+px(y)+',-26px)'; parent.appendChild(g);
  var L=NN.lathe, f=NN.plane;
  if(kind==='globe'){
    var R=24, slices=[];
    for(var i=-4;i<=4;i++){ var z=i*R/4.4, rr=Math.sqrt(Math.max(4,R*R-z*z)); slices.push([rr,z,'radial-gradient(circle at 36% 32%,rgba(255,255,255,.55),rgba(255,255,255,0) 34%),radial-gradient(circle at 60% 58%,#7a9b5a 0 14%,transparent 15%),radial-gradient(circle at 30% 64%,#8aa464 0 10%,transparent 11%),radial-gradient(circle at 70% 28%,#a9b37a 0 9%,transparent 10%),linear-gradient(160deg,#3d78a6,#1f4a72)']); }
    L(g,0,-R-18,0,slices);
    f(g,'gst',{x:-2,y:-18,z:-2,w:4,h:18,css:'background:linear-gradient(90deg,#8a6a2c,#e2c36a,#8a6a2c)'});
    L(g,0,-3,0,[[15,-8,'linear-gradient(#5a3b1c,#2c1a0a)'],[15,-4,'linear-gradient(#6a4723,#3a2410)'],[14,0,'linear-gradient(#7a5129,#46301a)']]);
    f(g,'gring',{x:-R-3,y:-R-18-R-3,z:0,w:(R+3)*2,h:(R+3)*2,css:'border:2px solid #d9b560;border-radius:50%;box-shadow:0 0 0 .5px rgba(0,0,0,.4)'});
  } else if(kind==='plant'){
    L(g,0,-14,0,[[19,-12,'linear-gradient(90deg,#8a4a2a,#c9774a 40%,#6f3a20)'],[19,-6,'linear-gradient(90deg,#8a4a2a,#c9774a 40%,#6f3a20)'],[19,0,'linear-gradient(90deg,#8a4a2a,#c9774a 40%,#6f3a20)'],[17,6,'#3a2616']]);
    for(var k=0;k<7;k++){ var a=k*51+seed*13, lh=34+rnd(seed+k)*18;
      f(g,'leaf',{x:-6,y:-28-lh,z:2+k%3*3,w:12,h:lh,rot:'rotateZ('+((a%70)-35)+'deg) rotateY('+((a%50)-25)+'deg)',css:'transform-origin:50% 100%;background:linear-gradient(90deg,#1f5a34,#4fa468 50%,#1b4a2b);border-radius:50% 50% 12% 12%/70% 70% 20% 20%'}); }
  } else if(kind==='stack'){
    [['#7a2f2f',74,16],['#2f4f7a',68,14],['#c9a85a',62,12]].forEach(function(b,i){
      var yy=-16-[0,16,30][i], dd=44;
      solid(g,-b[1]/2+i*3,yy,dd/2,b[1],b[2],dd,{front:'repeating-linear-gradient(180deg,#efe5cf 0 1.5px,#d6cab0 1.5px 3px)',top:'linear-gradient(90deg,rgba(0,0,0,.28),rgba(255,255,255,.12),rgba(0,0,0,.2)),'+b[0],left:b[0],right:b[0]});
    });
  } else if(kind==='frame'){
    f(g,'fr',{x:-24,y:-70,z:10,w:48,h:62,rot:'rotateX(-6deg)',css:'transform-origin:50% 100%;background:linear-gradient(135deg,#d9b560,#8a6a2c);padding:5px;box-shadow:0 3px 8px rgba(0,0,0,.4)',
      html:'<div style="width:100%;height:100%;background:radial-gradient(circle at 70% 30%,#ffe9b0 0 8%,transparent 9%),linear-gradient(180deg,#7fa8c9,#e8d5b0 60%,#4a6a4c 61%)"></div>'});
    f(g,'fst',{x:-3,y:-18,z:2,w:6,h:18,css:'background:#6a4a22'});
  } else if(kind==='clock'){
    L(g,0,-26,0,[[24,-9,'#8a6a2c'],[24,-5,'#b99443'],[24,0,'radial-gradient(circle,#f6efe0 0 66%,#b99443 68%)']]);
    f(g,'chand',{x:-1,y:-26-14,z:2,w:2,h:14,rot:'rotateZ(18deg)',css:'background:#222;transform-origin:50% 100%'});
    f(g,'chand2',{x:-1,y:-26-10,z:3,w:2,h:10,rot:'rotateZ(-70deg)',css:'background:#222;transform-origin:50% 100%'});
  }
}
})();
