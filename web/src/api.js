/* The data layer. Today it answers from the fake data in data_fake.js, kept in this browser.
   Later each function here becomes a call to the Cloudflare Worker, which calls the database functions
   (generate_mixed_feed, get_mono_question, cast_thetalk_vote, send_lovenote ...). The screens do not change. */
(function(){
'use strict';
var NN=window.NN;
var DEFAULT={
  name:'You',user:'you',language:'English',
  joined:['cooking','photography','programmers','books','gamers'],
  nameColor:'cooking',nameColorOn:true,
  mode:'custom-desk',mix:true,only:null,
  vote:null,answer:'',relationship:'Single',liked:{},reposted:{},sentLoveNote:null,
  loveSeen:false,rail:null,lampOn:true,theme:'auto'
};
function load(){ try{ var o=JSON.parse(localStorage.getItem('nn.state')||'null'); return Object.assign({},DEFAULT,o||{}); }catch(e){ return Object.assign({},DEFAULT); } }
NN.state=load();
NN.saveState=function(){ try{ localStorage.setItem('nn.state',JSON.stringify(NN.state)); }catch(e){} };
var P=function(v){return Promise.resolve(v);};
var chatLog={}, comments={}, loveMsgs=[], sendTimes=[];

function hash(n){ n=(n*2654435761)>>>0; return n; }
NN.members=function(c){ return 800+hash(c.id*7+3)%9200; };

NN.api={
  posts:function(){ return P(NN.POSTS); },
  postsIn:function(slug){ return P(NN.POSTS.filter(function(p){return p.algo===slug;})); },
  postsWithLens:function(name){ var n=name.toLowerCase(); return P(NN.POSTS.filter(function(p){return p.lenses.some(function(l){return l.toLowerCase()===n;});})); },
  relatedLenses:function(name){ var n=name.toLowerCase(), seen={}, out=[];
    NN.POSTS.forEach(function(p){ if(p.lenses.some(function(l){return l.toLowerCase()===n;})) p.lenses.forEach(function(l){ if(l.toLowerCase()!==n&&!seen[l]){seen[l]=1;out.push(l);} }); });
    return P(out); },
  comments:function(id){
    if(!comments[id]){ var h=hash(id), n=2+h%3, arr=[], who=Object.keys(NN.PEOPLE);
      for(var i=0;i<n;i++){ var k=who[(h>>>(i*3))%who.length]; arr.push({by:k,algo:NN.POSTS[(h+i)%NN.POSTS.length].algo,text:NN.COMMENT_POOL[(h>>>(i+2))%NN.COMMENT_POOL.length],when:NN.TIMES[(h+i*3)%NN.TIMES.length]}); }
      comments[id]=arr; }
    return P(comments[id]); },
  addComment:function(id,text){ var arr=comments[id]||(comments[id]=[]); var c={by:'__me',algo:NN.state.nameColorOn?NN.state.nameColor:null,text:text.slice(0,200),when:'now'}; arr.push(c); return P(c); },
  toggleLike:function(id){ var s=NN.state; s.liked[id]=!s.liked[id]; NN.saveState(); return P(s.liked[id]); },
  toggleRepost:function(id){ var s=NN.state; s.reposted[id]=!s.reposted[id]; NN.saveState(); return P(s.reposted[id]); },
  toggleJoin:function(slug){ var s=NN.state, i=s.joined.indexOf(slug); if(i<0) s.joined.push(slug); else s.joined.splice(i,1); NN.saveState(); return P(i<0); },
  rooms:function(){ var j=NN.state.joined; return P(NN.ROOMS.filter(function(r){ return !r.algo || j.indexOf(r.algo)>=0; })); },
  messages:function(room){
    if(!chatLog[room]) chatLog[room]=(NN.CHAT[room]||[]).map(function(m,i){return {by:m[0],algo:m[1],text:m[2],when:NN.TIMES[(i*2+1)%NN.TIMES.length]};});
    return P(chatLog[room]); },
  send:function(room,text){
    var now=Date.now(); sendTimes=sendTimes.filter(function(t){return now-t<60000;});
    if(sendTimes.length>=15) return Promise.reject(new Error('You can send 15 messages a minute. Try again in a moment.'));
    sendTimes.push(now);
    var m={by:'__me',algo:NN.state.nameColorOn?NN.state.nameColor:null,text:text,when:'now'};
    (chatLog[room]||(chatLog[room]=[])).push(m); return P(m); },
  monthly:function(){ return P(NN.MONTHLY); },
  standings:function(slug){ return P((NN.THETALK[slug]||[]).map(function(r){return {key:r[0],votes:r[1]};})); },
  castVote:function(slug,key){ NN.state.vote={slug:slug,key:key,month:NN.MONTHLY.month}; NN.saveState(); return P(true); },
  retractVote:function(){ NN.state.vote=null; NN.saveState(); return P(true); },
  saveAnswer:function(text){ NN.state.answer=text; NN.saveState(); return P(true); },
  loveNote:function(){ return P({note:NN.LOVENOTE,messages:loveMsgs}); },
  replyLoveNote:function(text){ var m={mine:true,text:text,when:'now'}; loveMsgs.push(m); return P(m); },
  sendLoveNote:function(to,text,anon){ NN.state.sentLoveNote=NN.MONTHLY.month; NN.saveState(); return P(true); }
};
})();
