/* Desk tools: zoom out, tidy up, nick-nacks.
   Nothing here moves by itself. Every tidy is one tap that you chose, it can be undone, and you can still pick up any note and put it where you like. */
(function(){
'use strict';
var NN=window.NN,S=NN.scene,el=NN.el,st=NN.state;
var snap=null, undoT, tidyT, pop=null, openKey=null, wrap, popEl, undoBtn, zoomBtn;
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
var ICON={
  out:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L20.5 20.5M7.5 10.5h6"/></svg>',
  inn:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L20.5 20.5M7.5 10.5h6M10.5 7.5v6"/></svg>',
  tidy:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5"/></svg>',
  nick:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="3.5"/><circle cx="9" cy="9" r=".9" fill="currentColor"/><circle cx="12" cy="12" r=".9" fill="currentColor"/><circle cx="15" cy="15" r=".9" fill="currentColor"/></svg>'
};

/* ───────── tidy: all of these act on the notes only, and only when you tap ───────── */
function notes(){ return S.items.filter(function(i){return i.type==='note';}); }
function vis(){ var z=S.zoom*S.zm; return {w:(innerWidth-S.railW)/z, h:innerHeight/z}; }
function wOf(it){return it.w||170;} function hOf(it){return it.hh||120;}
function agoMin(p){ var m=/^(\d+)\s*([mhd])/.exec(p.ago||''); if(!m) return 1e9; return +m[1]*({m:1,h:60,d:1440}[m[2]]); }
function remember(){ snap=notes().map(function(it){return {it:it,x:it.x,y:it.y,r:it.r,h:it.h};}); }
function apply(list){
  S.world.classList.add('tidying');
  list.forEach(function(p){ p.it.x=p.x; p.it.y=p.y; p.it.r=p.r; if(p.h!=null&&p.h!==p.it.h) S.setH(p.it,p.h); S.place(p.it); });
  S.dirtyLight=true; NN.saveLayout();
  clearTimeout(tidyT); tidyT=setTimeout(function(){ S.world.classList.remove('tidying'); },850);
}
function done(msg){
  closePop(); undoBtn.hidden=false; clearTimeout(undoT); undoT=setTimeout(function(){ undoBtn.hidden=true; },9000);
  NN.toast(msg);
}
function grid(list,cw,chh,cols){ /* rows of cols, centred on where the camera looks */
  var v=vis(), rows=[], i; for(i=0;i<list.length;i+=cols) rows.push(list.slice(i,i+cols));
  var heights=rows.map(function(r){return Math.max.apply(null,r.map(hOf))+chh;}), total=heights.reduce(function(a,b){return a+b;},0);
  var y=total<v.h-220?S.focus.y-total/2:S.focus.y-v.h/2+120, out=[];
  rows.forEach(function(r,ri){ var cy=y+heights[ri]/2; r.forEach(function(it,ci){ out.push({it:it,x:S.focus.x+(ci-(r.length-1)/2)*cw,y:cy,r:0}); }); y+=heights[ri]; });
  return out;
}
function straighten(){
  var l=notes(); if(!l.length) return; remember();
  apply(l.map(function(it){return {it:it,x:it.x,y:it.y,r:0};})); done('Notes straightened.');
}
function lineUp(kind){
  var l=notes(); if(!l.length) return; remember();
  l.sort(kind==='likes'?function(a,b){return b.post.likes-a.post.likes;}:function(a,b){return agoMin(a.post)-agoMin(b.post);});
  var cw=Math.max.apply(null,l.map(wOf))+22, cols=Math.max(2,Math.floor(vis().w/cw));
  apply(grid(l,cw,22,cols)); done(kind==='likes'?'Lined up, most liked first.':'Lined up, newest first.');
}
function pile(){
  var l=notes(); if(!l.length) return; remember();
  var groups={}; l.forEach(function(it){ var c=NN.bySlug[it.post.algo], k=c?NN.catName(c.cat):'Other'; (groups[k]=groups[k]||[]).push(it); });
  var keys=Object.keys(groups).sort(function(a,b){return groups[b].length-groups[a].length;});
  var cw=Math.max.apply(null,l.map(wOf))+84, chh=Math.max.apply(null,l.map(hOf))+66, cols=Math.max(1,Math.floor(vis().w/cw)), v=vis();
  var nrows=Math.ceil(keys.length/cols), total=nrows*chh, y0=total<v.h-220?S.focus.y-total/2:S.focus.y-v.h/2+120, out=[];
  keys.forEach(function(k,gi){
    var gr=Math.floor(gi/cols), gc=gi%cols, inRow=Math.min(cols,keys.length-gr*cols);
    var cx=S.focus.x+(gc-(inRow-1)/2)*cw, cy=y0+gr*chh+chh/2;
    groups[k].sort(function(a,b){return a.post.likes-b.post.likes;}).forEach(function(it,i){ var n=groups[k].length;
      out.push({it:it,x:cx+(i-(n-1)/2)*9,y:cy+(i-(n-1)/2)*7,r:(i%2?1:-1)*(1+i*.9),h:7+i*2.4}); });
  });
  apply(out); done('Piled by topic: '+keys.length+' piles.');
}
function undo(){
  if(!snap) return; var s=snap; snap=null; undoBtn.hidden=true; clearTimeout(undoT);
  apply(s.map(function(p){return {it:p.it,x:p.x,y:p.y,r:p.r,h:p.h};})); NN.toast('Put back where they were.'); if(pop&&openKey==='tidy') buildPop('tidy');
}

/* ───────── nick-nacks ───────── */
function has(id){ return (st.nicks||[]).indexOf(id)>=0; }
function toggleNick(id,btn){
  var d=NN.nickById(id); if(!d) return;
  st.nicks=st.nicks||[];
  if(has(id)){ NN.removeNick(id); st.nicks=st.nicks.filter(function(x){return x!==id;}); NN.toast('The '+d.name.toLowerCase()+' is back in the drawer.'); }
  else {
    var j=function(){return (Math.random()-.5)*90;};
    var it=NN.addNick(id,{x:S.focus.x+j(),y:S.focus.y+j(),r:Math.round(j()/3)});
    if(it){ it.obj.classList.add('drop'); setTimeout(function(){ it.obj.classList.remove('drop'); },700); }
    st.nicks.push(id); NN.toast(d.name+' is on your desk. Hold it to move it.');
  }
  NN.saveState(); NN.saveLayout(); btn.setAttribute('aria-pressed',has(id)?'true':'false');
}

/* ───────── the little card that opens above the buttons ───────── */
function act(title,sub,fn){
  var b=el('button','dact'); b.type='button'; b.innerHTML='<b>'+esc(title)+'</b><small>'+esc(sub)+'</small>'; b.addEventListener('click',fn); return b;
}
function buildPop(which){
  popEl.innerHTML=''; openKey=which; pop=popEl; popEl.hidden=false;
  [].forEach.call(wrap.querySelectorAll('.dbt[data-k]'),function(b){ b.setAttribute('aria-pressed',b.dataset.k===which?'true':'false'); });
  if(which==='tidy'){
    var h=el('h3'); h.textContent='Tidy up'; popEl.appendChild(h);
    var p=el('p'); p.textContent='Nothing moves unless you tap. You can undo it, and you can still pick up any note and place it yourself.'; popEl.appendChild(p);
    popEl.appendChild(act('Straighten notes','Every note turned square, where it is',straighten));
    popEl.appendChild(act('Line up, newest first','Neat rows in front of you',function(){lineUp('new');}));
    popEl.appendChild(act('Line up, most liked first','Same rows, the best loved on top',function(){lineUp('likes');}));
    popEl.appendChild(act('Pile by topic','One pile for hobbies, one for tech, and so on',pile));
    var u=act('Undo last tidy',snap?'Put every note back':'Nothing to undo yet',undo); u.disabled=!snap; popEl.appendChild(u);
  } else {
    var h2=el('h3'); h2.textContent='Nick-nacks'; popEl.appendChild(h2);
    var p2=el('p'); p2.textContent='Tap one to put it on your desk, tap again to put it away. Hold and drag to move it.'; popEl.appendChild(p2);
    var g=el('div','dnicks'); popEl.appendChild(g);
    NN.NICKS.forEach(function(d){ var b=el('button','dnick'); b.type='button'; b.innerHTML='<b>'+esc(d.name)+'</b><small>'+esc(d.hint)+'</small>'; b.setAttribute('aria-pressed',has(d.id)?'true':'false');
      b.addEventListener('click',function(){ toggleNick(d.id,b); }); g.appendChild(b); });
  }
}
function closePop(){ if(!popEl) return; popEl.hidden=true; pop=null; openKey=null; [].forEach.call(wrap.querySelectorAll('.dbt[data-k]'),function(b){ b.setAttribute('aria-pressed','false'); }); }
function paintZoom(){
  zoomBtn.innerHTML=(S.overview?ICON.inn:ICON.out)+'<span>'+(S.overview?'Zoom in':'Zoom out')+'</span>';
  zoomBtn.setAttribute('aria-pressed',S.overview?'true':'false'); zoomBtn.setAttribute('aria-label',S.overview?'Zoom back in':'Zoom out to see the whole desk');
}

NN.initDeskTools=function(){
  wrap=el('div'); wrap.id='dtools';
  popEl=el('div','dpop'); popEl.hidden=true; popEl.setAttribute('role','region'); popEl.setAttribute('aria-label','Desk tools');
  undoBtn=el('button','dundo'); undoBtn.type='button'; undoBtn.hidden=true; undoBtn.textContent='Undo'; undoBtn.setAttribute('aria-label','Undo the last tidy'); undoBtn.addEventListener('click',undo);
  zoomBtn=el('button','dbt'); zoomBtn.type='button'; zoomBtn.addEventListener('click',function(){ closePop(); S.setOverview(!S.overview); paintZoom(); if(S.overview) NN.toast('Tap a note to open it. Tap Zoom in to go back.'); });
  paintZoom();
  var tb=el('button','dbt'); tb.type='button'; tb.dataset.k='tidy'; tb.innerHTML=ICON.tidy+'<span>Tidy</span>'; tb.setAttribute('aria-label','Tidy up the desk');
  var nb=el('button','dbt'); nb.type='button'; nb.dataset.k='nick'; nb.innerHTML=ICON.nick+'<span>Nick-nacks</span>'; nb.setAttribute('aria-label','Nick-nacks for your desk');
  [tb,nb].forEach(function(b){ b.setAttribute('aria-pressed','false'); b.addEventListener('click',function(){ if(openKey===b.dataset.k) closePop(); else buildPop(b.dataset.k); }); });
  wrap.appendChild(undoBtn); wrap.appendChild(zoomBtn); wrap.appendChild(tb); wrap.appendChild(nb); wrap.appendChild(popEl);
  document.body.appendChild(wrap);
  document.addEventListener('pointerdown',function(e){ if(pop&&!wrap.contains(e.target)) closePop(); },true);
  addEventListener('keydown',function(e){ if(e.key==='Escape'&&pop) closePop(); });
  /* a sheet or a room covers the desk: close the card so it is not waiting when you come back */
  new MutationObserver(function(){ if(document.body.classList.contains('sheets-open')||document.body.classList.contains('in-room')) closePop(); }).observe(document.body,{attributes:true,attributeFilter:['class']});
};
})();
