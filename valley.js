// A low-resolution panorama. Paint the terrain once and animate only the water, sky and leaves.
(() => {
  const W = 720, H = 420, horizon = 265, sunX = 480, sunY = 160;
  const canvas = document.querySelector('#valley');
  const paint = document.createElement('canvas');
  paint.width = canvas.width = W;
  paint.height = canvas.height = H;
  let c = paint.getContext('2d'), seed = 94;
  function rand() { seed = seed * 16807 % 2147483647; return seed / 2147483647 }
  const pick = a => a[Math.floor(rand()*a.length)];
  function rect(x,y,w,h,color) {
    c.fillStyle = color;
    c.fillRect(Math.floor(x),Math.floor(y),Math.ceil(w),Math.ceil(h));
  }
  function fade(y,h,colors) {
    const g = c.createLinearGradient(0,y,0,y+h);
    colors.forEach((v,i)=>g.addColorStop(i/(colors.length-1),v));
    rect(0,y,W,h,g);
  }
  function orb(x,y,r,color) {
    for (let i=-r;i<=r;i++) {
      const a = Math.round(Math.sqrt(r*r-i*i));
      rect(x-a,y+i,2*a+1,1,color);
    }
  }
  function glow(x,y,r,color) {
    const g = c.createRadialGradient(x,y,0,x,y,r);
    g.addColorStop(0,color);g.addColorStop(1,color.slice(0,7)+'00');
    rect(x-r,y-r,r*2,r*2,g);
  }
  function cloud(x,y,w,h,tint,shade) {
    for(let j=0;j<10;j++){
      let left=rand()*.8, height=(1-Math.abs(.5-left))*h*(.3+rand()*.7);
      rect(x+w*left,y-height,w*(.13+rand()*.18),height,tint);
    }
    rect(x,y-2,w,3,tint);
    rect(x+w*.08,y+1,w*.84,1,shade);
    rect(x+w*.32,y+3,w*.44,1,shade);
    rect(x+w*.94,y-1,w*.20,1,tint);
  }
  fade(0,270,['#ffedcc','#ffedc3','#ffdc99','#ffaf72','#ed7864']);
  glow(180,105,270,'#fff5d9fb');
  glow(sunX,sunY,190,'#ffce60c9');
  for(let i=0;i<35;i++){
    const x=rand()*W, y=60+rand()*136;
    if(x<345&&x>25)continue;
    rect(x,y,rand()*49+5,rand()*2+1,'#fff9c54a');
  }
  for(const q of [[628,101,104,20],[276,96,72,7],[373,99,55,7],[485,72,95,11],[10,70,76,8],[505,173,119,9],[487,194,43,5],[403,81,37,4],[-40,167,76,13]])cloud(...q,'#fffae0ac','#ffd79292');
  glow(sunX,sunY,85,'#fff39dbb');
  orb(sunX,sunY,38,'#fff6adc0');
  orb(sunX,sunY,35,'#fffde1');
  for (let y=0;y<4;y++)rect(sunX-40+rand()*16,176+y*5,85,1,'#ffdb86b0');
  function pine(x,y,s,col,light) {
    x=Math.round(x); y=Math.round(y);s=Math.ceil(s);
    const b=Math.max(1,Math.round(s/19));
    rect(x-b/2,y-s+s*.16,b,s*.84,col);
    rect(x-1,y-s,2,s*.2,col);
    for(let i=0;i<5;i++){
      let w=(i+2)*s/31, top=y-s+s*(.07+i*.133);
      rect(x-w*.46,top,w*.95,s*.11,col);
      rect(x-w*.78,top+s*.06,w*1.5,s*.09,col);
      rect(x-w,top+s*.12,w*2,s*.07,col);
      if(light){
        rect(x-w,top+s*.12,w*.4,s*.045,light);
        rect(x-w*.78,top+s*.06,w*.4,s*.04,light);
      }
    }
  }
  function line(points, x) {
    let i=1;
    while(i<points.length-1&&x>points[i][0])i++;
    const [a,b]=points[i-1],[d,e]=points[i];
    return b+(e-b)*(x-a)/(d-a);
  }
  function ridge(points,main,lit,shadow,step,tree=0) {
    let off=0, last=0;
    for(let x=0;x<W;){
      const dx=step*(1+Math.floor(rand()*3));
      off=off*.65+(rand()-.5)*step*1.55;
      const y=Math.round((line(points,x)+off)/step)*step;
      rect(x,y,dx,H-y,main);
      if (lit){
        rect(x,y,dx,step,lit);
        if (y<last) rect(x,y,Math.max(1,dx*.45),step+rand()*(last-y)*2,lit);
        else rect(x,y+step,dx*.72,rand()*step*7,shadow);
      }
      if(tree && rand()>.18)pine(x+2,y+2,tree*(.25+rand()*.8),main);
      last=y;x+=dx;
    }
  }
  ridge([[0,211],[61,241],[270,222],[338,199],[366,166],[392,183],[413,146],[461,204],[494,212],[552,137],[571,128],[620,194],[654,155],[720,176]],'#ed9b70','#ffba75','#e9926a',4);
  ridge([[0,235],[165,263],[298,235],[375,182],[397,188],[437,219],[474,223],[512,203],[566,171],[593,193],[668,146],[720,153]],'#d47b65','#ee9965','#c87164',4);
  ridge([[0,201],[90,263],[302,250],[363,217],[388,206],[462,248],[555,216],[612,178],[720,172]],'#a75f61','#cf7862','#995862',3,10);
  ridge([[0,218],[100,261],[252,275],[332,246],[374,231],[413,238],[465,257],[527,237],[608,201],[720,199]],'#724c58','#9d5754','#634356',3,14);
  ridge([[0,217],[47,247],[228,282],[349,246],[413,261],[483,271],[526,254],[567,249],[633,218],[720,211]],'#4c4052',null,null,2,16);
  glow(472,232,134,'#ffb859aa');
  // Terraced shore and a winding reflection.
  fade(horizon,H-horizon,['#ffb865','#e97957','#845463','#333954']);
  for(let y=horizon;y<H;y++){
    const depth=y-horizon;
    const cx=sunX-depth*.55+Math.sin(depth*.12)*depth*.18;
    const width=6+depth*.46;
    for(let j=0;j<22;j++) {
      let x=rand()*W;
      rect(x,y,rand()*14+1,1,pick(['#ffe7a260','#d1645770','#4c485c4f']));
    }
    for(let j=0;j<3;j++)rect(cx+(rand()-.5)*2*width,y,2+rand()*width*.78,1,pick(['#fff4ad','#ffd773','#ffb954','#ffe47d']));
  }
  function bank(y,x,w,light,rock) {
    rect(x,y,w,4,rock);
    rect(x+5,y+4,w*.95,2,rock);
    rect(x,y,w,1,light);
    rect(x+3,y+8,w*.48,1,rock);
  }
  for(const [y,x] of [[264,437],[269,406],[274,366],[280,367],[285,390],[291,425],[296,415],[304,381],[310,327],[318,262],[330,223],[340,254],[347,349],[351,377],[359,361],[370,307],[380,289]])bank(y,0,x,'#9c5d52','#423947');
  for (const [y,x] of [[266,519],[271,510],[277,524],[285,558],[294,538],[300,517],[308,487],[314,467],[322,481],[332,527],[345,571],[360,581],[375,527]])bank(y,x,W-x,'#a46152','#413440');
  ridge([[0,241],[56,259],[94,290],[184,301],[238,282],[289,270],[314,266],[353,280],[388,292],[372,296],[387,323],[398,391],[425,442],[720,500]],'#393644',null,null,2,22);
  for(let i=0;i<80;i++){
    const x=rand()*322;
    pine(x,303,rand()*30+8,'#2c303e','#624048');
  }
  // Rocky islands, with a sunlit rim and broken faces.
  function rock(x,y,w,h,top,face,side) {
    rect(x,y,w,h,face); rect(x,y,w*.22,h,side);rect(x,y,w,3,top);
    for(let i=0;i<w*h/28;i++) {
      const a=rand()*(w-5),b=rand()*(h-5);
      rect(x+a,y+b+3,rand()*4+1,rand()*4+1,pick(['#080c1c26','#ffa96610','#04061524']));
    }
  }
  function ledge(x,y,w,h) {
    rock(x,y,w,h,'#ffb739','#482a32','#843f34');
    rect(x,y+3,w,4,'#af4926');
    for(let i=0;i<w;i+=2){
      const l=Math.floor(rand()*4);
      rect(x+i,y+2,2,l+1,pick(['#f37822','#e65a1c','#ff982c']));
      if(rand()<.45)rect(x+i,y-l,1,l,pick(['#ffce49','#d55820','#ffef74']));
    }
  }
  for(let i=0;i<22;i++)pine(548+rand()*176,253,23+rand()*64,'#382e3a','#80443a');
  for(const a of [[632,228,100,161],[578,246,60,138],[548,254,42,120],[537,260,26,60],[523,277,25,34],[510,285,18,15]])rock(...a,'#b65c35','#312532','#57313a');
  for(const a of [[565,221,185,26],[544,228,94,26],[535,238,48,23],[569,255,69,39],[596,277,143,69],[626,266,94,30],[641,211,94,30]])ledge(...a);
  // A block-canopy tree on the near bluff.
  function cluster(x,y,w,h,shade) {
    let p=shade?['#692539','#9f3230','#ca391d','#f3661b']:['#bb361d','#e45019','#ff851b','#ffb32f'];
    rect(x,y,w,h,p[0]);rect(x,y,w*.78,h*.77,p[1]);rect(x,y,w,.26*h,p[2]);rect(x,y,w,.10*h,p[3]);
    for(let i=0;i<w*h/5;i++) {
      const a=rand()*w,b=rand()*h;
      const t=Math.min(3,Math.max(0,Math.floor(3.6-b/h*2-a/w*1.1+rand()*2-1)));
      rect(x+a-2,y+b-2,1+rand()*4,1+rand()*4,p[t]);
    }
    for(let i=0;i<w/2;i++)rect(x+rand()*w,y+h-1,1+rand()*3,rand()*6,p[0]);
  }
  function trunk(x,y,w,h){
    rect(x,y,w,h,'#38202b'); rect(x,y,w*.2,h,'#813421');
    for(let j=0;j<w;j++)rect(x+rand()*(w-2),y+rand()*(h*.82),1+rand(),h*.17,pick(['#4e2526','#5d2924','#e96a2429']));
  }
  trunk(604,147,22,76);trunk(593,176,14,15);trunk(577,165,22,13);trunk(620,154,25,13);trunk(635,140,14,20);
  trunk(600,212,32,10);
  for(const a of [[578,134,82,32,1],[541,145,50,26,0],[637,141,52,27,1],[566,118,58,36,0],[610,117,53,32,1],[584,102,57,25,0],[556,134,31,17,0],[525,156,39,15,0]])cluster(...a);
  glow(543,173,54,'#ff9a303d');
  for(let i=0;i<12;i++){
    let x=563+rand()*128,y=218-rand()*5;
    rect(x,y,1,224-y,'#724029');rect(x-1,y,3,2,pick(['#ffe1b2','#fff481','#f0401b']));
  }
  for(const a of [[0,284,114,81],[105,304,72,73],[172,317,60,72],[221,326,41,45],[252,341,55,35]])rock(...a,'#5f3c38','#302631','#472d36');
  for(let i=0;i<33;i++){
    const x=rand()*337;
    pine(x,353,Math.max(15,98-x*.22)*(.45+rand()*.7),'#222332','#4d3436');
  }
  for(let i=0;i<34;i++){
    const x=501+rand()*230;
    pine(x,373,20+(x-500)*.46*rand(),'#221f2b','#553037');
  }
  ridge([[0,313],[93,335],[244,362],[367,396],[410,383],[490,393],[554,342],[612,311],[720,296]],'#1a1926',null,null,3,29);
  for(const [x,y,s] of [[14,327,134],[50,340,91],[118,352,56],[262,384,70],[317,393,39],[549,389,57],[663,328,110],[703,340,171]])pine(x,y,s,'#191823','#4a2c31');
  for(let i=0;i<300;i++){
    const x=rand()*W,y=389+Math.sin(x/78)*24+rand()*43;
    rect(x,y,rand()*4+1,rand()*3+1,pick(['#201e28','#292330','#302329','#11131c']));
  }
  fade(320,100,['#14131c00','#14131c63','#14131c']);
  for(let i=0;i<43;i++)pine(335+rand()*91,392,31+rand()*42,'#1a1926','#472634');
  // Leave more sky above the left bank for the title.
  const slope=document.createElement('canvas');
  slope.width=W;slope.height=H;
  const layer=slope.getContext('2d');
  layer.imageSmoothingEnabled=false;
  for(let x=0;x<W;x++){
    const k=Math.min(1,Math.max(0,(x-194)/255));
    const delta=Math.round(91*(1-k*k*(3-2*k))/3)*3;
    let edge=110+Math.floor(k*20);
    layer.drawImage(paint,x,0,1,edge,x,0,1,edge);
    layer.drawImage(paint,x,edge,1,267-edge,x,edge,1,267-edge+delta);
    layer.drawImage(paint,x,267,1,H-267, x,267+delta,1,H-267-delta);
  }
  c = canvas.getContext('2d');
  const dust = Array.from({length:80},()=>[rand()*W,rand()*H,rand(),rand()*7]);
  function render(t){
    c.drawImage(slope,0,0);
    for(let i=0;i<9;i++) {
      const x=(352+i*29+t*(1+i%3)*.6)%340+335;
      rect(x,90+i*9,10+i%3*9,1,'#ffffe370');
    }
    for(let j=0;j<6;j++) {
      const x=389+j*9+Math.sin(t*.055+j*.2)*36,y=114-Math.sin(j*.8)*8+Math.cos(t+j);
      const dy=Math.round(Math.sin(t*3+j));
      rect(x,y,2,1,'#97553e');rect(x-2,y-dy,2,1,'#97553e');rect(x+2,y-dy,2,1,'#97553e');
    }
    dust.forEach(([a,b,r,k],i)=>{
      const wave=Math.sin(t*2+k), swing=Math.cos(t*.55+k);
      if (i<31) {
        const y=268+i*2.4,x=465-i*.68+swing*24;
        rect(x,y,3+r*(6+wave*5),1,'#fff4b49c');
      } else if(i<44){
        const u=(t*(.022+r*.024)+k)%1;
        rect(556+r*96-62*u+swing*10,144+u*92,1+Math.abs(wave)*2,2,'#e4591d');
      } else {
        const x=(a+t*2)%W,y=268+((b+t*3)%142);
        c.globalAlpha=.55+.43*wave;
        rect(x,y,1+r,1+r,'#ffd166');
        c.globalAlpha=1;
      }
    });
  }
  window.drawValley=render;
  render(0);
})();
