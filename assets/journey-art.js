/* Shared illustration, sampled from the four-step meeting-room example.
   A recognisable journey matrix replaces the unrelated ring / doorway motifs.
   draw() takes an optional `demo` state (see heroDemo) so the homepage can type cells,
   rewrite them and move the emotion curve; the story and finale draw it as is. */
(()=>{
 function model({people=true}={}){
  let seed=617;const rnd=()=>((seed=seed*16807%2147483647)-1)/2147483646,points=[],labels=[];
  const dot=(x,y,b=.6,z=0,tag)=>points.push([x,y,z,b,tag]);
  function line(x,y,xx,yy,b=.5){const n=Math.ceil(Math.hypot(xx-x,yy-y)*220);for(let i=0;i<=n;i++){const u=i/n;dot(x+(xx-x)*u+(rnd()-.5)*.006,y+(yy-y)*u+(rnd()-.5)*.006,b*(.6+rnd()*.4))}}
  const left=-1.28,right=1.48,top=.82,bottom=-.66,cw=(right-left)/4;
  [top,.49,.02,-.4,bottom].forEach(y=>line(left,y,right,y,.42));
  for(let j=0;j<=4;j++)line(left+j*cw,top,left+j*cw,bottom,.3);
  const xs=Array.from({length:4},(_,i)=>left+cw*(i+.5)),values=[0,1,1,0],ys=values.map(v=>-.2+v*.08);
  // Curve and dots are tagged so a demo can move them to other emotion values.
  for(let j=0;j<3;j++){const n=Math.ceil(Math.hypot(xs[j+1]-xs[j],ys[j+1]-ys[j])*220);for(let i=0;i<=n;i++){const u=i/n,ox=(rnd()-.5)*.006,oy=(rnd()-.5)*.006;dot(xs[j]+(xs[j+1]-xs[j])*u+ox,ys[j]+(ys[j+1]-ys[j])*u+oy,.6+rnd()*.4,0,{seg:j,u,ox,oy})}}
  xs.forEach((x,j)=>{for(let i=0;i<100;i++){let a=rnd()*6.283,r=Math.sqrt(rnd())*.025,ox=Math.cos(a)*r,oy=Math.sin(a)*r;dot(x+ox,ys[j]+oy,1,0,{dot:j,ox,oy})} });
  const rows=[['想聊一下','推门即用','一起讨论','散会'],['需要一面白板','空房，直接进入','白板讨论 20 分钟','提前结束'],['门禁 / 日历','走廊观察','讨论记录','门口传感器']];
  const english=[['Need to talk','Walk in','Discuss','Leave'],['Need a whiteboard','Enter an empty room','20 min at the board','Finish early'],['Badge / calendar','Hallway observation','Meeting notes','Door sensor']];
  // The third step has no source annotation in the example; keep that gap visible.
  rows[2][2]='依据待补充';english[2][2]='Source not recorded';
  // fit: widest a label may draw, in model units (one cell, with a margin)
  [.66,.26,-.54].forEach((y,k)=>xs.forEach((x,j)=>labels.push({x,y,t:rows[k][j],en:english[k][j],small:k>0,fit:cw*.9})));
  labels.push({x:-1.54,y:.66,t:'阶段',en:'Stage'},{x:-1.54,y:.26,t:'行为',en:'Action'},{x:-1.54,y:-.19,t:'感受',en:'Emotion'},{x:-1.54,y:-.54,t:'依据',en:'Source'});
  xs.forEach((x,j)=>labels.push({x,y:ys[j]+.08,t:values[j]>0?'+'+values[j]:'0',en:values[j]>0?'+'+values[j]:'0',small:true,value:j}));
  // Two people remain below their map; the visual begins with human experience.
  if(people)for(const x of [-.5,-.18]){
   for(let i=0;i<160;i++){const a=rnd()*6.283;dot(x+Math.cos(a)*.042,-.85+Math.sin(a)*.05,.8)}
   for(let i=0;i<450;i++){const u=rnd(),side=rnd()>.5?1:-1;dot(x+side*(u<.5?.05:.025)+(rnd()-.5)*.025,-.92-u*.32,.6+rnd()*.4)}
   line(x-.05,-.95,x-.1,-1.1,.6);line(x+.05,-.95,x+.1,-1.1,.6);
  }
  if(people)labels.push({x:.75,y:-1.05,t:'从人的经历，到共同的理解',en:'From experience to shared understanding',small:true,fit:1.4});
  return{points,labels,xs,left,right,top,bottom,cw,values};
 }
 const fmt=v=>{const r=Math.round(v);return r>0?'+'+r:String(r)};
 function draw(ctx,w,h,t,{finale=false,still=false,en=false,people=true,flat=false,demo=null}={}){
  const m=people?data:(bare||(bare=model({people:false}))),mobile=w<760,cx=w*(mobile?.53:.76),cy=h*(mobile?(finale?.72:.77):.49),scale=mobile?w*.27:Math.min(w*.135,h*.31),assemble=still?1:Math.min(1,t/2.2),ease=1-Math.pow(1-assemble,4);
  const project=(x,y)=>[cx+(x+(flat?0:y*.08))*scale,cy-y*scale];
  draw.box={right:cx+m.right*scale,top:cy-m.top*scale,bottom:cy-m.bottom*scale,caption:cy-(m.bottom-.2)*scale};
  const ink=getComputedStyle(ctx.canvas).color||'#e7e8e2';
  ctx.clearRect(0,0,w,h);ctx.fillStyle=ink;ctx.strokeStyle=ink;
  const vals=demo?.values||m.values,ys=vals.map(v=>-.2+v*.08);
  for(let i=0;i<m.points.length;i++){
   let [x,y,z,b,tag]=m.points[i];
   if(tag&&demo){if(tag.seg!==undefined){const j=tag.seg;x=m.xs[j]+(m.xs[j+1]-m.xs[j])*tag.u+tag.ox;y=ys[j]+(ys[j+1]-ys[j])*tag.u+tag.oy}else{x=m.xs[tag.dot]+tag.ox;y=ys[tag.dot]+tag.oy}}
   const a=i*2.399,spread=(1-ease)*(1+(i%23)/23),drift=still?0:ease*.007,p=project(x+Math.cos(a)*spread+Math.sin(t*.9+i*1.7)*drift,y+Math.sin(a)*spread+Math.cos(t*.7+i*2.3)*drift);
   const highlight=still?0:Math.pow(Math.max(0,Math.cos(x*2.4-t*.8)),12)*.25;
   ctx.globalAlpha=Math.min(1,b+highlight);const s=i%19===0?1.6:1;ctx.fillRect(p[0],p[1],s,s);
  }
  // Incoming notes retain a trace of their origin as they join the matrix.
  for(let i=0;i<110;i++){const phase=still?i/110:(i/110+t*.055)%1,x=-2.3+phase*1.05,y=Math.sin(i*7.1)*.7;const p=project(x,y);ctx.globalAlpha=Math.sin(phase*Math.PI)*.3;ctx.fillRect(p[0],p[1],1,1)}
  // The column being edited gets an outline.
  if(demo?.hl?.a>0){const c=demo.hl.col,[x0,y0]=project(m.left+c*m.cw,m.top),[x1,y1]=project(m.left+(c+1)*m.cw,m.bottom);ctx.globalAlpha=demo.hl.a;ctx.lineWidth=1.5;ctx.setLineDash([]);ctx.strokeRect(x0+3,y0+3,x1-x0-6,y1-y0-6)}
  ctx.textAlign='center';ctx.textBaseline='middle';
  const labelOpacity=Math.max(0,(ease-.75)*4)*(demo?.labels??1);
  m.labels.forEach((l,i)=>{
   let text=en?l.en:l.t,y=l.y,alpha=l.small?.72:.95;
   if(l.value!==undefined&&demo){text=fmt(vals[l.value]);y=ys[l.value]+.08;const va=demo.valueAlpha;alpha*=Array.isArray(va)?va[l.value]:(va??1)}
   const o=demo?.cells?.[i];
   if(o){text=en?o.en:o.t;const chars=[...text],n=Math.round(chars.length*o.reveal);text=chars.slice(0,n).join('')+(o.reveal>0&&o.reveal<1?'▍':'');alpha*=o.alpha??1}
   if(!text)return;
   const p=project(l.x,y);ctx.globalAlpha=labelOpacity*Math.min(1,alpha);let size=mobile?(l.small?8:10):(l.small?11:13);ctx.font=size+'px "Noto Sans SC",sans-serif';
   // English runs longer than the Chinese the grid was drawn for: shrink to fit the cell.
   if(l.fit)while(size>6&&ctx.measureText(text).width>l.fit*scale){size-=.5;ctx.font=size+'px "Noto Sans SC",sans-serif'}
   ctx.fillText(text,p[0],p[1])});
  // One caption at a time under the map: which capability is being shown.
  if(demo?.caption?.a>0){const p=project((m.left+m.right)/2,m.bottom-.2);ctx.globalAlpha=demo.caption.a;ctx.font=(mobile?10:13)+'px "Noto Sans SC",sans-serif';ctx.fillText(en?demo.caption.en:demo.caption.t,p[0],p[1])}
  ctx.globalAlpha=1;
 }
 /* Homepage loop: build the map cell by cell, rewrite one step after a requirement change,
    then add its source and leave the missing one flagged. One caption at a time. */
 const BEFORE={1:{t:'提前预订',en:'Book ahead'},5:{t:'订房，等 15 分钟',en:'Book, wait 15 min'},9:{t:'依据待补充',en:'Source not recorded'}};
 const AFTER={1:{t:'推门即用',en:'Walk in'},5:{t:'空房，直接进入',en:'Enter an empty room'},9:{t:'◆ 走廊观察 · 23 次',en:'◆ Hallway · 23 sightings'}};
 const CAPTIONS=[{t:'01  建立 · 从一段对话，一格一格写出地图',en:'01  Build · a conversation becomes a map, cell by cell'},{t:'02  更新 · 需求变了，只改受影响的格子',en:'02  Update · the requirement changes, only the affected cells change'},{t:'03  来源 · 每个判断标出处，缺的也看得见',en:'03  Provenance · every judgment shows its source; gaps stay visible'}];
 const PERIOD=19,ramp=(s,a,b)=>Math.min(1,Math.max(0,(s-a)/(b-a))),smooth=x=>x*x*(3-2*x);
 function heroDemo(t){
  // Nothing runs until the particles have assembled.
  const s=t<2.4?0:(t-2.4)%PERIOD,base=bare||(bare=model({people:false}));
  const cells={};const labels=base.labels;
  // Build: twelve cells typed in reading order.
  const colStart=j=>.3+j*1.35;
  for(let j=0;j<4;j++)[j,4+j,8+j].forEach((i,k)=>{const b=colStart(j)+[0,.42,.9][k],src=BEFORE[i]||{t:labels[i].t,en:labels[i].en};cells[i]={...src,reveal:ramp(s,b,b+.38)}});
  // Update: rewrite the second step's stage and action.
  const swap=(i,del,typ)=>{if(s>=del[0]){const d=ramp(s,del[0],del[1]);cells[i]=d<1?{...BEFORE[i],reveal:1-d}:{...AFTER[i],reveal:ramp(s,typ[0],typ[1])}}};
  swap(1,[7.0,7.5],[7.5,8.2]);swap(5,[8.3,8.8],[8.8,9.7]);
  // Provenance: the second step gains a source; the third stays flagged.
  swap(9,[12.8,13.3],[13.3,14.3]);
  if(s>14.5&&s<17.2)cells[10]={t:labels[10].t,en:labels[10].en,reveal:1,alpha:.55+.45*Math.abs(Math.sin((s-14.5)*3.2))};
  const before=[0,-2,1,0],after=[0,1,1,0],fix=smooth(ramp(s,9.8,10.9));
  // Each step's feeling settles right after its action is written.
  const grow=before.map((_,j)=>smooth(ramp(s,colStart(j)+.8,colStart(j)+1.15))),values=before.map((v,j)=>v*grow[j]+(after[j]-v)*fix);
  const fade=1-ramp(s,17.6,18.6);
  const hl={col:1,a:Math.min(ramp(s,6.6,7),1-ramp(s,11.8,12.3))*.8};
  const which=s<6.5?0:s<12.5?1:2,edges=[[0,6.5],[6.5,12.5],[12.5,17.6]][which],ca=Math.min(ramp(s,edges[0],edges[0]+.4),1-ramp(s,edges[1]-.4,edges[1]));
  return{cells,values,valueAlpha:grow,hl,labels:fade,caption:{...CAPTIONS[which],a:ca*fade}};
 }
 const data=model();let bare=null;window.JourneyArt={model,draw,heroDemo};
})();
