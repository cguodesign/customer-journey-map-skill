/* Scroll-driven reading guide: text marked [data-fill] fills in word by word as it crosses
   the viewport. Lines inside one [data-fill-group] take turns: the group's scroll progress
   is split between them, so one sentence finishes before the next begins.
   The real text stays in place (transparent, still selectable and read by screen readers);
   an aria-hidden copy split into words sits exactly on top of it, so the wrapping is
   identical. The copy is rebuilt when the site language changes. */
(()=>{
 const items=[...document.querySelectorAll('[data-fill]')];if(!items.length)return;
 if(matchMedia('(prefers-reduced-motion: reduce)').matches)return;
 const lang=()=>document.documentElement.lang||'zh-CN';
 function words(text){
  if(window.Intl?.Segmenter)return [...new Intl.Segmenter(lang(),{granularity:'word'}).segment(text)].map(s=>s.segment);
  return text.split(/(\s+)/);
 }
 function build(el){
  el.querySelector(':scope>.fill-copy')?.remove();
  const text=el.textContent;const copy=document.createElement('span');copy.className='fill-copy';copy.setAttribute('aria-hidden','true');
  for(const w of words(text)){const s=document.createElement('span');s.textContent=w;if(/\S/.test(w))s.className='fill-word';copy.append(s)}
  el.append(copy);el.classList.add('fill-ready');el._fill=[...copy.querySelectorAll('.fill-word')];el._lit=-1;
 }
 // Each entry: the element whose position drives progress, and the lines it fills in order.
 const groups=[];const seen=new Set();
 for(const el of items){
  const g=el.closest('[data-fill-group]');
  if(g){if(!seen.has(g)){seen.add(g);groups.push({box:g,lines:items.filter(i=>g.contains(i))})}}
  else groups.push({box:el,lines:[el]});
 }
 const clamp=v=>Math.min(1,Math.max(0,v));
 function paint(el,p){
  const n=el._fill.length,lit=Math.round(p*n);if(lit===el._lit)return;el._lit=lit;
  el._fill.forEach((w,i)=>{w.classList.toggle('lit',i<lit);w.classList.toggle('edge',i<lit&&i>=lit-2&&lit<n)});
 }
 function update(){
  const vh=innerHeight;
  for(const {box,lines} of groups){
   const r=box.getBoundingClientRect();
   // Starts when the block's top reaches the lower part of the screen; done when its bottom
   // passes the middle. A single line uses a shorter window of its own.
   const p=lines.length>1?clamp((vh*.8-r.top)/(r.height+vh*.25)):clamp((vh*.88-r.top)/(vh*.42));
   lines.forEach((el,i)=>paint(el,clamp(p*lines.length-i)));
  }
 }
 let raf=0;const schedule=()=>{if(!raf)raf=requestAnimationFrame(()=>{raf=0;update()})};
 function rebuild(){items.forEach(build);update()}
 rebuild();
 addEventListener('scroll',schedule,{passive:true});addEventListener('resize',schedule);
 document.addEventListener('journey:language',rebuild);
})();
