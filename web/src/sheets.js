/* Screens. Every screen is a sheet of paper laid on top of the desk.
   Opening a lens, a view or another note lays a new sheet on top and pushes the others back:
   that is how a rabbit hole looks. */
(function(){
'use strict';
var NN=window.NN,$=NN.$,el=NN.el,S=NN.scene,st=NN.state;
var host=$('#sheets'), rail=$('#rail'), stack=[];
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c];});}
function nameCol(slug){var c=NN.colorOf(slug);return 'hsl('+c.h+' 72% 33%)';}
function personName(by,algo){
  if(by==='__me') return '<b class="nm" style="color:'+(st.nameColorOn&&st.nameColor?nameCol(st.nameColor):'inherit')+'">'+esc(st.name)+'</b>';
  var p=NN.PEOPLE[by]||{name:by}; return '<b class="nm" style="color:'+(algo?nameCol(algo):'inherit')+'">'+esc(p.name)+'</b>';
}
function btn(label,cls,fn){var b=el('button','sh-btn '+(cls||''));b.type='button';b.textContent=label;if(fn)b.addEventListener('click',fn);return b;}
function sw(label,small,on,fn){
  var b=el('button','switch'); b.type='button'; b.setAttribute('role','switch'); b.setAttribute('aria-checked',on?'true':'false');
  b.innerHTML='<span><b>'+esc(label)+'</b>'+(small?'<small>'+esc(small)+'</small>':'')+'</span><i></i>';
  b.addEventListener('click',function(){var v=b.getAttribute('aria-checked')!=='true';b.setAttribute('aria-checked',v?'true':'false');fn(v);}); return b;
}
var toastT;
NN.toast=function(msg){var t=$('#toast');t.textContent=msg;t.classList.add('on');clearTimeout(toastT);toastT=setTimeout(function(){t.classList.remove('on');},2600);};

/* ───────── sheet stack ───────── */
function layout(){
  stack.forEach(function(s,i){
    var n=stack.length-1-i; s.classList.toggle('deep',n>0); s.style.zIndex=i;
    s.style.transform=n?'translate3d(0,'+(-n*24)+'px,'+(-n*80)+'px) scale('+(1-n*.04)+')':'';
    s.style.filter=n?'brightness('+(1-n*.2)+') blur('+(n*1.2)+'px)':'';
  });
}
function updateRail(){
  var root=stack.length?stack[0].rootKey:(NN.rooms&&NN.rooms.cur?NN.rooms.cur.id:'desk');
  [].forEach.call(rail.querySelectorAll('.rb'),function(b){b.setAttribute('aria-current',b.dataset.id===root?'true':'false');});
}
NN.updateRail=function(){updateRail();};
function openSheet(spec){
  var top=stack[stack.length-1]; if(top&&top.key===spec.key) return top;
  var sh=el('section','sheet enter'); sh.setAttribute('role','dialog'); sh.setAttribute('aria-modal','true'); sh.setAttribute('aria-label',spec.title);
  sh.innerHTML='<i class="clip"></i><header class="sh-head"><h2></h2></header><div class="sh-body"></div>';
  var h2=sh.querySelector('h2'); h2.textContent=spec.title; h2.tabIndex=-1;
  if(spec.sub){var sm=el('small');sm.textContent=spec.sub;h2.appendChild(sm);}
  var head=sh.querySelector('.sh-head');
  if(stack.length) head.appendChild(btn('Back','ghost',function(){pop();}));
  var inRoom=!!(NN.rooms&&NN.rooms.cur&&S.mode.desk), skin=inRoom?NN.rooms.cur.o.skin:'';
  if(skin) sh.dataset.skin=skin;
  var x=btn('×','',function(){closeAll();}); x.setAttribute('aria-label',inRoom?'Close':'Close and return to the desk'); x.style.fontSize='16px'; x.style.padding='7px 11px 6px'; head.appendChild(x);
  sh.key=spec.key; sh.rootKey=stack.length?stack[0].rootKey:(inRoom?NN.rooms.cur.id:(spec.root||spec.key));
  var body=sh.querySelector('.sh-body'); spec.build(body,sh);
  if(spec.footer) sh.appendChild(spec.footer(sh));
  host.appendChild(sh); stack.push(sh);
  document.body.classList.add('sheets-open'); S.pushTarget=-150; if(NN.rooms&&NN.rooms.sheetState) NN.rooms.sheetState(true);
  /* a tap in a room opens this sheet on pointer-up; the click that follows must not land on a button that just slid under the finger */
  sh.classList.add('fresh'); setTimeout(function(){sh.classList.remove('fresh');},420);
  setTimeout(function(){sh.classList.remove('enter');},30);
  layout(); updateRail(); try{h2.focus({preventScroll:true});}catch(e){}
  return sh;
}
function pop(){
  var s=stack.pop(); if(!s) return; s.classList.add('enter'); s.classList.add('deep'); setTimeout(function(){s.remove();},420);
  layout();
  if(!stack.length){document.body.classList.remove('sheets-open'); S.pushTarget=0; if(NN.rooms&&NN.rooms.sheetState) NN.rooms.sheetState(false);}
  updateRail();
}
function closeAll(){ while(stack.length) pop(); }
NN.closeSheets=closeAll;
addEventListener('keydown',function(e){ if(e.key==='Escape'&&stack.length){e.preventDefault();pop();} });

/* ───────── small building blocks ───────── */
function mini(p){
  var who=NN.PEOPLE[p.by], c=NN.colorOf(p.algo), d=el('div','mini'); d.tabIndex=0; d.setAttribute('role','button'); d.style.setProperty('--c',c.css);
  d.innerHTML='<div>'+personName(p.by,p.algo)+'<span class="mi-in"> in '+esc(c.name)+' · '+esc(p.ago)+'</span></div><p>'+esc(NN.noteText(p))+'</p>';
  var row=el('div','row'); row.style.marginTop='8px'; p.lenses.slice(0,3).forEach(function(l){var t=NN.lensTape(l);t.addEventListener('click',function(ev){ev.stopPropagation();NN.openLens(l);});row.appendChild(t);}); d.appendChild(row);
  function go(){NN.openNote(p);} d.addEventListener('click',go); d.addEventListener('keydown',function(e){if(e.key==='Enter'||e.key===' '){e.preventDefault();go();}});
  return d;
}
function miniList(parent,list,emptyMsg){
  if(!list.length){var p=el('p','muted');p.textContent=emptyMsg;parent.appendChild(p);return;}
  list.forEach(function(p){parent.appendChild(mini(p));});
}
function h3(parent,t){var h=el('h3');h.textContent=t;parent.appendChild(h);return h;}
function para(parent,t,cls){var p=el('p',cls||'');p.textContent=t;parent.appendChild(p);return p;}

