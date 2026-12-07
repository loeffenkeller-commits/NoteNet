/* Wires the desk together. */
(function(){
'use strict';
var NN=window.NN, S=NN.scene;

NN.saveLayout=function(){
  try{ var o={}; S.items.forEach(function(it){ if(it.type!=='lamp'&&it.type!=='heart') o[it.id]=[Math.round(it.x),Math.round(it.y),Math.round(it.r),Math.round(it.h*10)/10]; });
    o.lamp=[Math.round(S.lamp.x),Math.round(S.lamp.y)]; localStorage.setItem('nn.layout',JSON.stringify(o)); }catch(e){}
};
function loadLayout(){ try{ return JSON.parse(localStorage.getItem('nn.layout')||'null'); }catch(e){ return null; } }

function boot(){
  S.start();
  var saved=loadLayout();
  var lamp=NN.buildLamp(); S.add(lamp); S.lampItem=lamp;
  if(saved&&saved.lamp){ S.lamp.x=saved.lamp[0]; S.lamp.y=saved.lamp[1]; }
  var props=[NN.buildBooks(),NN.buildMug(),NN.buildPlant(),NN.buildRuler(),NN.buildTape(),NN.buildEraser(),
    NN.buildPencil('pencilA',210,300,-14,['#d9a82e','#f0c64a','#f6d874','#fbe9a0']),
    NN.buildPencil('pencilB',250,330,-6,['#2d6a8f','#468fb8','#6db0d6','#a2d3ea'],176),
    NN.buildPencil('pencilC',-380,-60,24,['#a63a3a','#cd5555','#e57f7f','#f2b1b1'],184),
    NN.buildClip('clipA',34,-310,24,'#aab6c6'),NN.buildClip('clipB',-250,-14,-40,'#c7a04a'),NN.buildClip('clipC',460,106,70,'#aab6c6')];
  props.forEach(function(p){S.add(p);});
  NN.POSTS.forEach(function(p){ var n=NN.buildNote(p); n.onTap=function(it){ if(NN.openNote) NN.openNote(it.post); }; S.add(n); });
  /* nick-nacks: the ones you chose, each where it was left (or where it starts) */
  var nicks=NN.state.nicks||[]; nicks.forEach(function(id){ NN.addNick(id); });
  if(saved) S.items.forEach(function(it){ var s=saved[it.id]; if(s){ it.x=s[0]; it.y=s[1]; it.r=s[2]; if(s[3]!=null&&it.type==='note') S.setH(it,s[3]); S.place(it);} });
  NN.applyTheme&&NN.applyTheme();
  NN.initUI();
  NN.initDeskTools();
  if(NN.state.lampOn===false){ S.lamp.switch=false; }
  S.resize(); S.dirtyLight=true; S.dirtyCam=true;
  NN.refreshNotes();
  // a heart lands on the desk by itself, once, with no notification
  if(!NN.state.loveSeen) setTimeout(function(){ if(!document.hidden) NN.dropHeart(); },15000+Math.random()*6000);
}
if(document.readyState==='loading') document.addEventListener('DOMContentLoaded',boot); else boot();
})();
