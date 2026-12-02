/* Demo content. Everything here is fake and lives in the browser.
   When the real API exists, only NN.api (in api.js) changes: the screens keep calling it the same way. */
(function(){
var NN = window.NN;

NN.PEOPLE = {
  marisol:{name:'Marisol',  user:'marisol_k'},   tobias:{name:'Tobias',   user:'tobias.hale'},
  ines:{name:'Inés',        user:'ines.duarte'}, camille:{name:'Camille',  user:'camille_r'},
  noor:{name:'Noor',        user:'noor_a'},      ravi:{name:'Ravi',       user:'ravi.p'},
  hana:{name:'Hana',        user:'hana_t'},      jonas:{name:'Jonas',      user:'jonas_w'},
  lucia:{name:'Lucía',      user:'lucia.m'},     dev:{name:'Dev',          user:'dev_okafor'},
  sam:{name:'Sam',          user:'sam_ellis'},   petra:{name:'Petra',      user:'petra_v'},
  wren:{name:'Wren',        user:'wren'},        otis:{name:'Otis',        user:'otis.b'}
};

/* kind: sticky | index | notebook | polaroid.  x,y,r = place on the desk.  h = height above the wood. */
NN.POSTS = [
 {id:101,by:'marisol',algo:'cooking',lenses:['Cooking'],lang:'English',kind:'sticky',likes:48,comments:9,reposts:3,ago:'2h',
  text:"Day three of the sourdough starter. It smells like green apples and a little like regret. Keeping it anyway.",x:-70,y:-120,r:-5,h:9,tape:1},
 {id:102,by:'ines',algo:'photography',lenses:['Photography','Spanish'],lang:'Spanish',kind:'polaroid',likes:131,comments:22,reposts:11,ago:'5h',photo:'dawn',
  text:"Hoy subí al faro antes del amanecer. La luz de las seis y diez dura apenas cuatro minutos. Valió cada escalón.",
  tr:"I climbed the lighthouse before sunrise today. The ten-past-six light lasts barely four minutes. Worth every step.",x:128,y:30,r:6,h:14},
 {id:103,by:'dev',algo:'programmers',lenses:['Programmers','Open source'],lang:'English',kind:'index',likes:76,comments:14,reposts:8,ago:'1d',
  text:"TIL a regex that matches nothing is how you find the person who wrote it three years ago. It was me.",x:-156,y:150,r:-3,h:17},
 {id:104,by:'camille',algo:'books',lenses:['Books','French'],lang:'French',kind:'notebook',likes:64,comments:7,reposts:2,ago:'3h',
  text:"Je relis Les Misérables en deux volumes cette année. Hugo digresse, mais ses digressions sont des cathédrales.",
  tr:"I'm rereading Les Misérables in two volumes this year. Hugo digresses, but his digressions are cathedrals.",x:398,y:-70,r:-2,h:7},
 {id:105,by:'noor',algo:'minimalism',lenses:['Minimalism','Books'],lang:'English',kind:'sticky',likes:39,comments:5,reposts:1,ago:'6h',
  text:"Gave away 40 books today. Kept the 9 I will actually reread. The shelf looks like a smile with missing teeth.",x:-338,y:-196,r:5,h:12},
 {id:106,by:'jonas',algo:'gamers',lenses:['Gamers'],lang:'English',kind:'index',likes:58,comments:12,reposts:2,ago:'8h',
  text:"Beat the 90 minute boss with one health point left and a very loud kitchen. The neighbours now know my name.",x:70,y:272,r:3,h:10},
 {id:107,by:'hana',algo:'fitness',lenses:['Fitness'],lang:'English',kind:'sticky',likes:92,comments:17,reposts:4,ago:'9h',
  text:"Week 6. Deadlift 100 kg, finally. Nobody clapped, the cat left the room, I am thriving.",x:-430,y:-12,r:-6,h:8},
 {id:108,by:'petra',algo:'personal-finance',lenses:['Personal finance','German','Minimalism'],lang:'German',kind:'index',likes:41,comments:6,reposts:3,ago:'1d',
  text:"Ich habe heute meine Abos geprüft. Vier davon hatte ich komplett vergessen. Das sind 38 Euro im Monat.",
  tr:"I went through my subscriptions today. I'd completely forgotten four of them. That's 38 euros a month.",x:338,y:158,r:5,h:15},
 {id:109,by:'wren',algo:'environmentalist',lenses:['Environmentalist','Outdoor enthusiasts'],lang:'English',kind:'notebook',likes:87,comments:19,reposts:9,ago:'2d',
  text:"Our street planted 30 saplings on Saturday. If they all survive, this block has shade in ten years. Someone bring a bucket.",x:566,y:-262,r:-4,h:6},
 {id:110,by:'otis',algo:'metalheads',lenses:['Metalheads','Music enthusiasts'],lang:'English',kind:'sticky',likes:33,comments:8,reposts:1,ago:'4h',
  text:"Saw the same band in a basement and in an arena. The basement set was louder in every way that matters.",x:-212,y:332,r:6,h:13},
 {id:111,by:'ravi',algo:'ai-enthusiasts',lenses:['AI enthusiasts','Open source','Cybersecurity'],lang:'English',kind:'polaroid',likes:101,comments:31,reposts:15,ago:'7h',photo:'city',
  text:"Small models running on a phone are the most underrated thing in tech right now. No server, no waiting, nobody watching.",x:40,y:500,r:-4,h:18},
 {id:112,by:'hana',algo:'diy',lenses:['DIY','Japanese'],lang:'Japanese',kind:'index',likes:70,comments:10,reposts:5,ago:'12h',
  text:"古い本棚に紙やすりをかけた。三時間かかったけど、木目が出てきて少し泣いた。",
  tr:"I sanded down an old bookshelf. It took three hours, but the grain came through and I nearly cried.",x:304,y:384,r:3,h:16},
 {id:113,by:'lucia',algo:'parenting',lenses:['Parenting'],lang:'English',kind:'sticky',likes:144,comments:26,reposts:12,ago:'1d',
  text:"My 4-year-old explained that clouds are “sky sheep.” I have never been more convinced of anything.",x:-496,y:262,r:-3,h:5},
 {id:114,by:'sam',algo:'true-crime',lenses:['True crime','Content creators'],lang:'English',kind:'notebook',likes:52,comments:11,reposts:2,ago:'3d',
  text:"Cold case podcasts are 10% mystery and 90% someone reading old newspaper clippings in a sad voice. I'm hooked.",x:-640,y:-330,r:5,h:19},
 {id:115,by:'tobias',algo:'philosophy',lenses:['Philosophy','Agnostic'],lang:'English',kind:'index',likes:29,comments:15,reposts:3,ago:'5h',
  text:"If you remove every belief you can't justify, what's left? Mine: a very long list and a cup of tea.",x:-26,y:-430,r:2,h:20},
 {id:116,by:'noor',algo:'memes',lenses:['Memes'],lang:'English',kind:'sticky',likes:210,comments:40,reposts:30,ago:'1h',
  text:"The group chat has argued about whether a hot dog is a taco for 48 hours. We are not okay.",x:700,y:62,r:-6,h:11},
 {id:117,by:'lucia',algo:'music-enthusiasts',lenses:['Music enthusiasts','Portuguese'],lang:'Portuguese',kind:'index',likes:46,comments:4,reposts:2,ago:'10h',
  text:"Descobri uma banda de fado que mistura guitarra elétrica com viola. Estou ouvindo em loop desde segunda.",
  tr:"I found a fado band that mixes electric guitar with viola. I've had it on repeat since Monday.",x:494,y:-446,r:-5,h:21}
];

NN.COMMENT_POOL = [
 "This is the kind of post I open the app for.","Saving this one for later.","Okay, but the details are what make it.",
 "Same. Every single time.","Thank you, I needed this today.","I read this twice and smiled both times.",
 "Which one did you end up picking?","Translated and still lands.","This deserves its own lens.","Bookmarked. Do not move it."
];
NN.TIMES = ['4m','12m','31m','1h','2h','3h','5h','9h'];

/* Chat rooms. 'commons' is public, 'mono' is the 18+ room. Name colours come from the algorithm a person wears. */
NN.ROOMS = [
 {id:'commons',name:'The Commons',sub:'Public chat. Anyone can read it.',algo:null,online:128},
 {id:'cooking',name:'Cooking',sub:'View chat',algo:'cooking',online:31},
 {id:'photography',name:'Photography',sub:'View chat',algo:'photography',online:22},
 {id:'programmers',name:'Programmers',sub:'View chat',algo:'programmers',online:57},
 {id:'books',name:'Books',sub:'View chat',algo:'books',online:19},
 {id:'gamers',name:'Gamers',sub:'View chat',algo:'gamers',online:84},
 {id:'mono',name:'Monoplace',sub:'18+ only. Moderated, not filtered.',algo:null,online:12,adult:true}
];
NN.CHAT = {
 commons:[['noor','memes',"Settle it: is cereal a soup?"],['jonas','gamers',"Cereal is a cold soup. I will not be taking questions."],['ines','photography',"Good morning from the lighthouse. The sunrise was four minutes long."],['dev','programmers',"Four minutes is a long sprint."],['marisol','cooking',"My starter just doubled. Stand back."]],
 cooking:[['marisol','cooking',"Anyone have a no-knead loaf that actually works in a small oven?"],['wren','cooking',"Dutch oven, 230°C, lid on for 25. Then lid off."],['marisol','cooking',"Writing that on a sticky note right now."]],
 photography:[['ines','photography',"Golden hour is at 6:42 today. Bring a jacket."],['camille','books',"Your lighthouse shot made my week."]],
 programmers:[['dev','programmers',"Hot take: the best comment explains why, not what."],['ravi','ai-enthusiasts',"Counter: the best comment is a deleted function."]],
 books:[['camille','books',"Hugo's digressions are the plot. Fight me."],['noor','minimalism',"Nine books. I kept nine books."]],
 gamers:[['jonas','gamers',"New boss, one health point, my neighbours know my name."],['sam','true-crime',"We heard. The whole street heard."]],
 mono:[['otis','metalheads',"Monoplace is open. Say it plainly, say it kindly."]]
};

NN.MONTHLY = {
  question:"What did you change your mind about this year?",
  month:'December 2026',
  answers:[
   ['tobias','philosophy',"That being sure is the same as being right. I've retired from being sure."],
   ['hana','fitness',"That rest days are laziness. They're where the work actually lands."],
   ['wren','environmentalist',"That small things don't matter. A street of saplings says otherwise."]
  ]
};
NN.THETALK = {
  /* standings per view, this month */
  cooking:[['marisol',41],['wren',29],['ravi',18],['lucia',12],['hana',7]],
  photography:[['ines',63],['camille',34],['sam',20],['otis',11],['dev',4]],
  programmers:[['dev',88],['ravi',71],['jonas',22],['tobias',9],['noor',3]],
  books:[['camille',52],['noor',44],['tobias',31],['lucia',8],['marisol',6]],
  gamers:[['jonas',97],['sam',55],['otis',40],['hana',12],['petra',2]]
};
NN.LOVENOTE = {
  id:9001,anonymous:true,
  note:"I notice you every time you post about the lighthouse. That is all. Have a good week.",
  when:'just now'
};

NN.PHOTOS = {
  dawn:'radial-gradient(circle at 68% 62%,#fff4cf 0 5%,#ffd79a 9%,rgba(255,170,110,0) 34%),linear-gradient(180deg,#232f52 0%,#5f5a8e 34%,#e29a86 58%,#ffd49a 70%,#26343f 70.2%,#141b22 100%)',
  city:'radial-gradient(circle at 24% 38%,rgba(255,206,120,.9) 0 2px,transparent 3px),radial-gradient(circle at 56% 46%,rgba(255,206,120,.9) 0 2px,transparent 3px),radial-gradient(circle at 78% 33%,rgba(150,220,255,.9) 0 2px,transparent 3px),linear-gradient(180deg,#0e1330,#1f2a5c 55%,#51305f 80%,#e0745a 100%)',
  forest:'linear-gradient(180deg,#9fc7a0,#4f7f5c 52%,#1f3d2f 52.2%,#12251d)',
  sea:'linear-gradient(180deg,#bfe0f2,#7ab6d6 46%,#2c6e93 46.2%,#164a67)'
};
})();
