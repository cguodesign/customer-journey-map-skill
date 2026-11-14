/* Examples page opener: the meeting-room journey as a classic stage × experience map.
   Switch versions, search by keyword, click any cell for its raw record and provenance,
   and follow the change log back to the steps it touched. Values come from room-data.js. */
(()=>{
 const root=document.querySelector('[data-room-map]');const data=window.ROOM_DATA;if(!root||!data)return;
 const $=s=>root.querySelector(s),$$=s=>[...root.querySelectorAll(s)];
 const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const en=()=>window.JourneyDocs?.language==='en',tr=s=>window.JourneyDocs?.translate?.(s)||s;
 // Rows of the map: label, the field names shown in that row (first recorded one wins).
 const rows=[['行为',['description']],['想法',['thinking']],['触点',['touchpoint','channel','place']],['情绪',['emotion']],['等待',['waitTime','duration']],['痛点',['painPoint']],['依据',['metric','momentOfTruth']]];
 const changed=new Set(data.log.filter(l=>/replace-step|insert-step/.test(l.op)).map(l=>l.target));
 let version='before',selected={step:null,field:null},query='',touched=false,flash=false;
 // Until the first click, one cell pulses as a starting point.
 const coach={step:'find-room',field:'thinking'};
 const steps=()=>data[version];
 const pick=(s,keys)=>keys.find(k=>s.fields[k]!==undefined&&s.fields[k]!=='');
 const matches=text=>query&&(String(text).toLowerCase().includes(query)||tr(String(text)).toLowerCase().includes(query));
 const stepMatches=s=>matches(s.title)||Object.values(s.fields).some(matches)||Object.values(s.provenance).some(matches);
 function emotionRow(list){
  const n=list.length,y=v=>48-Number(v)*15;
  const pts=list.map((s,i)=>[(i+.5)*100/n,s.fields.emotionValence===undefined?null:y(s.fields.emotionValence)]);
  const line=pts.filter(p=>p[1]!==null).map(p=>p.join(',')).join(' ');
  return `<td class="room-emotion" colspan="${n}"><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true"><line x1="0" x2="100" y1="50" y2="50" class="cjm-emotion-grid" vector-effect="non-scaling-stroke"/><polyline points="${line}" class="cjm-emotion-line" vector-effect="non-scaling-stroke"/></svg>`+
   list.map((s,i)=>{const v=s.fields.emotionValence;return `<button type="button" class="room-dot${cls(s,'emotion')}" style="left:${pts[i][0]}%;top:${pts[i][1]??50}%" data-step="${esc(s.id)}" data-field="emotion" aria-label="${esc(s.title)}"><i></i><b>${esc(v>0?'+'+v:v)}</b><span>${esc(s.fields.emotion||'')}</span></button>`}).join('')+'</td>';
 }
 function cls(s,field){return (selected.step===s.id&&selected.field===field?' selected':'')+(!touched&&version==='before'&&coach.step===s.id&&coach.field===field?' room-coach':'')+(query?(matches(s.fields[field]??'')||(field==='emotion'&&matches(s.fields.emotion??''))?' hit':' dim'):'')}
 function renderMatrix(){
  const list=steps(),n=list.length,stages=[];
  list.forEach(s=>{const last=stages.at(-1);if(last&&last.id===s.stage.id)last.span++;else stages.push({...s.stage,span:1})});
  let h=`<colgroup><col class="cjm-axis-col">${list.map(()=>'<col>').join('')}</colgroup><thead><tr><th class="cjm-axis">阶段</th>${stages.map((g,i)=>`<th colspan="${g.span}" class="room-stage"><small>${String(i+1).padStart(2,'0')}</small><span>${esc(g.title)}</span></th>`).join('')}</tr>`;
  h+=`<tr><th class="cjm-axis">步骤</th>${list.map((s,i)=>`<th class="room-head${selected.step===s.id?' selected':''}${flash&&changed.has(s.id)?' room-flash':''}${query?(stepMatches(s)?' hit':' dim'):''}"><button type="button" data-step="${esc(s.id)}" data-field=""><small>${String(i+1).padStart(2,'0')}</small><strong>${esc(s.title)}</strong>${version==='after'&&changed.has(s.id)?'<em class="room-tag">已修改</em>':''}</button></th>`).join('')}</tr></thead><tbody>`;
  rows.forEach(([label,keys])=>{
   h+=`<tr class="room-row-${keys[0]}"><th class="cjm-axis" scope="row">${esc(label)}</th>`;
   if(keys[0]==='emotion'){h+=emotionRow(list)+'</tr>';return}
   list.forEach(s=>{const k=pick(s,keys);if(!k){h+=`<td class="${query?'dim':''}"><span class="cjm-empty">未记录</span></td>`;return}
    const prov=s.provenance[k];
    h+=`<td><button type="button" class="cjm-source room-cell${cls(s,k)}" data-step="${esc(s.id)}" data-field="${esc(k)}"><span>${esc(s.fields[k])}</span>${!touched&&version==='before'&&coach.step===s.id&&coach.field===k?'<em class="room-coach-tag">点这里</em>':''}${prov?`<small class="room-prov"><i aria-hidden="true">◆</i><span>${esc(prov)}</span></small>`:''}</button></td>`});
   h+='</tr>'});
  $('[data-room-matrix]').innerHTML=h+'</tbody>';
 }
 function renderRecord(){
  const s=steps().find(x=>x.id===selected.step);
  if(!s){$('[data-room-record]').innerHTML='<div class="room-panel-head"><span>原始记录</span></div><p class="room-empty"><span aria-hidden="true">↑</span>点地图里任意一格，这里显示它在文件里的原始记录和来源。</p>';return}
  let h=`<div class="room-panel-head"><span>原始记录</span><code>### Step: ${esc(s.id)}</code></div><div class="room-lines">`;
  Object.entries(s.fields).forEach(([k,v])=>{
   const on=selected.field===k?' selected':'',hit=matches(v)?' hit':'';
   h+=`<div class="room-line${on}${hit}"><code>- ${esc(k)}:</code><span>${esc(v)}</span></div>`;
   if(s.provenance[k])h+=`<div class="room-line room-line-prov${on}"><code>  - _provenance:</code><span>${esc(s.provenance[k])}</span></div>`;
  });
  $('[data-room-record]').innerHTML=h+'</div>';
 }
 function renderLog(){
  const titles=Object.fromEntries([...data.before,...data.after].map(s=>[s.id,s.title]));
  $('[data-room-log]').innerHTML=`<div class="room-panel-head"><span>变更记录</span><code>meeting-room.log</code></div><p class="room-panel-hint">点步骤名，跳到地图上的那一列。</p><ol>`+data.log.map(l=>{
   return `<li class="${matches(l.note)?'hit':''}"><code class="room-op">${esc(l.op)}</code>${titles[l.target]?`<button type="button" data-log-step="${esc(l.target)}">${esc(titles[l.target])}</button>`:`<code>${esc(l.target)}</code>`}<span>${esc(l.note)}</span></li>`}).join('')+'</ol>';
 }
 function renderCount(){
  const el=$('[data-room-count]');if(!query){el.textContent='';return}
  const n=steps().filter(stepMatches).length;
  el.textContent=en()?`${n} of ${steps().length} steps match`:`${n} / ${steps().length} 个步骤匹配`;
 }
 function render(){$$('[data-room-version]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.roomVersion===version)));renderMatrix();renderRecord();renderLog();renderCount()}
 root.addEventListener('click',e=>{
  const v=e.target.closest('[data-room-version]');if(v){const next=v.dataset.roomVersion;flash=next==='after'&&version!=='after';version=next;render();flash=false;return}
  const c=e.target.closest('[data-step]');if(c){touched=true;selected={step:c.dataset.step,field:c.dataset.field};render();return}
  const l=e.target.closest('[data-log-step]');if(l){touched=true;const id=l.dataset.logStep;if(!steps().some(s=>s.id===id))version=version==='after'?'before':'after';selected={step:id,field:''};render();$('[data-room-matrix]').closest('.cjm-scroll').scrollIntoView({block:'nearest',behavior:'smooth'})}
 });
 $('[data-room-search]').addEventListener('input',e=>{query=e.target.value.trim().toLowerCase();render()});
 document.addEventListener('journey:language',renderCount);
 render();
})();