/* ───────── a note ───────── */
NN.openNote=function(p){
  var c=NN.colorOf(p.algo), who=NN.PEOPLE[p.by];
  openSheet({key:'note:'+p.id,title:'Note by '+who.name,sub:'in '+c.name+' · '+p.ago,build:function(body){
    var wrap=el('div','note sheet-note '+p.kind), nb=NN.buildNote(p).body; nb.classList.add('body'); nb.removeAttribute('role'); nb.tabIndex=-1;
    [].forEach.call(nb.querySelectorAll('.dim,.sheen'),function(n){n.remove();}); wrap.appendChild(nb); body.appendChild(wrap);
    nb.addEventListener('click',function(e){var t=e.target.closest('.tape[data-lens]');if(t)NN.openLens(t.dataset.lens);});
    var translated=!!(p.tr&&p.lang!==st.language), showing=false, tx=nb.querySelector('.tx');
    if(translated){
      var row=el('div','row'); row.style.margin='14px 0 0';
      var tg=btn('Show original ('+p.lang+')','ghost',function(){showing=!showing;tx.textContent=showing?p.text:p.tr;tg.textContent=showing?'Show translation':'Show original ('+p.lang+')';});
      row.appendChild(tg); var m=el('span','muted'); m.textContent='Translated for you from '+p.lang+'. The note keeps its '+p.lang+' lens.'; row.appendChild(m); body.appendChild(row);
    }
    var acts=el('div','row'); acts.style.margin='16px 0 4px';
    var like=btn('','ghost'), rep=btn('','ghost');
    function paint(){like.textContent=(st.liked[p.id]?'♥ Liked ':'♡ Like ')+(p.likes+(st.liked[p.id]?1:0)); rep.textContent=(st.reposted[p.id]?'Reposted ':'Repost ')+(p.reposts+(st.reposted[p.id]?1:0));
      like.className='sh-btn '+(st.liked[p.id]?'warm':'ghost'); rep.className='sh-btn '+(st.reposted[p.id]?'warm':'ghost');}
    like.addEventListener('click',function(){NN.api.toggleLike(p.id).then(paint);}); rep.addEventListener('click',function(){NN.api.toggleRepost(p.id).then(paint);});
    paint(); acts.appendChild(like); acts.appendChild(rep); body.appendChild(acts);

    h3(body,'Lenses on this note'); var lr=el('div','row'); p.lenses.forEach(function(l){var t=NN.lensTape(l,'big');t.addEventListener('click',function(){NN.openLens(l);});lr.appendChild(t);}); body.appendChild(lr);
    para(body,'Tap a lens to see everything under it. It always leads somewhere new.','muted').style.marginTop='8px';

    var more=NN.POSTS.filter(function(q){return q.id!==p.id&&q.lenses.some(function(l){return p.lenses.indexOf(l)>=0;});}).slice(0,3);
    if(more.length){h3(body,'Keep going'); miniList(body,more,'');}

    var ch=h3(body,'Comments'); var list=el('div'); body.appendChild(list);
    function renderC(arr){ch.textContent='Comments ('+arr.length+')';list.innerHTML='';arr.forEach(function(c2){var d=el('div','cmt');d.innerHTML=personName(c2.by,c2.algo)+'<span class="when">'+esc(c2.when)+'</span><p>'+esc(c2.text)+'</p>';list.appendChild(d);});}
    NN.api.comments(p.id).then(renderC);
    var ta=el('textarea','field'); ta.maxLength=200; ta.placeholder='Add a comment (200 characters)'; ta.setAttribute('aria-label','Add a comment'); ta.style.marginTop='12px'; body.appendChild(ta);
    var cr=el('div','row'); cr.style.margin='8px 0 0'; var cnt=el('span','muted'); cnt.textContent='0/200';
    ta.addEventListener('input',function(){cnt.textContent=ta.value.length+'/200';});
    cr.appendChild(btn('Post comment','',function(){var v=ta.value.trim();if(!v)return;NN.api.addComment(p.id,v).then(function(){ta.value='';cnt.textContent='0/200';NN.api.comments(p.id).then(renderC);});})); cr.appendChild(cnt); body.appendChild(cr);
    para(body,'Anyone can read comments, even if they have not joined '+c.name+'.','muted').style.marginTop='10px';
  }});
};
NN.onLens=function(name){NN.openLens(name);};

/* ───────── a lens ───────── */
NN.openLens=function(name){
  var comm=NN.byName[name.toLowerCase()], isLang=NN.LANGS.indexOf(name)>=0;
  openSheet({key:'lens:'+name,title:name,sub:isLang?'Language lens':(comm?'Lens · '+comm.name:'Lens'),build:function(body){
    if(isLang) para(body,'Notes flagged as '+name+' keep this lens. If '+name+' is not your language, you read them translated. The original is one tap away.','muted');
    else if(comm) para(body,'This lens belongs to the '+comm.name+' view. A note lives in one view and can carry many lenses.','muted');
    h3(body,'Notes under this lens');
    NN.api.postsWithLens(name).then(function(list){
      var more=comm?NN.POSTS.filter(function(p){return p.algo===comm.slug&&list.indexOf(p)<0;}):[];
      miniList(body.querySelector('.slot-notes')||(function(){var s=el('div','slot-notes');body.appendChild(s);return s;})(),list.concat(more),'No notes on your desk carry this lens yet. Join a view to see more of it.');
      h3(body,'Where this goes next'); var row=el('div','row'); body.appendChild(row);
      NN.api.relatedLenses(name).then(function(rel){
        var extra=[]; if(comm) NN.COMMUNITIES.forEach(function(r){ if(r[3]===comm.cat&&r[1]!==comm.slug) extra.push(r[2]); });
        NN.ALIASES.forEach(function(a){ if(comm&&a[1]===comm.slug){} });
        var all=rel.concat(extra.slice(0,7)).filter(function(v,i,a){return a.indexOf(v)===i&&v!==name;});
        if(isLang){ var langs=['English','Spanish','French','German','Japanese','Portuguese','Italian','Korean'].filter(function(l){return l!==name&&all.indexOf(l)<0;}).slice(0,5); all=all.concat(langs); }
        all.forEach(function(l){var t=NN.lensTape(l,'big');t.addEventListener('click',function(){NN.openLens(l);});row.appendChild(t);});
      });
      if(comm){ var b=btn('Open the '+comm.name+' view','warm',function(){NN.openAlgorithm(comm.slug);}); b.style.marginTop='18px'; body.appendChild(b); }
    });
  }});
};

