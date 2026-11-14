/* Language menu in the site's own style. The native <select> stays in the page as the
   single source of truth (other scripts read .value and listen for "change"); this script
   hides it and draws a button + listbox that drive it. Works on the site and in the story. */
(()=>{
 document.querySelectorAll('.lang-select select').forEach(select=>{
  const host=select.closest('.lang-select');host.classList.add('lang-menu-ready');
  const button=document.createElement('button');button.type='button';button.className='lang-menu-button';
  button.setAttribute('aria-haspopup','listbox');button.setAttribute('aria-expanded','false');button.setAttribute('aria-label',select.getAttribute('aria-label')||'Language');
  const list=document.createElement('ul');list.className='lang-menu';list.setAttribute('role','listbox');list.hidden=true;
  const id='lang-menu-'+Math.random().toString(36).slice(2,8);list.id=id;button.setAttribute('aria-controls',id);
  const items=[...select.options].map(o=>{const li=document.createElement('li');li.setAttribute('role','option');li.dataset.value=o.value;li.textContent=o.textContent;li.tabIndex=-1;li.lang=o.value==='zh'?'zh-CN':o.value;list.append(li);return li});
  select.tabIndex=-1;select.setAttribute('aria-hidden','true');
  host.append(button,list);
  function sync(){const o=select.options[select.selectedIndex];button.textContent=o?o.textContent:'';items.forEach(li=>li.setAttribute('aria-selected',String(li.dataset.value===select.value)))}
  // Scripts set select.value directly (no event): wrap the setter so the menu follows.
  const proto=Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value');
  Object.defineProperty(select,'value',{get(){return proto.get.call(select)},set(v){proto.set.call(select,v);sync()},configurable:true});
  select.addEventListener('change',sync);
  function open(focusIndex){list.hidden=false;button.setAttribute('aria-expanded','true');host.classList.add('open');(items[focusIndex??Math.max(0,select.selectedIndex)]||items[0]).focus()}
  function close(refocus){if(list.hidden)return;list.hidden=true;button.setAttribute('aria-expanded','false');host.classList.remove('open');if(refocus)button.focus()}
  function choose(li){if(li.dataset.value!==select.value){proto.set.call(select,li.dataset.value);select.dispatchEvent(new Event('change',{bubbles:true}))}sync();close(true)}
  button.addEventListener('click',()=>list.hidden?open():close(true));
  button.addEventListener('keydown',e=>{if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();open()}});
  list.addEventListener('click',e=>{const li=e.target.closest('li');if(li)choose(li)});
  list.addEventListener('keydown',e=>{const i=items.indexOf(document.activeElement);
   if(e.key==='ArrowDown'){e.preventDefault();items[(i+1)%items.length].focus()}
   else if(e.key==='ArrowUp'){e.preventDefault();items[(i-1+items.length)%items.length].focus()}
   else if(e.key==='Home'){e.preventDefault();items[0].focus()}else if(e.key==='End'){e.preventDefault();items.at(-1).focus()}
   else if(e.key==='Enter'||e.key===' '){e.preventDefault();if(i>=0)choose(items[i])}
   else if(e.key==='Escape'){e.preventDefault();e.stopPropagation();close(true)}
   else if(e.key==='Tab')close(false)});
  document.addEventListener('pointerdown',e=>{if(!host.contains(e.target))close(false)});
  sync();
 });
})();
