'use strict';
const $ = id => document.getElementById(id);
let config, busy = false, generation = 0;
const examples = {
  'road.jpg': { region: 'us', auto: true, box: [.31562,.48594,.68333,.57656], text: '路上的 PED XING 是在提醒开车的人留意过马路的行人。' },
  'menu.jpg': { region: 'jp', auto: true, box: [.38125,.475,.61875,.58594], text: '在日本一些居酒屋，先端来的这份小菜叫お通し，有时算在座位费里。' },
  'grill.jpg': { region: 'au', auto: false, box: [.2625,.48594,.73646,.59844], text: '这里的 Barbie 说的是用烤架做饭的烧烤聚会。' },
  'plate.jpg': { region: 'au', auto: false, box: [.26771,.49219,.73125,.56563], text: '在澳大利亚的一些聚会里，Bring a plate 的意思是带一份食物来和大家分享。' }
};
function show(bubbles) {
  $('layer').replaceChildren();
  for (const bubble of bubbles) {
    const [x1,y1,x2,y2] = bubble.bbox;
    const x = (x1+x2)*50, y = (y1+y2)*50;
    const button = document.createElement('button');
    button.className = 'bubble'; button.textContent = '💡'; button.setAttribute('aria-label','探索这处文化线索');
    button.style.left = `${x}%`; button.style.top = `${y}%`;
    button.onclick = () => {
      const previous = $('layer').querySelector('.card');
      if (previous) { const same = previous.dataset.bubble === String(x); previous.remove(); if (same) return; }
      const card = document.createElement('div'); card.className='card'; card.textContent=bubble.displaySentence;
      card.dataset.bubble=String(x); card.style.left=`clamp(8px, calc(${x}% - 140px), calc(100% - min(280px, 85%) - 8px))`;
      card.style.top=`calc(${y}% + 28px)`; $('layer').append(card);
      if (card.getBoundingClientRect().bottom > $('stage').getBoundingClientRect().bottom) {
        card.style.top='auto'; card.style.bottom=`calc(${100-y}% + 28px)`;
      }
    };
    $('layer').append(button);
  }
}
function preview() {
  generation++; $('photo').src=`/samples/${$('sample').value}`; $('trace').textContent='';
  const e=examples[$('sample').value], region=$('region').value;
  const valid=e && (region===e.region || (region==='auto' && e.auto));
  show(valid ? [{bbox:e.box,displaySentence:e.text}] : []);
  $('status').textContent='交互示例 · 预设文案与位置 · 未调用 AI'+(valid?' · 点击灯泡展开':' · 此示例没有匹配线索');
}
function update() { $('live').disabled=busy || !config?.live || !$('consent').checked || !$('token').value.trim(); }
async function live() {
  if (busy) return;
  const turn=++generation, filename=$('sample').value, region=$('region').value;
  busy=true; update(); show([]); $('trace').textContent=''; $('status').textContent='华为云正在分析当前合成图片…';
  try {
    const photo=await fetch(`/samples/${filename}`), blob=await photo.blob();
    const jpeg=await new Promise((resolve,reject)=>{ const r=new FileReader(); r.onload=()=>resolve(r.result.split(',')[1]); r.onerror=reject; r.readAsDataURL(blob); });
    const response=await fetch('/v1/analyze',{method:'POST',headers:{'Content-Type':'application/json','Authorization':`Bearer ${$('token').value.trim()}`},body:JSON.stringify({jpeg,context:region,consentVersion:config.consentVersion})});
    const data=await response.json(); if (!response.ok) throw new Error(data.status || `HTTP ${response.status}`);
    if (turn!==generation) return;
    show(data.bubbles); $('status').textContent=data.status==='ok'?'真实模型结果 · 点击灯泡展开':'真实模型结果 · 没有足够可靠的线索';
    $('trace').textContent=`模型：${data.model}；请求号：${data.requestId}`;
  } catch(error) { if(turn===generation) $('status').textContent=`本次未完成真实分析：${error.message}`; }
  finally { busy=false; $('consent').checked=false; update(); }
}
$('preview').onclick=preview; $('sample').onchange=preview; $('region').onchange=preview;
$('live').onclick=live; $('consent').onchange=update; $('token').oninput=update;
fetch('/config').then(r=>r.json()).then(value=>{config=value; preview(); update();}).catch(()=>{$('status').textContent='演示服务不可用。';});