/* ───────── views: a bookshelf ───────── */
var CATS=[['political','Political'],['ideological','Ideological'],['religious','Religious and philosophical'],['lgbtqia','LGBTQIA+'],['lifestyle','Lifestyle'],['internet','Internet culture'],['tech','Tech'],['hobby','Hobbies']];
NN.CATS=CATS;
NN.catName=function(k){for(var i=0;i<CATS.length;i++)if(CATS[i][0]===k)return CATS[i][1];return k;};
function spineFs(n){return n<=9?13:n<=13?11.5:n<=16?10.5:9.5;}
NN.openAlgorithms=NN.openViews=function(){
  openSheet({key:'views',root:'views',title:'Views',sub:'Pick a spine to open it. Your own shelf is on top.',build:function(body){
    var q=el('input','field'); q.type='search'; q.placeholder='Search views'; q.setAttribute('aria-label','Search views'); body.appendChild(q);
    var msg=el('p','muted'); msg.style.margin='8px 0 0'; msg.setAttribute('aria-live','polite'); body.appendChild(msg);
    var spines=[];
    function spine(c,shelf){
      var b=el('button','spine'+(st.joined.indexOf(c.slug)>=0?' joined':'')); b.type='button';
      b.style.setProperty('--sh',(124+((c.id*37)%34))+'px'); b.style.setProperty('--bg','hsl('+c.h+' '+Math.min(c.s,68)+'% '+Math.max(30,c.l-14)+'%)'); b.style.setProperty('--fs',spineFs(c.name.length)+'px');
      b.innerHTML='<span>'+esc(c.name)+'</span>'; b.setAttribute('aria-label',c.name+(st.joined.indexOf(c.slug)>=0?' (joined)':''));
      b.addEventListener('click',function(){NN.openAlgorithm(c.slug);}); shelf.appendChild(b); spines.push([c,b]);
    }
    /* your shelf: joined views, books you made, and a blank book to make another */
    h3(body,NN.shelfTitle()); var mine=el('div','shelf'); body.appendChild(mine);
    st.joined.forEach(function(s2){ var c=NN.bySlug[s2]; if(c) spine(c,mine); });
    (st.books||[]).forEach(function(bk){
      var b=el('button','spine joined'); b.type='button'; b.style.setProperty('--sh','150px'); b.style.setProperty('--bg','hsl('+bk.hue+' 56% 34%)'); b.style.setProperty('--fs',spineFs(bk.name.length)+'px');
      b.innerHTML='<span>'+esc(bk.name)+'</span>'; b.setAttribute('aria-label',bk.name+', your book, group chat');
      b.addEventListener('click',function(){NN.openRoom('bk-'+bk.id);}); mine.appendChild(b);
    });
    var plus=el('button','spine blank'); plus.type='button'; plus.style.setProperty('--sh','150px'); plus.style.setProperty('--fs','12px'); plus.innerHTML='<span>+ Make a book</span>';
    plus.setAttribute('aria-label','Make a book: a new group chat');
    plus.addEventListener('click',function(){ NN.openMakeBook(function(){ closeAll(); NN.openViews(); }); }); mine.appendChild(plus);
    NN.SHELF_ORDER.forEach(function(k){
      var list=NN.COMMUNITIES.filter(function(r){return r[3]===k&&st.joined.indexOf(r[1])<0;}); if(!list.length) return;
      h3(body,NN.catName(k)); var shelf=el('div','shelf'); body.appendChild(shelf);
      list.forEach(function(r){ spine(NN.bySlug[r[1]],shelf); });
    });
    var cabN=NN.COMMUNITIES.filter(function(r){return NN.CAB.indexOf(r[3])>=0;}).length;
    var cb=el('button','rrow'); cb.type='button'; cb.style.setProperty('--c','#8a6a3a'); cb.style.marginTop='18px';
    cb.innerHTML='<span><b>Debates and politics</b><small>'+cabN+' views in the cupboard at the bottom</small></span><span class="meta">Open</span>';
    cb.addEventListener('click',function(){NN.openCabinet();}); body.appendChild(cb);
    q.addEventListener('input',function(){
      var v=q.value.toLowerCase().trim(), hits={}, viaAlias=[];
      function nameHit(c){return c.name.toLowerCase().indexOf(v)>=0||c.slug.indexOf(v.replace(/\s+/g,'-'))>=0;}
      if(v){
        NN.COMMUNITIES.forEach(function(r){var c=NN.bySlug[r[1]]; if(nameHit(c)) hits[c.slug]=1;});
        NN.ALIASES.forEach(function(a){ if(a[0].indexOf(v)>=0||v.indexOf(a[0])>=0){ if(!hits[a[1]]) {hits[a[1]]=2; } viaAlias.push([a[2],a[1],a[0]]); } });
      }
      spines.forEach(function(s2){s2[1].classList.toggle('dim',!!v&&!hits[s2[0].slug]);});
      var inCab=Object.keys(hits).filter(function(sl){var c=NN.bySlug[sl];return c&&NN.CAB.indexOf(c.cat)>=0&&st.joined.indexOf(sl)<0;}).length;
      cb.classList.toggle('hit',!!v&&inCab>0);
      var seen={},names=[]; viaAlias.sort(function(x,y){return x[0]-y[0];}).forEach(function(a){if(!seen[a[1]]){seen[a[1]]=1;names.push(NN.bySlug[a[1]].name);}});
      var n=Object.keys(hits).length;
      msg.textContent=!v?'':names.length?'“'+q.value.trim()+'” is also searched under '+names.join(', ')+'.'+(inCab?' '+inCab+' of them in the cupboard.':''):(n?n+' found'+(inCab?', '+inCab+' in the cupboard (Debates and politics).':'.'):'Nothing matches. Try a broader word.');
    });
  }});
};
NN.shelfTitle=function(){ var n=(st.name||'').trim(); return (!n||n==='You')?'Your shelf':n+'’s shelf'; };
NN.libraryTitle=function(){ var n=(st.name||'').trim(); return (!n||n==='You')?'Your library':n+'’s library'; };

