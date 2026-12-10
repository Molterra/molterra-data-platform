/* Use export.mjs --figma to bundle the screen kit, illustrations and native renderer. */
async function renderMolterraFrames(page, keys, startX = 0, startY = 0, options = {}) {
  const K=MolterraKit;
  const colors={};
  function paint(hex) {
    if(!colors[hex]) {
      const n=parseInt(hex.slice(1),16);
      colors[hex]={type:'SOLID',color:{r:((n>>16)&255)/255,g:((n>>8)&255)/255,b:(n&255)/255}};
    }
    return [colors[hex]];
  }
  const fontStyles = {400:'Regular',500:'Medium',600:'SemiBold',700:'Bold',800:'ExtraBold'};
  const desktop = options.desktop;
  const available = desktop ? await figma.listAvailableFontsAsync() : [];
  const resolved = {};
  function font(weight) {
    const bucket = weight>=800?800:weight>=700?700:weight>=600?600:weight>=500?500:400;
    if (!resolved[bucket]) {
      const style = fontStyles[bucket];
      if (desktop) {
        const match = available.find(f=>f.fontName.family==='DM Sans' &&
          f.fontName.style.replace(/[ -]/g,'').toLowerCase()===style.toLowerCase());
        if (!match) throw new Error('Enable DM Sans '+style+' in Figma Desktop and run the importer again.');
        resolved[bucket] = match.fontName;
      } else resolved[bucket] = {family:'DM Sans',style};
    }
    return resolved[bucket];
  }
  for (const weight of [400, 500, 600, 700, 800]) {
    await figma.loadFontAsync(font(weight));
  }
  const imageHashes = new Map();
  function illustration(item) {
    if (!imageHashes.has(item.key)) {
      const asset = MolterraArt[item.key];
      const hash = asset.startsWith('data:') ?
        figma.createImage(figma.base64Decode(asset.split(',')[1])).hash : asset;
      imageHashes.set(item.key, hash);
    }
    const image = figma.createRectangle();
    image.name = 'Service illustration / ' + item.key;
    image.resize(item.w, item.h);
    image.fills = [{type:'IMAGE', scaleMode:'FIT', imageHash:imageHashes.get(item.key)}];
    return image;
  }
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
  const catPage=(base,cat)=>cat==='Groceries'?base:base+cat;
  const sceneBase=k=>variants[k]?variants[k].base:k;
  const sceneName=k=>variants[k]?variants[k].label:K.names[k];
  const sceneState=k=>variants[k]?variants[k].state:K.previewState(k);
  function historyDestination(s){
    if(!s.linked)return 'unlinkedHistory';
    if(s.priorReceipt){
      if(s.decision==='declined')return 'nextHistoryDecline';
      if(s.decision==='pending')return 'nextPending';
      return (s.linkWithdrawn?'nextHistoryRevoked':'nextHistory')+s.category;
    }
    if(s.removed)return 'historyRemoved';
    if(s.decision==='declined')return 'historyDeclined';
    if(s.decision==='pending')return s.historyLink?'historyLinked':'historyEmpty';
    return s.historyLink?'historyEnabled'+s.category:catPage('history',s.category);
  }
  // Preserve the originating decision when the participant returns to History.
  const closedInbox=k=>'closedInbox-'+k;
  const inboxKeys=[];
  function inboxVariant(id,base,label,state){
    variant(id,base,label,state);inboxKeys.push(id);
  }
  inboxVariant('unlinkedInbox','inbox','Inbox / source required',{linked:false,offerIssued:false});
  inboxVariant('unlinkedHistory','history','History / source required',{linked:false,offerIssued:false,decision:'pending',category:''});
  inboxVariant('expiredInbox','inbox','Inbox / offer expired',{expired:true});
  for(const key of K.order.concat(Object.keys(variants))){
    const s=sceneState(key);
    if(sceneBase(key)==='history'&&s.decision!=='pending'&&key===historyDestination(s)){
      inboxVariant(closedInbox(key),'inbox','No open offers / '+sceneName(key),s);
    }
  }
  // Each Services tab must return to the participant's current inbox and receipts.
  // Create one Services destination for each distinct inbox state.
  function inboxDestination(state) {
    if (!state.linked) return 'unlinkedInbox';
    if (state.expired) return 'expiredInbox';
    if (state.decision !== 'pending') return closedInbox(historyDestination(state));
    return state.priorReceipt ? 'nextInbox' : 'inbox';
  }
  function servicesDestination(state) {
    return state.linked ? 'services-' + inboxDestination(state) : 'start';
  }
  for (const key of K.order.concat(Object.keys(variants))) {
    const state = sceneState(key);
    if (state.linked && sceneBase(key) === 'inbox') {
      variant(servicesDestination(state), 'start', 'Services / ' + sceneName(key), state);
    }
  }
  const sceneKeys=K.order.concat(Object.keys(variants));
  const refresh=keys==='consent-refresh',inboxPatch=keys==='inbox-refresh';
  function existingFrame(key) {
    if (desktop) return desktop.find(key,sceneName(key));
    const current = page.children.find(child => child.type === 'FRAME' && child.name === sceneName(key));
    if (current || key !== 'start') return current;
    // The original invitation frame is the shared start link for this prototype.
    return page.children.find(child => child.type === 'FRAME' && child.name === 'Study invitation');
  }
  if(inboxPatch)keys=inboxKeys.filter(k=>!existingFrame(k));
  else if(refresh)keys=sceneKeys.filter(k=>!inboxKeys.includes(k)&&(['history','receipt','linkage'].includes(sceneBase(k))||k==='offline'||k.startsWith('next')));
  else if(K.order.every(k=>keys.includes(k)))keys=sceneKeys;
  // Update a range in place so shared frame links and prototype starting points stay valid.
  if (options.replace) {
    for (const [index, key] of sceneKeys.entries()) {
      if (existingFrame(key)) continue;
      const frame = figma.createFrame();
      frame.name = sceneName(key);
      frame.resize(K.W, K.H);
      frame.x = startX + (index % 4) * 470;
      frame.y = startY + Math.floor(index / 4) * 940;
      page.appendChild(frame);
    }
    const offset = options.offset || 0;
    keys = keys.slice(offset, options.limit ? offset + options.limit : undefined);
  }
  function route(key,o,s){
    const a=o.act;
    if (a === 'go:start') return servicesDestination(s);
    if (a === 'go:inbox') return inboxDestination(s);
    if(a==='go:privacy'&&!s.linked)return 'privacyUnlinked';
    if(a==='go:history')return historyDestination(s);
    if(a.startsWith('category:'))return s.offerLinked?'nextReview'+a.slice(9):catPage('review',a.slice(9));
    if(a==='review')return s.offerLinked?'nextChoose':'choose';
    if(a==='accept')return s.offerLinked?'nextReceipt'+s.category:catPage('receipt',s.category);
    if(a==='decline')return s.offerLinked?'nextDecline':'declined';
    if(a==='nextOffer')return 'nextInbox';
    if(s.priorReceipt){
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
    }
    if(a==='go:receipt'&&s.removed)return 'receiptRemoved';
    if(a==='go:receipt'&&s.decision==='declined')return 'declined';
    if(a==='go:receipt'&&s.category)return catPage('receipt',s.category);
    if(a==='go:linkage'&&s.historyLink)return 'linkageOn';
    if(a.startsWith('go:'))return a.slice(3);
    return ({connect:'inbox',linkOn:'historyLinked',linkOff:'historyEmpty',manual:'reminderResult',unlink:'privacyUnlinked',remove:'historyRemoved',reconnect:'choose'})[a];
  }
  for(const key of keys) {
    const base=sceneBase(key),state=sceneState(key);
    const index=sceneKeys.indexOf(key),a=frameFor(key);
    const content=desktop ? desktop.stage(a,key,sceneName(key)) : a;
    function frameFor(id){
      if (desktop) {
        const existing = existingFrame(id);
        if (existing) return existing;
        const f = figma.createFrame();
        desktop.created.push(f);
        page.appendChild(f);
        f.name=sceneName(id);f.resize(K.W,K.H);f.fills=paint(K.p.paper);f.clipsContent=true;
        f.x=startX+(index%4)*470;f.y=startY+Math.floor(index/4)*940;
        return f;
      }
      const existing=(refresh || options.replace) && existingFrame(id);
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
        if (o.tracking) n.letterSpacing = {unit:'PIXELS',value:o.tracking};
      } else if (o.t==='art') {
        n=illustration(o);
      } else if(o.t==='i') {
        n=figma.createNodeFromSvg('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="'+K.icons[o.key]+'" fill="none" stroke="'+o.color+'" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>');
        n.rescale(o.size/24);n.name='Icon / '+o.key;
      } else if(o.t==='r') {
        n=figma.createRectangle();n.name=o.h===1?'Divider':o.h===56?'Primary action background':'Surface';n.resize(o.w,o.h);n.cornerRadius=o.rad;n.fills=paint(o.fill);if(o.stroke)n.strokes=paint(o.stroke);
      } else {
        const dest=route(key,o,state);
        if(!dest||dest===key)continue;
        n=figma.createRectangle();n.name='Tap / '+o.label;n.resize(o.w,o.h);n.fills=[{type:'SOLID',color:{r:1,g:1,b:1},opacity:0}];taps.push({n,dest});
      }
      content.appendChild(n);n.x=o.x;n.y=o.y;
      if(desktop)desktop.markLayer(n);
    }
  }
  const allFrames={};
  for(const key of sceneKeys){const f=frames[key]||existingFrame(key);if(f)allFrames[key]=f;}
  for(const tap of taps) {
    const dst=allFrames[tap.dest];
    if (!dst) {
      if(desktop)throw new Error('Missing prototype destination '+tap.dest);
      continue;
    }
    if(typeof tap.n.setReactionsAsync==='function') {
      await tap.n.setReactionsAsync([{trigger:{type:'ON_CLICK'},actions:[{
        type:'NODE',destinationId:dst.id,navigation:'NAVIGATE',transition:null
      }]}]);
    } else if(!desktop && typeof tap.n.createInteractionAsync==='function') {
      await tap.n.createInteractionAsync({trigger:{type:'ON_CLICK'},actions:[{type:'NAVIGATE_TO',destinationId:dst.id,transition:{type:'INSTANT'}}]});
    } else throw new Error('Figma cannot create a prototype interaction in this editor.');

  }
  if(inboxPatch){
    for(const key of sceneKeys){
      const f=allFrames[key];
      if(!f||frames[key])continue;
      const state=sceneState(key);
      for(const o of K.screen(sceneBase(key),state)){
        if(o.t!=='hit')continue;
        const target=route(key,o,state);
        if(target===key||(!inboxKeys.includes(target)&&target!=='privacyUnlinked'))continue;
        const dst=allFrames[target];
        const hotspot=f.children.find(n=>n.name==='Tap / '+o.label&&n.x===o.x&&n.y===o.y);
        if(!dst||!hotspot)continue;
        const interactions=await hotspot.getInteractionsAsync();
        const click=interactions.find(r=>r.trigger.type==='ON_CLICK');
        if(click&&click.actions[0]?.type==='NAVIGATE_TO'){
          if(click.actions[0].destinationId!==dst.id)await hotspot.updateActionAsync({
            interactionId:click.id,index:0,patch:{actionType:'NAVIGATE_TO',destinationId:dst.id}
          });
        }else if(!click){
          await hotspot.createInteractionAsync({trigger:{type:'ON_CLICK'},actions:[{type:'NAVIGATE_TO',destinationId:dst.id,transition:{type:'INSTANT'}}]});
        }
      }
    }
  }
  return Object.entries(frames).map(([key,f])=>({key,id:f.id,name:f.name}));
}

