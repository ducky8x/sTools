(() => {
  const $ = id => document.getElementById(id);
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  let paused, time = 0, last = 0, current = 0, option = 0, start = 0, frame;
  const ctx = $('land').getContext('2d');
  function inView(el) {
    const r = el.getBoundingClientRect();
    return r.top < innerHeight && r.bottom > 0;
  }
  function animate(now) {
    if (now-last >= 1000/24) {
      time += Math.min(100,now-last)/1000;
      last = now;
      const demoVisible=!$('scene').hidden && inView($('screen'));
      if(inView($('valley')) || demoVisible) window.drawValley(time);
      if(demoVisible) drawSample();
    }
    if(!paused) frame=requestAnimationFrame(animate);
  }
  function pause(value) {
    paused=value;
    cancelAnimationFrame(frame);
    document.body.classList.toggle('paused',paused);
    const title = paused?'Play animations':'Pause animations';
    $('motion').title=title;
    $('motion').setAttribute('aria-label', title);
    $('motion').querySelector('use').setAttribute('href',paused?'#play':'#pause');
    if(!paused) frame=requestAnimationFrame(animate);
  }
  $('motion').onclick = () => pause(!paused);
  reduce.addEventListener('change',()=>pause(reduce.matches));
  function menu(open){
    $('menu').setAttribute('aria-expanded',open);
    $('links').classList.toggle('open',open);
  }
  $('menu').onclick=()=>menu(!$('links').classList.contains('open'));
  $('links').onclick=()=>menu(false);
  document.addEventListener('keydown',e=>{if(e.key==='Escape' && $('links').classList.contains('open')){menu(false);$('menu').focus()}});
  const demos=[
    ['Crosshair','Place a crosshair at the center of your game. Choose a shape and color, then decide whether to hide it or use it as the pointer in menus.',['Plus','Dot','Circle'],'M12 2v6m0 8v6M2 12h6m8 0h6M12 12h.01M19 12a7 7 0 1 1-14 0 7 7 0 1 1 14 0'],
    ['Timer Overlay','Start a countdown with one key. Pick a duration to restart the silent preview, or switch to the app view to see the timer settings.',['15 seconds','30 seconds','1 minute'],'M20 14a8 8 0 1 1-16 0 8 8 0 0 1 16 0M12 14V9M10 2h4m4 5 2-2'],
    ['NBB Overlay','Read the predicted stronghold location without switching windows. The overlay follows Ninjabrain Bot’s local API. Try these sample measurements.',['First throw','Second throw','Third throw'],'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M16 8l-2 6-6 2 2-6z'],
    ['Screen Recording','Start with Minecraft, then add a Ninjabrain Bot window and a camera. The outlines show where each source goes. This preview uses no camera or screen access.',['Game','Add NBB','Add camera'],'M3 5h13v14H3zM16 10l6-3v10l-6-3z'],
    ['Window Backdrop','Cover the desktop behind a windowed game. Use a solid color, a gradient, an image, a GIF or a video.',['Linear','Radial','Solid'],'M3 4h18v16H3zM3 9h18M7 6.5h.1'],
    ['Key Rebinder','Inspect a key in your Karabiner-Elements profile. In this example Caps Lock sends F3. Select another key to see its position on the keyboard.',['Caps Lock','Q','Space'],'M2 5h20v14H2zM6 9h.1m4 0h.1m4 0h.1m4 0h.1M6 12h.1m4 0h.1m4 0h.1m4 0h.1M9 15h6'],
    ['Process Control','Choose what starts with Minecraft. Add the timer and recorder to a crosshair rule. Active countdowns and recordings keep going when you quit the game.',['Crosshair','Add timer','Add recorder'],'M2 12h5l3-8 4 16 3-8h5']
  ];
  // SiteDemoTests exports these states from the same views as the Mac app.
  const pages=['crosshair','timer','nbb','record','backdrop','keys','process'];
  const nextFrame=new Image();
  const durations=[15,30,60];
  const overlays=['sprite','clock','prediction',null,'fill'];
  const asset=name=>'demos/'+name+'.png';
  const appPage=()=>asset(pages[current]+'-'+(current===1?durations[option]:option));
  $('inspect').onclick=()=>{
    $('capture').alt=demos[current][0]+', '+demos[current][2][option]+' in sTools 1.0.0';
    zoom(false);
    display($('capture'),appPage());
    $('screenshot').showModal();
  };
  function zoom(on) {
    $('pan').classList.toggle('zoomed',on);
    $('zoom').textContent=on?'Fit to screen':'Zoom in';
    $('zoom').setAttribute('aria-pressed',on);
    $('pan').scrollLeft=on ? Math.min(470,($('pan').scrollWidth-$('pan').clientWidth)/2) : 0;
    $('pan').scrollTop=0;
  }
  $('zoom').onclick=()=>zoom(!$('pan').classList.contains('zoomed'));
  $('capture').onclick=$('zoom').onclick;
  $('screenshot').onclick=e=>{if(e.target===$('screenshot'))$('screenshot').close()};
  const num=n=>String(n).padStart(2,'0');
  const tags=(el,index)=>Array.from(el.children).forEach((b,i)=>b.setAttribute('aria-pressed',i===index));
  demos.forEach(([name,desc,opts,path],i)=>{
    const button=document.createElement('button');
    button.innerHTML='<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+path+'"/></svg>'+name+'<span aria-hidden="true" class="num">'+num(i+1)+'</span>';
    button.onclick=()=>show(i);
    $('toolList').append(button);
  });
  function show(i) {
    current=(i+demos.length)%demos.length;
    const [name,desc,opts]=demos[current];
    $('mode').hidden=!overlays[current];
    $('count').textContent=num(current+1)+' / 07';
    $('toolName').textContent=name;
    $('description').textContent=desc;
    tags($('toolList'),current);
    const bar=$('toolList'), active=bar.children[current];
    if(bar.scrollWidth>bar.clientWidth)bar.scrollTo({left:active.offsetLeft-bar.offsetLeft-8,behavior:paused?'instant':'smooth'});
    $('choices').replaceChildren();
    opts.forEach((text,j)=>{
      const button=document.createElement('button');
      button.textContent=text;
      button.onclick=()=>choose(j);
      $('choices').append(button);
    });
    choose(0, current===1 || current===2);
  }
  function display(img,src) {
    if(img.getAttribute('src')===src && img.naturalWidth) return;
    img.style.visibility='hidden';
    img.onload=()=>{
      img.onload=null;
      img.style.visibility='';
      reveal(img);
    };
    img.src=src;
  }
  function reveal(el) {
    if(!paused) el.animate([{opacity:0.45,transform:'translateY(4px)'},{opacity:1,transform:'none'}],{duration:230,easing:'ease-out'});
  }
  Array.from($('mode').children).forEach((button,i)=>button.onclick=()=>choose(option,i===1));
  function choose(j,overGame=!$('scene').hidden) {
    option=j;
    start=time;
    tags($('choices'),j);
    tags($('mode'),overGame?1:0);
    const [name,,opts]=demos[current];
    $('screen').className='screen tool'+current+' variant'+j;
    $('screen').setAttribute('aria-label',name+', '+opts[j]+(overGame?' over an illustrated landscape':' in sTools'));
    $('scene').hidden=!overGame;
    $('appView').hidden=overGame;
    if(overGame) {
      display($('overlay'),asset(overlays[current]+'-'+(current===1?durations[j]:j)));
      drawSample();
    } else {
      display($('appView'),appPage());
    }
  }
  function drawSample() {
    ctx.imageSmoothingEnabled=false;
    const x=310+Math.round(Math.sin(time*.35)*60);
    ctx.drawImage($('valley'),x,100,345,202,0,0,720,420);
    if(current===1){
      const length=durations[option];
      const left=Math.max(0,length-Math.floor(time-start)%(length+2));
      const src=asset('clock-'+left);
      if($('overlay').getAttribute('src')!==src){
        $('overlay').src=src;
        if(!paused) nextFrame.src=asset('clock-'+(left?left-1:length));
      }
    }
  }
  $('prev').onclick=()=>show(current-1);
  $('next').onclick=()=>show(current+1);
  let game=true,global=false;
  for(const id of ['front','keyscope']){
    Array.from($(id).children).forEach((b,i)=>b.onclick=()=>{
      tags($(id),i);
      if(id==='front')game=i===0;else global=i===1;
      if(id==='keyscope'){
        display($('shortcut'),asset('shortcut-'+(global?'everywhere':'minecraftOnly')));
        $('shortcut').alt='The sTools hotkey editor with ⌘2 set to Start Timer '+(global?'everywhere.':'in Minecraft only.');
      }
      $('result').textContent=game||global?'⌘2 starts the countdown.':'⌘2 switches the browser to tab 2.';
      reveal($('result'));
    });
  }
  pause(reduce.matches);
  show(0);
})();