/* the cupboard at the bottom of the library: politics and ideology, kept in one place so they do not crowd the shelves */
NN.openCabinet=function(){
  openSheet({key:'cabinet',title:'Debates and politics',sub:'The cupboard at the bottom of the library',build:function(body){
    para(body,'Political and ideological views live in here so they do not take over the shelves. Open any of them like any other book. Views you join move to your own shelf.','muted');
    NN.CAB.forEach(function(k){
      h3(body,NN.catName(k));
      NN.COMMUNITIES.filter(function(r){return r[3]===k;}).forEach(function(r){
        var c=NN.bySlug[r[1]], joined=st.joined.indexOf(c.slug)>=0, b=el('button','rrow'); b.type='button'; b.style.setProperty('--c',c.css);
        b.innerHTML='<span><b>'+esc(c.name)+'</b><small>'+NN.members(c).toLocaleString('en-US')+' members</small></span><span class="meta">'+(joined?'Joined':'')+'</span>';
        b.addEventListener('click',function(){NN.openAlgorithm(c.slug);}); body.appendChild(b);
      });
    });
  }});
};

/* make a book: a group chat. It sits on your shelf and comes to Chat as a letter. */
var HUES=[8,32,52,140,190,225,280,325];
NN.openMakeBook=function(onMade){
  var hue=HUES[Math.floor(Math.random()*HUES.length)], open=false, invited={}, name='', inp;
  openSheet({key:'makebook',title:'Make a book',sub:'A book is a group chat. It goes on your shelf and into Chat as a letter.',build:function(body){
    var cover=el('div','cover'); cover.style.height='108px'; cover.innerHTML='<span></span>'; body.appendChild(cover); var cs=cover.querySelector('span');
    function paint(){ cover.style.setProperty('--bg','hsl('+hue+' 56% 34%)'); cs.textContent=name||'Your title'; cover.style.opacity=name?'1':'.82'; }
    h3(body,'Name'); inp=el('input','field'); inp.type='text'; inp.maxLength=40; inp.placeholder='Name your book'; inp.setAttribute('aria-label','Book name'); body.appendChild(inp);
    inp.addEventListener('input',function(){name=inp.value.trim();paint();});
    h3(body,'Cover'); var sws=el('div','swatches'); sws.setAttribute('role','radiogroup'); body.appendChild(sws);
    HUES.forEach(function(h,i){ var b=el('button','swatch'); b.type='button'; b.setAttribute('role','radio'); b.setAttribute('aria-label','Cover color '+(i+1)); b.style.setProperty('--sw','hsl('+h+' 56% 40%)');
      b.setAttribute('aria-checked',h===hue?'true':'false'); b.addEventListener('click',function(){hue=h;[].forEach.call(sws.children,function(x){x.setAttribute('aria-checked',x===b?'true':'false');});paint();}); sws.appendChild(b); });
    h3(body,'Who can open it'); var seg=el('div','seg'); seg.setAttribute('role','tablist'); body.appendChild(seg);
    [['inv','Invite only'],['open','Anyone can join']].forEach(function(t){ var b=el('button'); b.type='button'; b.textContent=t[1]; b.setAttribute('role','tab'); b.setAttribute('aria-selected',t[0]==='inv'?'true':'false');
      b.addEventListener('click',function(){open=t[0]==='open';[].forEach.call(seg.children,function(x){x.setAttribute('aria-selected',x===b?'true':'false');});}); seg.appendChild(b); });
    h3(body,'Invite people'); var chips=el('div','invchips'); body.appendChild(chips);
    ['marisol','tobias','ines','camille','noor','ravi','hana','jonas'].forEach(function(k){ var b=el('button','invchip'); b.type='button'; b.textContent=NN.PEOPLE[k].name; b.setAttribute('aria-pressed','false');
      b.addEventListener('click',function(){ if(invited[k]) delete invited[k]; else invited[k]=1; b.setAttribute('aria-pressed',invited[k]?'true':'false'); }); chips.appendChild(b); });
    para(body,'Invited people get a letter in Chat. You can invite more later.','muted').style.marginTop='8px';
    paint();
  },footer:function(){
    var f=el('div','sh-foot');
    f.appendChild(btn('Make the book','warm',function(){
      NN.api.makeBook({name:inp.value,hue:hue,open:open,invited:Object.keys(invited)}).then(function(b){
        pop(); NN.toast('“'+b.name+'” is on your shelf and in Chat.'); if(onMade) setTimeout(function(){onMade(b);},260);
      }).catch(function(e){NN.toast(e.message);});
    }));
    return f;
  }});
};
NN.openAlgorithm=function(slug){
  var c=NN.bySlug[slug]; if(!c) return;
  openSheet({key:'algo:'+slug,title:c.name,sub:NN.catName(c.cat)+' · '+NN.members(c).toLocaleString('en-US')+' members',build:function(body){
    var cover=el('div','cover'); cover.style.setProperty('--bg','hsl('+c.h+' '+Math.min(c.s,68)+'% '+Math.max(30,c.l-14)+'%)');
    cover.innerHTML='<span>'+esc(c.name)+'</span>'; body.appendChild(cover);
    var row=el('div','row'); row.style.margin='14px 0 0'; body.appendChild(row);
    var joinB=btn('','',null); function paintJ(){var j=st.joined.indexOf(slug)>=0; joinB.textContent=j?'Leave':'Join'; joinB.className='sh-btn '+(j?'ghost':'warm');} paintJ();
    joinB.addEventListener('click',function(){NN.api.toggleJoin(slug).then(function(j){paintJ();NN.toast(j?'Joined '+c.name:'Left '+c.name);});});
    row.appendChild(joinB);
    row.appendChild(btn('Show only this on my desk','ghost',function(){st.mix=false;st.only=slug;NN.saveState();NN.applyFilter();closeAll();NN.toast('Your desk shows only '+c.name+'. Turn mixing back on in Me.');}));
    row.appendChild(btn('Chat room','ghost',function(){NN.openRoom(slug);}));
    h3(body,'Its lens'); var lr=el('div','row'); var t=NN.lensTape(c.name,'big'); t.addEventListener('click',function(){NN.openLens(c.name);}); lr.appendChild(t); body.appendChild(lr);
    h3(body,'Notes here'); NN.api.postsIn(slug).then(function(list){miniList(body,list,'No notes from this view are on your desk yet.');
      para(body,'Notes, comments and chat rooms here are public. You can read them without joining.','muted').style.marginTop='14px';
      para(body,'Join for 7 days and you can wear this color on your name in chat.','muted');});
  }});
};

