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
  loveSeen:false,rail:null,lampOn:true,theme:'auto',
  books:[],nicks:['dice','weight','duck','cactus']
};
function load(){ try{ var o=JSON.parse(localStorage.getItem('nn.state')||'null'); return Object.assign({},DEFAULT,o||{}); }catch(e){ return Object.assign({},DEFAULT); } }
NN.state=load();
NN.saveState=function(){ try{ localStorage.setItem('nn.state',JSON.stringify(NN.state)); }catch(e){} };
var P=function(v){return Promise.resolve(v);};
/* the library: politics and ideology live in a cupboard at the bottom, the rest of the shelves come in this order */
NN.CAB=['political','ideological'];
NN.SHELF_ORDER=['hobby','internet','tech','lifestyle','lgbtqia','religious'];
NN.CAT_BLURB={hobby:'make something, go somewhere',internet:'loud, fast and online',tech:'wires and worries',lifestyle:'how we live',lgbtqia:'the pride shelf',religious:'the big questions'};
var chatLog={}, comments={}, loveMsgs=[], sendTimes=[];

function hash(n){ n=(n*2654435761)>>>0; return n; }
NN.members=function(c){ return 800+hash(c.id*7+3)%9200; };

/* Books you make are group chats. Today they live in this browser. The database has no private group room yet
   (chat_room.kind allows public, community, monoquestion and thetalk), so the real version needs a 'group' kind
   plus a member table: see README. */
NN.BOOK_MAX=12;
NN.bookRoom=function(b){
  var n=1+(b.invited||[]).length;
  return {id:'bk-'+b.id,name:b.name,sub:(b.open?'Open group chat':'Invite only group chat')+' · '+n+(n===1?' person':' people'),algo:null,online:n,mine:true,hue:b.hue,book:b};
};
NN.findRoom=function(id){
  var r=NN.ROOMS.filter(function(x){return x.id===id;})[0]; if(r) return r;
  var b=(NN.state.books||[]).filter(function(x){return 'bk-'+x.id===id;})[0]; return b?NN.bookRoom(b):null;
};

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
  rooms:function(){ var j=NN.state.joined;
    var base=NN.ROOMS.filter(function(r){ return !r.algo || j.indexOf(r.algo)>=0; });
    return P(base.concat((NN.state.books||[]).map(NN.bookRoom))); },
  books:function(){ return P(NN.state.books||[]); },
  makeBook:function(o){
    var s=NN.state; s.books=s.books||[];
    if(s.books.length>=NN.BOOK_MAX) return Promise.reject(new Error('You can keep '+NN.BOOK_MAX+' books of your own. Delete one first.'));
    var name=String(o.name||'').trim().slice(0,40); if(!name) return Promise.reject(new Error('Give your book a name first.'));
    var id=Date.now().toString(36)+s.books.length;
    var b={id:id,name:name,hue:o.hue==null?30:o.hue,open:!!o.open,invited:(o.invited||[]).slice(0,40),made:Date.now()};
    s.books.push(b); NN.saveState();
    var key='bk-'+id, who=b.invited[0], p=who&&NN.PEOPLE[who];
    chatLog[key]=[{by:'__me',algo:s.nameColorOn?s.nameColor:null,text:'I made this book. Say hi.',when:'now'}];
    if(p) chatLog[key].push({by:who,algo:null,text:'Hi! Glad to be in here.',when:'now'});
    return P(b); },
  deleteBook:function(id){ var s=NN.state; s.books=(s.books||[]).filter(function(b){return b.id!==id;}); delete chatLog['bk-'+id]; NN.saveState(); return P(true); },
  setName:function(name){ var v=String(name||'').trim().slice(0,30); if(!v) return Promise.reject(new Error('Type a name first.')); NN.state.name=v; NN.saveState(); return P(v); },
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
