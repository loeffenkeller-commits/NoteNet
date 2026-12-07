/* Views: a library that fills the screen. Every view is a book.
   - Your shelf is first: the views you joined, the books you made (group chats) and a blank book to make another.
   - The shelves below are the rest, fun ones first. Politics and ideology live in the cupboard at the bottom.
   - A cat sleeps on your shelf, a jar of paper slips picks a book for you, and one book a day wears a gold ribbon.
   The wall of shelves is real depth: boards you can see the top and underside of, a back panel far behind the books,
   posts with inner faces, and books with spines, tops and sides.
   Day is birch and sage plaster with window light. Night is dark oak with warm strip lights under every board. */
(function(){
'use strict';
var NN=window.NN,el=NN.el,S=NN.scene,st=NN.state,clamp=NN.clamp,px=NN.px,plane=NN.plane,solid=NN.solid;
var D=72, POST=16, ROWH=180, BOARD=16, GAP=1, CUPH=176;
function rnd(n){var x=Math.sin(n*12.9898)*43758.5453;return x-Math.floor(x);}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
function strId(s){ var h=0; for(var i=0;i<s.length;i++) h=(h*31+s.charCodeAt(i))|0; return 1000+Math.abs(h)%6000; }
var BLANK={id:900,slug:'__new',name:'Make a book',h:40,s:24,l:86,cat:'blank'};
var DOOR_JOKES=['Just umbrellas.','Spare bookmarks and one sock.','Locked. The cat has the key.','Someone’s lunch from 2019.','A very quiet vacuum cleaner.','Board games. Nobody agrees on the rules.'];
var CAT_LINES=['Purr.','The cat opens one eye, then closes it again.','Do not wake the cat. It has had a long day of being a cat.','The cat stretches, rearranges itself and goes back to sleep.'];

function spec(c){
  var n=c.name.length;
  return {c:c,w:Math.round(clamp(27+Math.min(n,16)*.7+rnd(c.id)*9,29,48)),h:Math.round(clamp(106+n*4.2+rnd(c.id+3)*30,112,168)),
    bd:Math.round(D-16-rnd(c.id+7)*14),zf:-Math.round(3+rnd(c.id+11)*7),fin:c.id%3};
}
/* one book. kind: view | mine | blank. A view you joined is pulled out; today's pick has a gold ribbon. */
function bookEl(b,x,yTop,o){
  var c=b.c, hsl=function(l,s){return 'hsl('+c.h+' '+Math.min(c.s,s||54)+'% '+l+'%)';};
  var blank=o.kind==='blank';
  var bg=blank?'#ece2c6':hsl(clamp(c.l-18,27,44)), bgd=blank?'#c4b690':hsl(clamp(c.l-34,14,30));
  var w=b.w,h=b.h,bd=b.bd, wr=el('div','bk f'+b.fin+(o.out?' out':'')+(o.kind==='mine'?' mine':'')+(blank?' blank':'')+(o.pick?' pick':'')); wr.dataset.slug=c.slug;
  wr.style.cssText='left:0;top:0;transform-origin:'+(o.lean?w:0)+'px '+(o.lean?h:0)+'px;--bg:'+bg+';--bgd:'+bgd+';--w:'+w+'px;--h:'+h+'px;transform:translate3d('+px(x)+','+px(yTop)+','+px(b.zf+(o.out?11:0))+')'+(o.lean?' rotateZ('+o.lean+'deg)':'');
  var fs=clamp(w*.36,9.5,13.5); fs=Math.min(fs,(h-40)/(c.name.length*.66)); fs=Math.max(8,fs);
  var rib=o.pick?'<i class="rib gold"></i>':(o.kind==='mine'?'<i class="rib teal"></i>':'');
  var label=(blank?'+ ':'')+esc(c.name);
  var sp=plane(wr,'sp',{x:0,y:0,z:0,w:w,h:h,html:'<span style="font-size:'+fs.toFixed(1)+'px">'+label+'</span>'+rib});
  sp.tabIndex=0; sp.setAttribute('role','button');
  if(o.kind==='mine'){ sp.dataset.act='mybook'; sp.dataset.id=o.id; sp.setAttribute('aria-label',c.name+', your book, group chat'); }
  else if(blank){ sp.dataset.act='newbook'; sp.setAttribute('aria-label','Make a book: a new group chat'); }
  else { sp.dataset.act='view'; sp.dataset.slug=c.slug; sp.setAttribute('aria-label',c.name+', '+NN.catName(c.cat)+(o.pick?' (today’s pick)':'')); }
  plane(wr,'tp',{x:0,y:0,z:0,w:w,h:bd,rot:'rotateX(-90deg)'});
  return wr;
}

NN.rooms.builders.views=function(){
  var r=NN.makeRoom('views',{axis:'y',baseRx:2.5,label:'Views: the library',cls:'lib',skin:'book'});
  var books=[], bounds={top:-200,bot:0}, cab={}, pickInfo=null, DEFAULT_MSG='The gold ribbon is today’s pick. Your joined views sit on your own shelf.';

  /* what goes where */
  function sections(){
    var own=[];
    st.joined.forEach(function(s){ var c=NN.bySlug[s]; if(c) own.push({b:spec(c),kind:'view',out:true}); });
    (st.books||[]).forEach(function(bk){ var c={id:strId(bk.id),slug:'bk-'+bk.id,name:bk.name,h:bk.hue,s:56,l:52,cat:'mine'}; own.push({b:spec(c),kind:'mine',id:bk.id,out:true}); });
    own.push({b:spec(BLANK),kind:'blank'});
    var out=[{key:'own',label:NN.shelfTitle(),blurb:'views you joined, books you made',items:own,own:true}], pool=[];
    NN.SHELF_ORDER.forEach(function(k){
      var items=NN.COMMUNITIES.filter(function(q){return q[3]===k&&st.joined.indexOf(q[1])<0;}).map(function(q){ var it={b:spec(NN.bySlug[q[1]]),kind:'view'}; it.b.c.cat=k; pool.push(it); return it; });
      if(items.length) out.push({key:k,label:NN.catName(k),blurb:NN.CAT_BLURB[k],items:items});
    });
    if(pool.length){ var day=Math.floor(Date.now()/864e5); pool[(day*7919)%pool.length].pick=true; }
    return out;
  }

  r.build=function(){
    r.world.innerHTML=''; books=[]; cab={}; pickInfo=null;
    var railW=document.getElementById('rail').offsetWidth||72, availW=innerWidth-railW-6;
    var bw=Math.round(Math.max(300,availW)), inner=bw-2*POST-6, x0=-inner/2;

    /* lay the books out. Your shelf gets its own rows; the other categories run on, one after another, each with a name plate. */
    var secs=sections(), rows=[], row=null;
    function newRow(own){ row={items:[],plates:[],used:6,own:!!own}; rows.push(row); }
    secs.forEach(function(sec,si){
      var first=true;
      row=null;
      if(si>0 && rows.length && !rows[rows.length-1].own) row=rows[rows.length-1];
      sec.items.forEach(function(it){
        var b=it.b, gapX=(first&&row&&row.items.length)?12:0, wrapped=false;
        if(!row||row.used+gapX+b.w+GAP>inner-6){ newRow(sec.own); wrapped=true; gapX=0; }
        row.used+=gapX;
        if(first||wrapped) row.plates.push({x:row.used,label:sec.label,blurb:first?sec.blurb:null,own:sec.own});
        it.x=row.used; row.items.push(it); row.used+=b.w+GAP; first=false;
      });
    });
    /* a cat and a jar need room on your shelf; if it is full, they get a shelf of their own */
    var lastOwn=null; rows.forEach(function(rw){ if(rw.own) lastOwn=rw; });
    if(inner-lastOwn.used<150){ var extra={items:[],plates:[],used:6,own:true}; rows.splice(rows.indexOf(lastOwn)+1,0,extra); lastOwn=extra; }
    lastOwn.fun=true;

    var H=rows.length*ROWH, H2=H+CUPH, wd=Math.max(2400,bw+1600);
    /* the room behind the shelves */
    plane(r.world,'wall',{x:-wd/2,y:-640,z:-D-46,w:wd,h:H2+1700});
    plane(r.world,'back',{x:-bw/2+POST,y:-34,z:-D,w:bw-2*POST,h:H2+34,css:'--rows:'+ROWH+'px'});
    /* posts: front, inner face, and a little moulding */
    solid(r.world,-bw/2,-34,0,POST,H2+34+46,D,{front:true,right:true},'post');
    solid(r.world,bw/2-POST,-34,0,POST,H2+34+46,D,{front:true,left:true},'post');
    /* crown moulding and base; the name plate is brass on the crown */
    solid(r.world,-bw/2-10,-40,16,bw+20,16,D+16,{front:true,bottom:true},'crown');
    solid(r.world,-bw/2-4,-26,8,bw+8,26,D+8,{front:true,bottom:true},'crown2');
    var title=NN.libraryTitle(), pw=Math.round(clamp(title.length*10.5+64,150,bw-70));
    plane(r.world,'nameplate',{x:-pw/2,y:-23,z:9.4,w:pw,h:20,html:'<span>'+esc(title)+'</span>'});
    solid(r.world,-bw/2-6,H2,10,bw+12,46,D+10,{front:true,top:true},'plinth');
    /* rug and floor in front of the case */
    plane(r.world,'floor',{x:-wd/2,y:H2+46,z:10,w:wd,h:900,rot:'rotateX(90deg)'});
    plane(r.world,'rug',{x:-bw/2-30,y:H2+46,z:60,w:bw+60,h:520,rot:'rotateX(90deg)'});

    /* boards, strip lights, books, plates and the things that sit on the shelves */
    rows.forEach(function(rw,ri){
      var rowTop=ri*ROWH, boardTop=rowTop+ROWH-BOARD;
      solid(r.world,-bw/2+POST-1,boardTop,0,bw-2*POST+2,BOARD,D,{front:true,top:true,bottom:true},'board');
      plane(r.world,'strip',{x:-bw/2+POST,y:rowTop,z:1,w:bw-2*POST,h:74});
      rw.plates.forEach(function(p){
        var txt=esc(p.label)+(p.blurb?' <em>· '+esc(p.blurb)+'</em>':'');
        var pl=plane(r.world,'plate'+(p.own?' own':''),{x:x0+p.x,y:boardTop+2,z:2,w:0,h:12,html:'<span>'+txt+'</span>'}); pl.style.width='auto';
      });
      var n=rw.items.length, left=inner-rw.used, leanLast=!rw.own&&left>=26&&left<48;
      rw.items.forEach(function(it,i){
        var lean=(i===n-1&&leanLast)?7:0;
        var wr=bookEl(it.b,x0+it.x,boardTop-it.b.h,{kind:it.kind,out:it.out,pick:it.pick,lean:lean,id:it.id});
        r.world.appendChild(wr); books.push({b:it.b,el:wr,row:ri,kind:it.kind,pick:it.pick}); if(it.pick) pickInfo={it:it,row:ri};
      });
      var cx=x0+rw.used+8;
      if(rw.fun){
        /* the jar and the cat sit at the far end of your shelf */
        decor(r.world,'cat',x0+inner-52,boardTop,ri);
        decor(r.world,'jar',x0+inner-128,boardTop,ri);
        if(left>300) for(var k=0;k<Math.min(3,Math.floor((left-260)/100));k++) decor(r.world,['plant','frame','stack'][(ri+k)%3],cx+34+k*96,boardTop,ri+k);
      } else if(left>=70){
        var cnt=Math.min(5,Math.floor((left-10)/92));
        for(var k2=0;k2<cnt;k2++) decor(r.world,['globe','plant','stack','frame','clock'][(ri+k2)%5],cx+36+k2*92,boardTop,ri+k2);
      }
    });

    /* the cupboard at the bottom: politics and ideology, kept in one place. The other doors are just doors. */
    var cy=H, cin=inner, nd=clamp(Math.round(cin/170),2,10), dg=7, dw=(cin-(nd+1)*dg)/nd, dh=CUPH-30;
    plane(r.world,'cupbody',{x:-bw/2+POST,y:cy,z:0,w:bw-2*POST,h:CUPH});
    for(var d=0;d<nd;d++){
      var dx=-cin/2+dg+d*(dw+dg), isCab=d===0;
      plane(r.world,'cupin',{x:dx,y:cy+15,z:3,w:dw,h:dh});
      var dr=plane(r.world,'cdoor'+(isCab?' cab':''),{x:dx,y:cy+15,z:7,w:dw,h:dh,html:isCab?'<span class="cplate"><b>Debates</b><i>and politics</i></span>':''});
      dr.dataset.act=isCab?'cab':'door'; dr.tabIndex=0; dr.setAttribute('role','button');
      dr.setAttribute('aria-label',isCab?'Open the cupboard: debates and politics':'A cupboard door');
      if(isCab) cab.door=dr;
      NN.lathe(dr,dw-15,dh/2,3,[[5.4,0,'radial-gradient(circle at 36% 30%,#fff3b8,#c9a54a 55%,#7a5a1a)'],[3.4,2.6,'radial-gradient(circle at 36% 30%,#fff3b8,#c9a54a 60%)']]);
    }
    cab.row=H+CUPH/2-40;

    /* a hanging catalogue card is the search, and it also points at today's pick */
    var sw=Math.min(bw-30,400), sg=el('div','sign'); sg.dataset.nopan='1';
    sg.innerHTML='<b>Find a book</b><input type="search" placeholder="Search views" aria-label="Search views" autocomplete="off"><p class="smsg" aria-live="polite">'+DEFAULT_MSG+'</p>'+
      (pickInfo?'<button type="button" class="pickbtn">Today’s pick: <u>'+esc(pickInfo.it.b.c.name)+'</u></button>':'');
    var s3=plane(r.world,'signp',{x:-sw/2,y:-262,z:26,w:sw,h:146}); s3.appendChild(sg);
    [-sw/2+22,sw/2-22].forEach(function(cx2){ plane(r.world,'chain',{x:cx2,y:-780,z:26,w:2,h:520}); });
    /* light falling across everything */
    r.veil=plane(r.world,'veil',{x:-wd/2,y:-640,z:70,w:wd,h:H2+1700});
    r.bw=bw; r.H=H2; r.rows=rows;
    var input=sg.querySelector('input'), msg=sg.querySelector('.smsg'); r.msg=msg;
    input.addEventListener('input',function(){ search(input.value,msg); });
    var pb=sg.querySelector('.pickbtn');
    if(pb) pb.addEventListener('click',function(){ goTo(pickInfo.row,books.filter(function(o){return o.pick;})[0]); });
    var viewH=innerHeight; bounds.top=-290; bounds.bot=H2+46+300;
    r.setBounds(0,0,bounds.top+viewH/2-6,Math.max(bounds.top+viewH/2-6,bounds.bot-viewH/2));
    if(!r._init){ r._init=true; r.pan.y=r.pan.minY; } r.panTo(0,r.pan.y);
    r.onTheme(NN.isDay());
  };

  function flash(o){ if(!o) return; o.el.classList.remove('flash'); void o.el.offsetWidth; o.el.classList.add('flash'); setTimeout(function(){o.el.classList.remove('flash');},1800); }
  function goTo(row,o){ r.glide=row*ROWH+ROWH/2-40; flash(o); }

  function search(q,msg){
    var v=(q||'').toLowerCase().trim(), hits={}, viaAlias=[];
    function nameHit(c){return c.name.toLowerCase().indexOf(v)>=0||c.slug.indexOf(v.replace(/\s+/g,'-'))>=0;}
    if(v){
      NN.COMMUNITIES.forEach(function(q2){ var c=NN.bySlug[q2[1]]; if(nameHit(c)) hits[c.slug]=1; });
      books.forEach(function(o){ if(o.kind!=='view'&&o.b.c.name.toLowerCase().indexOf(v)>=0) hits[o.b.c.slug]=1; });
      NN.ALIASES.forEach(function(a){ if(a[0].indexOf(v)>=0||v.indexOf(a[0])>=0){ if(!hits[a[1]]) hits[a[1]]=2; viaAlias.push([a[2],a[1],a[0]]); } });
    }
    var first=null, shown=0;
    books.forEach(function(o){ var on=!v||hits[o.b.c.slug]; o.el.classList.toggle('dim',!on); if(v&&on){ shown++; if(first==null) first=o; } });
    var inCab=Object.keys(hits).filter(function(sl){ var c=NN.bySlug[sl]; return c&&NN.CAB.indexOf(c.cat)>=0&&st.joined.indexOf(sl)<0; }).length;
    if(cab.door) cab.door.classList.toggle('glow',!!v&&inCab>0);
    var seen={},names=[]; viaAlias.sort(function(x,y){return x[0]-y[0];}).forEach(function(a){if(!seen[a[1]]){seen[a[1]]=1;names.push(NN.bySlug[a[1]].name);}});
    var tail=inCab?(shown?' ':'')+inCab+' in the cupboard at the bottom (debates and politics).':'';
    msg.textContent=!v?DEFAULT_MSG:names.length?'“'+q.trim()+'” is also searched under '+names.join(', ')+'.'+(inCab?' '+tail:''):((shown+inCab)?(shown?shown+' found.':'')+tail:'Nothing matches. Try a broader word.');
    if(first) r.glide=first.row*ROWH+ROWH/2-40; else if(v&&inCab) r.glide=cab.row;
  }

  function luckyDip(){
    var pool=books.filter(function(o){ return o.kind==='view'&&st.joined.indexOf(o.b.c.slug)<0; });
    if(!pool.length){ NN.toast('You have joined every book on these shelves. Impressive.'); return; }
    var o=pool[Math.floor(Math.random()*pool.length)];
    r.glide=o.row*ROWH+ROWH/2-40; flash(o); NN.toast('Lucky dip: '+o.b.c.name);
    setTimeout(function(){ if(NN.rooms.cur===r) NN.openAlgorithm(o.b.c.slug); },900);
  }
  function wiggle(node,cls,ms){ node.classList.add(cls); setTimeout(function(){ node.classList.remove(cls); },ms); }
  r.act=function(t){
    var a=t.dataset.act;
    if(a==='view') NN.openAlgorithm(t.dataset.slug);
    else if(a==='mybook') NN.openRoom('bk-'+t.dataset.id);
    else if(a==='newbook') NN.openMakeBook(function(){ r.refreshJoined(); r.glide=r.pan.minY; });
    else if(a==='cab'){ wiggle(t,'ajar',1500); NN.openCabinet(); }
    else if(a==='door'){ wiggle(t,'jig',700); NN.toast(DOOR_JOKES[Math.floor(Math.random()*DOOR_JOKES.length)]); }
    else if(a==='cat'){ var g=t.closest('.dec'); if(g) wiggle(g,'purr',1400); NN.toast(CAT_LINES[Math.floor(Math.random()*CAT_LINES.length)]); }
    else if(a==='dip'){ var j=t.closest('.dec'); if(j) wiggle(j,'shake',600); luckyDip(); }
  };
  r.el.addEventListener('keydown',function(e){ if((e.key==='Enter'||e.key===' ')&&e.target.dataset&&e.target.dataset.act){ e.preventDefault(); r.act(e.target); } });
  r.tick=function(dt){
    if(r.glide!=null){ var d=r.glide-r.pan.y; if(Math.abs(d)<2){ r.panTo(0,r.glide); r.glide=null; } else r.panTo(0,r.pan.y+d*(1-Math.exp(-dt*7))); }
  };
  r.resize=function(){ var y=r.pan.y; r.build(); r.panTo(0,y); };
  r.resizeIfNeeded=function(){ if(r.stale){ r.stale=false; r.resize(); } };
  r.refreshJoined=function(){ var y=r.pan.y; r.build(); r.panTo(0,y); };
  r.refreshBooks=function(){ r.refreshJoined(); };
  r.enter=function(){ r.refreshJoinedIfChanged(); };
  function key(){ return st.joined.join('|')+'#'+(st.books||[]).map(function(b){return b.id+b.name+b.hue;}).join('|')+'#'+st.name; }
  var lastKey=key();
  r.refreshJoinedIfChanged=function(){ var k=key(); if(k!==lastKey){ lastKey=k; r.refreshJoined(); } };
  r.onTheme=function(day){
    if(!r.veil) return;
    var bgs=[];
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
  function act(node,a,label){ node.dataset.act=a; node.tabIndex=0; node.setAttribute('role','button'); node.setAttribute('aria-label',label); }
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
  } else if(kind==='cat'){
    /* a marmalade cat asleep on the board. Five thin copies of the same picture give it a body you can see the side of. */
    var svg='<svg viewBox="0 0 92 50" width="92" height="50" aria-hidden="true">'+
      '<path d="M82 46C94 44 94 28 84 26" fill="none" stroke="#d98a30" stroke-width="6" stroke-linecap="round"/>'+
      '<g class="cbody"><path d="M6 48C3 28 20 14 44 14C68 14 84 26 86 48Z" fill="#e0922f"/>'+
      '<path d="M30 17C34 24 34 32 30 40M44 15C49 24 49 34 44 42M58 17C63 25 62 33 58 41" fill="none" stroke="#b86f1e" stroke-width="3" stroke-linecap="round"/>'+
      '<circle cx="24" cy="30" r="15" fill="#e8a040"/><path d="M12 22L14 6L25 17ZM26 17L35 6L38 23Z" fill="#e8a040"/><path d="M15 12L16 9L20 14ZM30 14L34 10L34 16Z" fill="#f2a8a0"/>'+
      '<path d="M15 30Q19 34 23 30M27 30Q31 34 35 30" fill="none" stroke="#5a3410" stroke-width="1.7" stroke-linecap="round"/><path d="M23 35L26 35L24.5 37Z" fill="#d2706a"/></g></svg>';
    for(var c=4;c>=0;c--){
      var layer=f(g,'catl',{x:-46,y:-50,z:-c*3,w:92,h:50,html:svg,css:'filter:brightness('+(c?(.5+.09*(4-c)).toFixed(2):1)+')'});
      if(!c) act(layer,'cat','The library cat, asleep. Tap to say hello.');
    }
    f(g,'catsh',{x:-46,y:-3,z:-14,w:92,h:6,css:'background:radial-gradient(ellipse,rgba(0,0,0,.5),rgba(0,0,0,0) 70%)'});
  } else if(kind==='jar'){
    /* a jar of paper slips: tap it and it picks a book you have not joined */
    var slips=[]; for(var s=0;s<16;s++){ var hh=Math.round(rnd(seed*3+s)*360); slips.push('linear-gradient(hsl('+hh+' 70% 62%),hsl('+hh+' 70% 62%)) '+Math.round(3+rnd(s*5+seed)*28)+'px '+Math.round(20+rnd(s*9+seed)*26)+'px/9px 4px no-repeat'); }
    var glass=slips.join(',')+',linear-gradient(90deg,rgba(255,255,255,.4),rgba(255,255,255,.05) 28%,rgba(255,255,255,.1) 72%,rgba(255,255,255,.42)),rgba(160,200,215,.18)';
    var jar=solid(g,-20,-52,0,40,52,34,{front:glass,left:'rgba(190,225,235,.28)',right:'rgba(190,225,235,.22)',top:'rgba(255,255,255,.12)'},'jarg');
    act(jar.front,'dip','A jar of paper slips. Tap it to be handed a book you have not joined.');
    solid(g,-22,-62,2,44,10,38,{front:'linear-gradient(180deg,#f3d98a,#b88f3a 55%,#7a5a1a)',top:'linear-gradient(90deg,#8a6a2c,#e2c36a,#8a6a2c)'},'jarlid');
    f(g,'jarlabel',{x:-15,y:-30,z:1,w:30,h:19,html:'<b>Surprise</b><i>me</i>'});
    f(g,'jarsh',{x:-24,y:-3,z:-18,w:48,h:6,css:'background:radial-gradient(ellipse,rgba(0,0,0,.45),rgba(0,0,0,0) 70%)'});
  }
}
})();