/* ───────── chat ───────── */
NN.openChat=function(){
  openSheet({key:'chat',root:'chat',title:'Chat',sub:'Rooms are public. Chat rooms only, no games.',build:function(body){
    NN.api.rooms().then(function(rooms){
      rooms.forEach(function(r){
        var c=r.algo?NN.colorOf(r.algo):{css:r.mine?'hsl('+r.hue+' 55% 38%)':(r.adult?'#b23a48':'#58657d')}, b=el('button','rrow'); b.type='button'; b.style.setProperty('--c',c.css);
        b.innerHTML='<span><b>'+esc(r.name)+(r.adult?' · 18+':'')+'</b><small>'+esc(r.sub)+'</small></span><span class="meta">'+r.online+' here</span>';
        b.addEventListener('click',function(){NN.openRoom(r.id);}); body.appendChild(b);
      });
      para(body,'You can talk in a room once you have worn a name color for 7 days. Join more views to open more rooms.','muted').style.marginTop='14px';
    });
  }});
};
NN.openRoom=function(id){
  var r=NN.findRoom(id)||{id:id,name:(NN.bySlug[id]||{}).name||id,sub:'View chat',algo:id};
  var limit=r.adult?2000:500, msgsEl;
  openSheet({key:'room:'+id,title:r.name,sub:r.adult?'18+ only. Moderated, not filtered.':r.sub,build:function(body){
    msgsEl=el('div','msgs'); body.appendChild(msgsEl);
    function render(){NN.api.messages(id).then(function(arr){msgsEl.innerHTML='';arr.forEach(function(m){var d=el('div','msg'+(m.by==='__me'?' me':''));d.innerHTML='<span class="nm">'+personName(m.by,m.algo).replace(/<\/?b[^>]*>/g,'')+'</span><span class="t">'+esc(m.text)+'</span>';
        var nm=d.querySelector('.nm'); nm.style.color=m.by==='__me'?(st.nameColorOn?nameCol(st.nameColor):''):(m.algo?nameCol(m.algo):''); msgsEl.appendChild(d);});
        var sb=body; sb.scrollTop=sb.scrollHeight;});}
    render(); body._render=render;
    if(r.mine){
      var bk=r.book, names=(bk.invited||[]).map(function(k){return (NN.PEOPLE[k]||{name:k}).name;});
      para(body,names.length?'In this book: you, '+names.join(', ')+'.':'Only you are in this book so far.','muted').style.marginTop='14px';
      var del=btn('Delete this book','ghost',null), armed=false, t;
      del.addEventListener('click',function(){
        if(!armed){ armed=true; del.textContent='Tap again to delete it for good'; t=setTimeout(function(){armed=false;del.textContent='Delete this book';},4000); return; }
        clearTimeout(t); NN.api.deleteBook(bk.id).then(function(){ NN.toast('Book deleted'); closeAll(); NN.refreshBooks&&NN.refreshBooks(); });
      }); del.style.marginTop='8px'; body.appendChild(del);
    }
  },footer:function(sh){
    var f=el('div','composer'), ta=el('textarea','field'); ta.rows=1; ta.maxLength=limit; ta.placeholder='Message'; ta.setAttribute('aria-label','Message');
    var send=btn('Send','warm',function(){var v=ta.value.trim(); if(!v)return; NN.api.send(id,v).then(function(){ta.value='';sh.querySelector('.sh-body')._render();}).catch(function(e){NN.toast(e.message);});});
    ta.addEventListener('keydown',function(e){if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();send.click();}});
    f.appendChild(ta); f.appendChild(send); return f;
  }});
};

/* ───────── events: MonoQuestion, Monoplace and TheTalk ───────── */
NN.openMonthly=function(tab){
  openSheet({key:'events',root:'events',title:'Events',sub:NN.MONTHLY.month,build:function(body){
    var seg=el('div','seg'), panel=el('div'); seg.setAttribute('role','tablist');
    var tabs=[['mq','MonoQuestion'],['mp','Monoplace'],['tt','TheTalk']], cur=tab||'mq';
    tabs.forEach(function(t){var b=el('button');b.type='button';b.textContent=t[1];b.setAttribute('role','tab');b.dataset.t=t[0];b.addEventListener('click',function(){cur=t[0];draw();});seg.appendChild(b);});
    body.appendChild(seg); body.appendChild(panel);
    function draw(){
      [].forEach.call(seg.children,function(b){b.setAttribute('aria-selected',b.dataset.t===cur?'true':'false');}); panel.innerHTML='';
      if(cur==='mq') drawMQ(panel,function(){cur='mp';draw();}); else if(cur==='mp') drawMP(panel); else drawTT(panel);
    }
    draw();
  }});
};
function drawMQ(p,toMp){
  var q=el('div','qcard'); q.innerHTML='<small>'+esc(NN.MONTHLY.month)+'</small><p>'+esc(NN.MONTHLY.question)+'</p>'; p.appendChild(q);
  para(p,'One question a month. Answers are posted in Monoplace: 18+, no censored words, but moderated.','muted').style.marginTop='10px';
  h3(p,'Your answer'); var ta=el('textarea','field'); ta.maxLength=2000; ta.value=st.answer||''; ta.placeholder='Answer in your own words (2000 characters)'; ta.setAttribute('aria-label','Your answer'); p.appendChild(ta);
  var r=el('div','row'); r.style.marginTop='8px'; r.appendChild(btn(st.answer?'Update answer':'Post answer','warm',function(){var v=ta.value.trim();if(!v)return;NN.api.saveAnswer(v).then(function(){NN.toast('Answer posted in Monoplace');});}));
  if(st.answer) r.appendChild(btn('Delete','ghost',function(){NN.api.saveAnswer('').then(function(){ta.value='';NN.toast('Answer deleted');});}));
  r.appendChild(btn('Read the answers','ghost',toMp)); p.appendChild(r);
}
function drawMP(p){
  var q=el('div','qcard'); q.innerHTML='<small>Monoplace · 18+ only</small><p>'+esc(NN.MONTHLY.question)+'</p>'; p.appendChild(q);
  para(p,'Every answer to this month’s question. Words are not censored here, but the room is moderated.','muted').style.marginTop='10px';
  var list=el('div'); p.appendChild(list);
  NN.api.monthly().then(function(m){
    var arr=m.answers.map(function(a){return {by:a[0],algo:a[1],text:a[2]};}); if(st.answer) arr.unshift({by:'__me',algo:st.nameColorOn?st.nameColor:null,text:st.answer});
    arr.forEach(function(a){var d=el('div','cmt');d.innerHTML=personName(a.by,a.algo)+'<p>'+esc(a.text)+'</p>';list.appendChild(d);});
    if(!arr.length) para(list,'No answers yet. Be the first from the MonoQuestion tab.','muted');
  });
}
function drawTT(p){
  para(p,'Every view has a standing for the month. You get one vote per month, across all views.','muted');
  var sel=el('select','field'); sel.setAttribute('aria-label','View');
  st.joined.forEach(function(s){ if(NN.THETALK[s]){var o=el('option');o.value=s;o.textContent=NN.bySlug[s].name;sel.appendChild(o);} });
  if(st.vote&&st.vote.slug) sel.value=st.vote.slug; p.appendChild(sel);
  var box=el('div'); box.style.marginTop='12px'; p.appendChild(box);
  function draw(){
    var slug=sel.value; box.innerHTML=''; var c=NN.bySlug[slug];
    NN.api.standings(slug).then(function(rows){
      var max=Math.max.apply(null,rows.map(function(r){return r.votes;}))||1;
      rows.forEach(function(r){
        var mine=st.vote&&st.vote.slug===slug&&st.vote.key===r.key, v=r.votes+(mine?1:0), person=NN.PEOPLE[r.key];
        var d=el('div'); d.innerHTML='<div class="row" style="justify-content:space-between;margin-top:8px"><span>'+personName(r.key,slug)+' <span class="muted">@'+esc(person.user)+'</span></span></div><div class="bar" style="--p:'+Math.round(v/max*100)+'%;--c:'+c.css.replace('hsl(','hsl(').replace(/(\d+)%\)$/,function(m,l){return Math.max(28,parseInt(l)-18)+'%)';})+'"><i></i><b>'+v+' votes</b></div>';
        var b=btn(mine?'Your vote':'Vote',mine?'warm':'ghost',function(){
          if(mine){NN.api.retractVote().then(function(){NN.toast('Vote taken back');draw();});}
          else if(st.vote){NN.toast('You already voted this month. Take that vote back first.');}
          else NN.api.castVote(slug,r.key).then(function(){NN.toast('Voted for '+person.name);draw();});});
        b.style.marginTop='4px'; d.appendChild(b); box.appendChild(d);
      });
      if(!rows.length) para(box,'No standings yet.','muted');
    });
  }
  sel.addEventListener('change',draw); draw();
}

