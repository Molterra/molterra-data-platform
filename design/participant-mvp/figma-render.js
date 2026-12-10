/* Run after screen-kit.js in a Figma Design Plugin API context. */
async function renderMolterraFrames(page, keys, startX = 0, startY = 0) {
  const K=MolterraKit;
  const colors={};
  function paint(hex) {
    if(!colors[hex]) {
      const n=parseInt(hex.slice(1),16);
      colors[hex]={type:'SOLID',color:{r:((n>>16)&255)/255,g:((n>>8)&255)/255,b:(n&255)/255}};
    }
    return [colors[hex]];
  }
  const font=w=>({family:'Inter',style:w>=600?'Semi Bold':w>=500?'Medium':'Regular'});
  for(const w of [400,500,600])await figma.loadFontAsync(font(w));
  const frames={},taps=[];
  const variants={};
  function variant(id,base,label,overrides) {
    variants[id]={base,label,state:Object.assign(K.previewState(base),overrides)};
  }
  variant('choose','review','Review / choose a category',{category:''});
  for(const cat of K.categories.slice(1)){
    variant('review'+cat,'review','Review / '+cat,{category:cat});
    variant('receipt'+cat,'receipt','Receipt / '+cat,{category:cat});
    variant('history'+cat,'history','History / '+cat,{category:cat});
  }
  variant('declined','receipt','Receipt / declined',{category:'',decision:'declined'});
  variant('historyDeclined','history','History / declined',{category:'',decision:'declined'});
  variant('historyEmpty','history','History / no contributions',{category:'',decision:'pending'});
  variant('historyLinked','history','History / linkage enabled',{historyLink:true,decision:'pending',category:''});
  variant('reminderResult','reminders','Shortcuts / reminder result',{manualRan:true});
  variant('deniedReminders','reminders','Shortcuts / merchant alerts off',{permission:false});
  variant('linkageOn','linkage','Study linkage / enabled',{historyLink:true});
  variant('privacyUnlinked','privacy','Privacy / disconnected',{linked:false});
  variant('historyRemoved','history','History / removed',{category:'',removed:true,decision:'accepted'});
  variant('receiptRemoved','receipt','Receipt / removed',{category:'',removed:true,decision:'accepted'});
  const nextState={historyLink:true,offerIssued:true,priorReceipt:true,offerLinked:true};
  variant('offline','exception','Offer unavailable / offline',{expired:false,online:false});
  variant('nextInbox','inbox','Second offer / inbox',nextState);
  variant('nextChoose','review','Second offer / choose a category',{...nextState,category:''});
  variant('nextPending','history','Second offer / history before decision',{...nextState,decision:'pending',category:''});
  variant('nextDecline','receipt','Second offer / declined',{...nextState,decision:'declined',category:''});
  variant('nextHistoryDecline','history','Second offer / history after decline',{...nextState,decision:'declined',category:''});
  for(const cat of K.categories){
    const first={category:cat,decision:'accepted'};
    variant('linkAfter'+cat,'linkage','Study permission after '+cat,first);
    variant('linkEnabled'+cat,'linkage','Study permission on after '+cat,{...first,historyLink:true});
    variant('historyEnabled'+cat,'history','History / '+cat+' outside linkage',{...first,historyLink:true});
    variant('nextReview'+cat,'review','Second offer / '+cat,{...nextState,category:cat});
    const grant={...nextState,...first,linkedAtAcceptance:true};
    variant('nextReceipt'+cat,'receipt','Linked receipt / '+cat,grant);
    variant('nextHistory'+cat,'history','Linked history / '+cat,grant);
    variant('nextGranted'+cat,'linkage','Linked permission / '+cat,grant);
    const revoked={...grant,linkWithdrawn:true,historyLink:false};
    variant('nextHistoryRevoked'+cat,'history','Permission withdrawn / '+cat,revoked);
    variant('nextReceiptRevoked'+cat,'receipt','Receipt after withdrawal / '+cat,revoked);
  }
  const sceneKeys=K.order.concat(Object.keys(variants));
  const refresh=keys==='consent-refresh';
  if(refresh)keys=sceneKeys.filter(k=>['history','receipt','linkage'].includes(variants[k]?.base||k)||k==='offline'||k.startsWith('next'));
  else if(K.order.every(k=>keys.includes(k)))keys=sceneKeys;
  const sceneName=k=>variants[k]?variants[k].label:K.names[k];
  const catPage=(base,cat)=>cat==='Groceries'?base:base+cat;
  function route(key,o,s){
    const a=o.act;
    if(a.startsWith('category:'))return s.offerLinked?'nextReview'+a.slice(9):catPage('review',a.slice(9));
    if(a==='review')return s.offerLinked?'nextChoose':'choose';
    if(a==='accept')return s.offerLinked?'nextReceipt'+s.category:catPage('receipt',s.category);
    if(a==='decline')return s.offerLinked?'nextDecline':'declined';
    if(a==='nextOffer')return 'nextInbox';
    if(s.priorReceipt){
      if(a==='go:history'&&s.decision==='declined')return 'nextHistoryDecline';
      if(a==='go:history'&&s.decision==='pending')return 'nextPending';
      if(a==='go:history'&&s.category)return (s.linkWithdrawn?'nextHistoryRevoked':'nextHistory')+s.category;
      if(a==='go:receipt'&&s.category)return (s.linkWithdrawn?'nextReceiptRevoked':'nextReceipt')+s.category;
      if(a==='go:receipt'&&s.decision==='declined')return 'nextDecline';
      if(a==='go:inbox'&&s.decision==='pending')return 'nextInbox';
      if(a==='go:linkage'&&s.category&&s.historyLink)return 'nextGranted'+s.category;
      if(a==='linkOff'&&s.category)return 'nextHistoryRevoked'+s.category;
    }
    if(!s.priorReceipt&&s.decision==='accepted'&&s.category&&!s.removed){
      if(a==='go:linkage')return (s.historyLink?'linkEnabled':'linkAfter')+s.category;
      if(a==='linkOn')return 'historyEnabled'+s.category;
      if(a==='linkOff')return catPage('history',s.category);
      if(a==='go:history'&&s.historyLink)return 'historyEnabled'+s.category;
    }
    if(a==='go:history'&&(key==='declined'||key==='historyDeclined'))return 'historyDeclined';
    if(a==='go:history'&&key==='receiptRemoved')return 'historyRemoved';
    if(a==='go:history'&&s.historyLink)return 'historyLinked';
    if(a==='go:history'&&s.decision==='pending')return 'historyEmpty';
    if(a==='go:history'&&s.category)return catPage('history',s.category);
    if(a==='go:receipt'&&s.removed)return 'receiptRemoved';
    if(a==='go:receipt'&&s.decision==='declined')return 'declined';
    if(a==='go:receipt'&&s.category)return catPage('receipt',s.category);
    if(a==='go:linkage'&&s.historyLink)return 'linkageOn';
    if(a.startsWith('go:'))return a.slice(3);
    return ({connect:'inbox',linkOn:'historyLinked',linkOff:'historyEmpty',manual:'reminderResult',unlink:'privacyUnlinked',remove:'historyRemoved',reconnect:'choose'})[a];
  }
  for(const key of keys) {
    const base=variants[key]?variants[key].base:key,state=variants[key]?variants[key].state:K.previewState(key);
    const index=sceneKeys.indexOf(key),a=frameFor(key);
    function frameFor(id){
      const existing=refresh&&page.children.find(c=>c.type==='FRAME'&&c.name===sceneName(id));
      const f=existing||figma.createFrame();
      if(existing)for(const child of [...f.children])child.remove();
      else{page.appendChild(f);f.x=startX+(index%4)*470;f.y=startY+Math.floor(index/4)*940;}
      f.name=sceneName(id);f.resize(K.W,K.H);f.fills=paint(K.p.paper);f.clipsContent=true;return f;
    }
    frames[key]=a;
    for(const o of K.screen(base,state).slice(1)) {
      let n;
      if(o.t==='t'){
        n=figma.createText();n.fontName=font(o.weight);n.fontSize=o.size;n.characters=o.v;n.name=o.v;
        n.fills=paint(o.color);n.lineHeight={unit:'PIXELS',value:o.size*1.18};
      } else if(o.t==='i') {
        n=figma.createNodeFromSvg('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="'+K.icons[o.key]+'" fill="none" stroke="'+o.color+'" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"/></svg>');
        n.rescale(o.size/24);n.name='Icon / '+o.key;
      } else if(o.t==='r') {
        n=figma.createRectangle();n.name=o.h===1?'Divider':o.h===56?'Primary action background':'Surface';n.resize(o.w,o.h);n.cornerRadius=o.rad;n.fills=paint(o.fill);if(o.stroke)n.strokes=paint(o.stroke);
      } else {
        const dest=route(key,o,state);
        if(!dest||dest===key)continue;
        n=figma.createRectangle();n.name='Tap / '+o.label;n.resize(o.w,o.h);n.fills=[{type:'SOLID',color:{r:1,g:1,b:1},opacity:0}];taps.push({n,dest});
      }
      a.appendChild(n);n.x=o.x;n.y=o.y;
    }
  }
  const allFrames={};
  for(const key of sceneKeys){const f=frames[key]||page.children.find(c=>c.type==='FRAME'&&c.name===sceneName(key));if(f)allFrames[key]=f;}
  for(const tap of taps) {
    const dst=allFrames[tap.dest];
    if(dst)await tap.n.createInteractionAsync({trigger:{type:'ON_CLICK'},actions:[{type:'NAVIGATE_TO',destinationId:dst.id,transition:{type:'INSTANT'}}]});
  }
  return Object.entries(frames).map(([key,f])=>({key,id:f.id,name:f.name}));
}