// Local Figma Design development-plugin entry point. Hosted editor scripts may call
// renderMolterraFrames separately without running the desktop import.
async function importMolterraParticipantPage() {
  const original=figma.currentPage;
  const scope='molterra-participant-mvp-v1';
  const ownerKey='participant-import-owner',sceneKey='participant-import-scene';
  const layerKey='participant-import-layer';
  const isOwned=n=>n.getPluginData(ownerKey)===scope;
  const legacy=original.id==='0:1' && original.name==='01 · Participant prototype' &&
    original.children.some(n=>n.type==='FRAME'&&n.id==='2:2'&&
      (n.name==='Study invitation'||n.name==='Services')) &&
    ['Source verification','Offer inbox','Category and consent','Contribution receipt','Study privacy']
      .every(name=>original.children.some(n=>n.type==='FRAME'&&n.name===name&&n.width===390&&n.height===844));
  const fresh=figma.command==='new';
  if (!fresh && (figma.command!=='refresh'||(!isOwned(original)&&!legacy))) {
    figma.closePlugin('Open the Molterra participant prototype page, or run Create on a new page. No changes made.');
    return;
  }
  let page=original;
  const created=[],staged=[];
  let previousPoints,previousPageOwner,committing=false,committed=false;
  try {
    if (fresh) {
      page=figma.createPage();
      page.name='Molterra · Participant prototype';
      await figma.setCurrentPageAsync(page);
    }
    const before=page.children.slice();
    previousPoints=page.flowStartingPoints;previousPageOwner=page.getPluginData(ownerKey);
    const marker=n=>n.type==='RECTANGLE'&&n.name==='Surface'&&n.x===144&&n.y===832&&n.width===102&&n.height===4;
    function find(key,name) {
      const owned=before.filter(n=>n.type==='FRAME'&&isOwned(n)&&n.getPluginData(sceneKey)===key);
      const candidates=owned.length||!legacy||fresh?owned:before.filter(n=>
        n.type==='FRAME' && n.width===390&&n.height===844 &&
        (key==='start' ? n.id==='2:2' : n.name===name) &&
        n.children.some(c=>c.type==='TEXT'&&c.characters==='9:41') && n.children.some(marker));
      if(candidates.length>1)throw new Error('Ambiguous participant frame '+name+'. Use Create on a new page.');
      if(!candidates.length&&legacy&&!fresh&&before.some(n=>n.type==='FRAME'&&(n.name===name||
        (key==='start'&&n.id==='2:2'))))throw new Error('Unrecognized existing frame '+name+'. Use Create on a new page.');
      return candidates[0];
    }
    function stage(frame,key,name) {
      const old=frame.children.find(n=>isOwned(n)&&n.getPluginData(layerKey)==='generated');
      const oldEnd=frame.children.findIndex(marker);
      const legacyTaps=!old&&oldEnd>=0?frame.children.slice(0,oldEnd+1).filter(n=>
        n.type==='RECTANGLE'&&n.name.startsWith('Tap / ')):[];
      const index=old?frame.children.indexOf(old):oldEnd+1;
      const layer=figma.createFrame();
      staged.push({frame,key,name,layer,old,legacyTaps,previousName:frame.name,
        previousOwner:frame.getPluginData(ownerKey),previousKey:frame.getPluginData(sceneKey),
        previousTapVisibility:legacyTaps.map(n=>n.visible)});
      layer.name='Molterra / Generated interface';
      layer.setPluginData(ownerKey,scope);layer.setPluginData(layerKey,'generated');
      layer.resize(MolterraKit.W,MolterraKit.H);layer.clipsContent=true;
      layer.fills=[{type:'SOLID',color:{r:1,g:1,b:1}}];layer.visible=false;
      frame.insertChild(index,layer);layer.x=0;layer.y=0;
      return layer;
    }
    const markLayer=n=>n.setPluginData(ownerKey,scope);
    const result=await renderMolterraFrames(page,MolterraKit.order,0,0,{desktop:{created,find,stage,markLayer}});
    const services=staged.find(s=>s.key==='start').frame;
    committing=true;
    const points=page.flowStartingPoints;
    if(!points.some(p=>p.nodeId===services.id))page.flowStartingPoints=[
      {nodeId:services.id,name:'Molterra participant prototype'},...points
    ];
    for (const job of staged) {
      job.frame.name=job.name;
      job.frame.setPluginData(ownerKey,scope);job.frame.setPluginData(sceneKey,job.key);
      for(const hotspot of job.legacyTaps)hotspot.visible=false;
      job.layer.visible=true;
    }
    page.setPluginData(ownerKey,scope);
    committed=true;
    for (const job of staged) {
      if(!job.old)continue;
      // Keep manually inserted overlay layers, even inside an earlier generated interface.
      for(const child of job.old.children.slice())if(!isOwned(child)) {
        const x=child.x+job.old.x,y=child.y+job.old.y;
        const position=job.frame.children.indexOf(job.old);
        job.frame.insertChild(position,child);child.x=x;child.y=y;
      }
      job.old.remove();
    }
    page.selection=[services];
    figma.viewport.scrollAndZoomIntoView([services]);
    figma.closePlugin('Imported '+result.length+' participant frames. Services is ready to present.');
  } catch(error) {
    if(committed){
      figma.closePlugin('Imported '+staged.length+' participant frames. Select Services to present. '+(error.message||String(error)));
      return;
    }
    if(committing){
      page.flowStartingPoints=previousPoints;
      page.setPluginData(ownerKey,previousPageOwner);
      for(const job of staged) {
        job.frame.name=job.previousName;
        job.frame.setPluginData(ownerKey,job.previousOwner);
        job.frame.setPluginData(sceneKey,job.previousKey);
        job.legacyTaps.forEach((n,i)=>{n.visible=job.previousTapVisibility[i];});
      }
    }
    // A failed build leaves the previous screen layers and prototype links intact.
    for(const job of staged)if(!job.layer.removed)job.layer.remove();
    for(const frame of created)if(!frame.removed)frame.remove();
    if(fresh&&page!==original){await figma.setCurrentPageAsync(original);page.remove();}
    figma.closePlugin('Import stopped. '+(error.message||String(error)));
  }
}