/* ───────── me ───────── */
var MODES=[['custom-desk','Custom desk','Depth, light, and a desk you can rearrange.','desk'],['standard-desk','Standard desk','The same desk, fixed in place.','desk'],
           ['custom-plain','Custom plain','No depth. You can still move the buttons.','plain'],['standard-plain','Standard plain','No depth, nothing to move.','plain']];
NN.openMe=function(){
  openSheet({key:'me',root:'me',title:st.name,sub:'@'+st.user,build:function(body){
    h3(body,'Your name'); var nf=el('input','field'); nf.type='text'; nf.maxLength=30; nf.value=st.name==='You'?'':st.name; nf.placeholder='Your name'; nf.setAttribute('aria-label','Your name'); body.appendChild(nf);
    nf.addEventListener('change',function(){ NN.api.setName(nf.value).then(function(v){ NN.toast('Hello, '+v+'. Your library has your name on it now.'); var h=document.querySelector('.sheet:last-child h2'); if(h&&h.firstChild) h.firstChild.textContent=v; NN.refreshBooks&&NN.refreshBooks(); }).catch(function(e){NN.toast(e.message);}); });
    h3(body,'How your screen looks'); var g=el('div','modes'); g.setAttribute('role','radiogroup'); body.appendChild(g);
    MODES.forEach(function(m){var b=el('button','mode');b.type='button';b.setAttribute('role','radio');b.setAttribute('aria-checked',st.mode===m[0]?'true':'false');
      b.innerHTML='<div class="pv '+m[3]+'"></div><b>'+m[1]+'</b><small>'+m[2]+'</small>';
      b.addEventListener('click',function(){NN.setMode(m[0]);[].forEach.call(g.children,function(x){x.setAttribute('aria-checked',x===b?'true':'false');});}); g.appendChild(b);});
    h3(body,'Appearance'); var ths=el('select','field'); ths.setAttribute('aria-label','Appearance'); [['auto','Auto (follows your device)'],['day','Day'],['night','Night']].forEach(function(t){var o=el('option');o.value=t[0];o.textContent=t[1];ths.appendChild(o);}); ths.value=st.theme||'auto';
    ths.addEventListener('change',function(){st.theme=ths.value;NN.saveState();NN.applyTheme();}); body.appendChild(ths);
    h3(body,'Your desk');
    body.appendChild(sw('Mix views','Show notes from every view together. Off shows only one.',st.mix,function(v){st.mix=v;if(v)st.only=null;else if(!st.only)st.only=st.joined[0]||null;NN.saveState();NN.applyFilter();}));
    body.appendChild(sw('Lamp','Tap the lamp head on the desk to switch it too.',S.lamp.switch,function(v){if(v!==S.lamp.switch)S.toggleLamp();}));
    var tl=btn('Tilt the desk with my phone','ghost',function(){NN.enableGyro&&NN.enableGyro().then(function(r){NN.toast(r==='granted'?'Move your phone to look around the desk.':'Tilt is not available here.');});}); tl.style.margin='12px 8px 0 0'; body.appendChild(tl);
    var rl=btn('Put everything back','ghost',function(){try{localStorage.removeItem('nn.layout');}catch(e){} location.reload();}); rl.style.marginTop='12px'; body.appendChild(rl);
    h3(body,'Language'); para(body,'You read everything in this language. Notes in other languages are translated for you, with the original one tap away.','muted');
    var sel=el('select','field'); sel.setAttribute('aria-label','Reading language'); NN.LANGS.forEach(function(l){var o=el('option');o.value=l;o.textContent=l;sel.appendChild(o);}); sel.value=st.language;
    sel.addEventListener('change',function(){st.language=sel.value;NN.saveState();NN.refreshNotes();NN.toast('Reading in '+sel.value);}); body.appendChild(sel);
    h3(body,'Name color'); var jn=st.nameColor?NN.colorOf(st.nameColor):null;
    if(jn){ para(body,'You wear the '+jn.name+' color in chat and answers. It lapses after 4 months without activity there.','muted');
      body.appendChild(sw('Show my name in '+jn.name+' color','',st.nameColorOn,function(v){st.nameColorOn=v;NN.saveState();})); }
    h3(body,'LoveNote'); para(body,'One heart a month. It can be anonymous or signed. The person who gets it speaks first.','muted');
    var st2=el('select','field'); st2.setAttribute('aria-label','Relationship status'); ['Single','Dating','Married'].forEach(function(s){var o=el('option');o.textContent=s;st2.appendChild(o);}); st2.value=st.relationship;
    st2.addEventListener('change',function(){st.relationship=st2.value;NN.saveState();}); body.appendChild(st2);
    para(body,'Dating or married limits LoveNotes to your close friends.','muted').style.marginTop='6px';
    var r=el('div','row'); r.style.marginTop='10px'; r.appendChild(btn('Send a LoveNote','warm',function(){NN.openSendLove();})); r.appendChild(btn('Drop the demo heart','ghost',function(){closeAll();NN.dropHeart(true);})); body.appendChild(r);
  }});
};
NN.openSendLove=function(){
  openSheet({key:'sendlove',title:'Send a LoveNote',sub:st.sentLoveNote===NN.MONTHLY.month?'You have used this month’s heart.':'You get one a month.',build:function(body){
    var done=st.sentLoveNote===NN.MONTHLY.month;
    h3(body,'To'); var sel=el('select','field'); sel.setAttribute('aria-label','Send to'); ['Inés','Camille','Hana','Jonas'].forEach(function(n){var o=el('option');o.textContent=n+' (close friend)';sel.appendChild(o);}); body.appendChild(sel);
    h3(body,'Your note'); var ta=el('textarea','field'); ta.maxLength=200; ta.placeholder='Up to 200 characters'; ta.setAttribute('aria-label','Note'); body.appendChild(ta);
    var anon=sw('Send it anonymously','They will not see your name. An admin can look the sender up, and every lookup is logged.',true,function(){}); body.appendChild(anon);
    var b=btn(done?'Already sent this month':'Send LoveNote','warm',function(){var v=ta.value.trim();if(!v)return;NN.api.sendLoveNote('',v,true).then(function(){NN.toast('LoveNote sent');pop();});}); b.disabled=done; b.style.marginTop='14px'; body.appendChild(b);
  }});
};

/* ───────── the LoveNote that lands on the desk ───────── */
NN.openLoveNote=function(){
  var ln=NN.LOVENOTE; var msgsEl;
  openSheet({key:'lovenote',title:'LoveNote',sub:(ln.anonymous?'Anonymous':'Signed')+' · '+ln.when,build:function(body){
    var card=el('div','lcard'); card.innerHTML='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21C5 15 2 11 2 7.6 2 4.9 4.1 3 6.6 3 8.9 3 11 4.4 12 6.3 13 4.4 15.100 3 17.4 3 19.900 3 22 4.900 22 7.600 22 11 19 15 12 21z"/></svg><p>'+esc(ln.note)+'</p>'; body.appendChild(card);
    para(body,'Only you can speak first here. If you do not want to, close it and nothing is sent.','muted').style.marginTop='12px';
    msgsEl=el('div','msgs'); body.appendChild(msgsEl);
    function render(){NN.api.loveNote().then(function(d){msgsEl.innerHTML='';d.messages.forEach(function(m){var x=el('div','msg me');x.innerHTML='<span class="nm">You</span><span class="t">'+esc(m.text)+'</span>';msgsEl.appendChild(x);});});}
    render(); body._render=render;
    var r=el('div','row'); r.style.marginTop='18px'; r.appendChild(btn('Block this sender','ghost',function(){NN.toast('Blocked. They cannot send you another.');closeAll();})); body.appendChild(r);
    st.loveSeen=true; NN.saveState();
  },footer:function(sh){
    var f=el('div','composer'), ta=el('textarea','field'); ta.rows=1; ta.maxLength=500; ta.placeholder='Reply'; ta.setAttribute('aria-label','Reply');
    var send=btn('Send','warm',function(){var v=ta.value.trim();if(!v)return;NN.api.replyLoveNote(v).then(function(){ta.value='';sh.querySelector('.sh-body')._render();});});
    f.appendChild(ta); f.appendChild(send); return f;
  }});
};
var heartDropped=false;
NN.dropHeart=function(force){
  if(heartDropped&&!force) return; if(!S.mode.desk){ if(force) NN.openLoveNote(); return; }
  heartDropped=true;
  var old=S.byId.heart; if(old){old.obj.remove();S.items.splice(S.items.indexOf(old),1);delete S.byId.heart;}
  var b=el('div'); b.style.cssText='width:84px;height:74px';
  b.innerHTML='<svg viewBox="0 0 84 74" width="84" height="74" aria-hidden="true"><defs><linearGradient id="hg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff7a8d"/><stop offset=".55" stop-color="#d93b52"/><stop offset="1" stop-color="#9f2236"/></linearGradient></defs>'
   +'<path d="M42 70C14 50 4 36 4 23 4 11 13 3 25 3c7 0 13 4 17 10C46 7 52 3 59 3c12 0 21 8 21 20 0 13-10 27-38 47z" fill="url(#hg)"/><path d="M42 70C14 50 4 36 4 23 4 11 13 3 25 3c7 0 13 4 17 10" fill="none" stroke="rgba(255,255,255,.55)" stroke-width="1.6"/>'
   +'<circle cx="42" cy="34" r="9" fill="#f6d9a8" opacity=".92"/><circle cx="42" cy="34" r="5.5" fill="none" stroke="#b07a2d" stroke-width="1.4"/></svg>';
  b.setAttribute('role','button'); b.tabIndex=0; b.setAttribute('aria-label','A LoveNote has landed on your desk. Open it.');
  var x=S.focus.x+(innerWidth>700?130:70)+Math.random()*60, y=S.focus.y-70+Math.random()*120;
  var it={id:'heart',type:'heart',cls:'note heart',x:x,y:y,r:-9+Math.random()*18,h:15,body:b,drag:false,onTap:function(){NN.openLoveNote();}};
  S.add(it); var base=it.h, t0=performance.now(), D=1100, body=it.body; body.style.transition='none';
  function bounce(u){ // fall, hit, two small bounces
    if(u<.6){var k=u/.6;return 1-k*k;} if(u<.82){var k2=(u-.6)/.22;return .22*(1-Math.pow(2*k2-1,2));} var k3=(u-.82)/.18;return .06*(1-Math.pow(2*k3-1,2));}
  (function step(now){
    var u=Math.min(1,(now-t0)/D), z=base+bounce(u)*(NN.reduced?0:420);
    body.style.transform='translateZ('+z.toFixed(1)+'px)'; it.h=z; S.lightOne(it);
    if(u<1) requestAnimationFrame(step); else {it.h=base;body.style.transition='';body.style.transform='';S.lightOne(it);}
  })(t0);
};

/* ───────── the glass rail ───────── */
var ICONS={
  desk:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="5.5" width="18" height="13" rx="2.2"/><path d="M7 9.5h5M7 13h3.2"/><circle cx="16.3" cy="13.2" r="2.2"/></svg>',
  views:'<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="3.5" width="16" height="4.2" rx="1"/><rect x="6" y="9.8" width="14" height="4.2" rx="1"/><rect x="3" y="16.1" width="15" height="4.2" rx="1"/></svg>',
  chat:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 5h16v11H10l-5 4v-4H4z"/><path d="M8 9.5h8M8 12.5h5"/></svg>',
  events:'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 20L12 4l9 16z"/><path d="M12 4v3M8.600 20L12 13l3.400 7"/></svg>',
  me:'<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="8.2" r="3.6"/><path d="M5 20c.8-4 3.500-6 7-6s6.200 2 7 6"/></svg>'
};
var ITEMS={desk:'Desk',views:'Views',chat:'Chat',events:'Events',me:'Me'};
var order=(function(){ var o=(st.rail||[]).map(function(i){return i==='algorithms'?'views':i==='monthly'?'events':i;});
  return (o.length===5&&Object.keys(ITEMS).every(function(k){return o.indexOf(k)>=0;}))?o:['desk','views','chat','events','me']; })();
var suppress=false;
function buildRail(){
  rail.innerHTML='';
  order.forEach(function(id){
    var b=el('button','rb',ICONS[id]+'<span>'+ITEMS[id]+'</span>'); b.type='button'; b.dataset.id=id; b.setAttribute('aria-label',ITEMS[id]);
    b.addEventListener('click',function(){
      if(suppress) return;
      var R=NN.rooms, cur=R&&R.cur;
      if(id==='desk'){ closeAll(); if(cur) NN.leaveRoom(); updateRail(); return; }
      if(S.mode.desk&&R&&R.has(id)){
        if(cur&&cur.id===id){ if(stack.length) closeAll(); else NN.leaveRoom(); updateRail(); return; }
        closeAll(); NN.enterRoom(id); updateRail(); return;
      }
      var open=stack.length&&stack[0].rootKey===id;
      if(open&&stack.length===1){closeAll();return;}
      closeAll(); setTimeout(function(){ ({views:NN.openViews,chat:NN.openChat,events:NN.openMonthly,me:NN.openMe})[id](); },stack.length?60:0);
    });
    rail.appendChild(b);
  });
  updateRail();
}
/* in the custom modes you can pick a button up and move it */
var drag=null;
rail.addEventListener('pointerdown',function(e){
  var b=e.target.closest('.rb'); if(!b||document.body.dataset.custom!=='1') return;
  drag={b:b,y0:e.clientY,pid:e.pointerId,on:false,off:0};
  drag.t=setTimeout(function(){ if(!drag) return; drag.on=true; b.classList.add('moving'); try{rail.setPointerCapture(drag.pid);}catch(_){} if(navigator.vibrate)try{navigator.vibrate(8);}catch(_){} },260);
});
rail.addEventListener('pointermove',function(e){
  if(!drag) return; if(!drag.on){ if(Math.abs(e.clientY-drag.y0)>9){clearTimeout(drag.t);drag=null;} return; }
  var b=drag.b, kids=[].slice.call(rail.children), dy=e.clientY-drag.y0; b.style.transform='translateY('+dy+'px) scale(1.07)';
  var bc=b.getBoundingClientRect(), cy=bc.top+bc.height/2, idx=kids.indexOf(b);
  kids.forEach(function(k,i){ if(k===b) return; var r=k.getBoundingClientRect(), c=r.top+r.height/2;
    if((i<idx&&cy<c)||(i>idx&&cy>c)){ var before=b.getBoundingClientRect().top; if(i<idx) rail.insertBefore(b,k); else rail.insertBefore(b,k.nextSibling);
      var after=b.getBoundingClientRect().top; drag.y0+=after-before; b.style.transform='translateY('+(e.clientY-drag.y0)+'px) scale(1.07)'; } });
});
function endDrag(){ if(!drag) return; clearTimeout(drag.t); if(drag.on){ drag.b.classList.remove('moving'); drag.b.style.transform='';
  order=[].map.call(rail.children,function(k){return k.dataset.id;}); st.rail=order; NN.saveState(); suppress=true; setTimeout(function(){suppress=false;},50); }
  drag=null; }
rail.addEventListener('pointerup',endDrag); rail.addEventListener('pointercancel',endDrag);

/* ───────── modes, filtering, translation ───────── */
NN.setMode=function(m){
  var desk=m.indexOf('desk')>=0, custom=m.indexOf('custom')===0; st.mode=m; NN.saveState();
  document.body.dataset.mode=m; document.body.dataset.desk=desk?'1':'0'; document.body.dataset.custom=custom?'1':'0';
  S.mode.desk=desk; S.mode.custom=custom; if(!desk&&NN.rooms&&NN.rooms.cur){ closeAll(); NN.leaveRoom(); } if(desk){S.dirtyCam=S.dirtyLight=true; setTimeout(function(){S.resize();},30);} else renderPlain();
};
NN.applyFilter=function(){
  S.items.forEach(function(it){ if(it.type!=='note'||!it.post) return; it.obj.style.display=(st.mix||st.only===it.post.algo)?'':'none'; });
  if(!S.mode.desk) renderPlain();
};
NN.refreshNotes=function(){
  S.items.forEach(function(it){ if(it.type!=='note'||!it.post) return; var p=it.post, tx=it.body.querySelector('.tx'); if(tx) tx.textContent=NN.noteText(p);
    var tr=it.body.querySelector('.tr'); if(tr) tr.style.display=(p.tr&&p.lang!==st.language)?'':'none'; S.measure(it); });
  S.dirtyLight=true; if(!S.mode.desk) renderPlain();
};
function renderPlain(){
  var col=$('#plain .col'); col.innerHTML='';
  NN.POSTS.filter(function(p){return st.mix||st.only===p.algo;}).slice().sort(function(a,b){return a.id-b.id;}).forEach(function(p){
    var c=NN.colorOf(p.algo), d=el('div','pcard'); d.tabIndex=0; d.setAttribute('role','button');
    d.innerHTML='<div class="who" style="color:hsl('+c.h+' 80% 72%)">'+esc(NN.PEOPLE[p.by].name)+'<span>in '+esc(c.name)+' · '+esc(p.ago)+'</span></div><p>'+esc(NN.noteText(p))+'</p><div class="foot"></div>';
    var f=d.querySelector('.foot'); p.lenses.forEach(function(l){var t=NN.lensTape(l);t.addEventListener('click',function(ev){ev.stopPropagation();NN.openLens(l);});f.appendChild(t);}); f.appendChild(el('span','stat','♥ '+p.likes+'  ✎ '+p.comments));
    d.addEventListener('click',function(){NN.openNote(p);}); d.addEventListener('keydown',function(e){if(e.key==='Enter')NN.openNote(p);}); col.appendChild(d);
  });
}
NN.initUI=function(){
  buildRail(); NN.setMode(st.mode||'custom-desk'); NN.applyFilter();
  if(!st.lampOn){ }
};
})();
