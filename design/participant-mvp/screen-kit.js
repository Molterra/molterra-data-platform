/* Shared, synthetic design fixture for the offline prototype and local Figma importer. */
const MolterraKit = (() => {
  const p = { paper:'#FFFFFF', ink:'#101010', soft:'#555555', muted:'#636363', rule:'#E2E2E2', white:'#FFFFFF', tint:'#F3F3F3', disabled:'#E5E5E5', teal:'#101010', olive:'#343434', mint:'#F3F3F3' };
  const W=390,H=844, categories=['Groceries','Transport','Dining','Other'];
  const initial=()=>({linked:false,category:'',decision:'pending',historyLink:false,offerLinked:false,linkedAtAcceptance:false,online:true,expired:false,removed:false,permission:true,manualRan:false,offerIssued:false,priorReceipt:false,linkWithdrawn:false});
  const icons={
    chevron:'M9 5l7 7-7 7', grid:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z', arrow:'M4 12H20 M14 6l6 6-6 6', back:'M16 5l-7 7 7 7', check:'M4 12l5 5L20 6',
    inbox:'M3 14l3-9h12l3 9v5H3z M3 14h5l2 3h4l2-3h5',
    clock:'M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18 M12 7v5l4 2',
    account:'M16 8a4 4 0 1 1-8 0a4 4 0 1 1 8 0 M4 21v-2a8 6 0 0 1 16 0v2',
    lock:'M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M12 14v3',
    link:'M9 14l5-5 M10 7l2-2a5 5 0 0 1 7 7l-2 2 M14 17l-2 2a5 5 0 0 1-7-7l2-2',
    store:'M3 10l2-6h14l2 6 M4 11v9h16v-9 M9 20v-6h5v6 M3 10c0 4 5 4 6 0c0 4 5 4 6 0c1 4 6 4 6 0',
    receipt:'M5 3l3 2 4-2 4 2 3-2v18l-3-2-4 2-4-2-3 2z M8 9h8 M8 13h5',
    bell:'M4 17h16c-3-3-3-5-3-8a5 5 0 0 0-10 0c0 3 0 5-3 8 M10 20a2 2 0 0 0 4 0',
    device:'M7 2h10q2 0 2 2v16q0 2-2 2H7q-2 0-2-2V4q0-2 2-2z M10 18h4',
    info:'M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18 M12 10v6 M12 7v.5',
    x:'M6 6l12 12 M18 6L6 18', layers:'M2 8l10-5 10 5-10 5z M2 12l10 5 10-5 M2 16l10 5 10-5'
  };
  const names={start:'Services',verify:'Source verification',inbox:'Offer inbox',review:'Category and consent',receipt:'Contribution receipt',history:'Your history',privacy:'Study privacy',reminders:'Shortcuts',linkage:'Optional study linkage',handoff:'Apple handoff',exception:'Offer unavailable',remove:'Remove a contribution'};
  const order=Object.keys(names);
  const previewState=(key)=>Object.assign(initial(), {linked:!['start','verify'].includes(key),offerIssued:!['start','verify'].includes(key),category:['review','receipt','history','remove'].includes(key)?'Groceries':'',decision:['receipt','history','remove'].includes(key)?'accepted':'pending',expired:key==='exception'});
  function screen(key, s) {
    const scene = [];
    let part = 'Canvas';
    const group = (name) => { part = name };
    const add = (node) => scene.push({ ...node, part });
    const rect = (x,y,w,h,fill=p.white,rad=0,stroke) => add({t:'r',x,y,w,h,fill,rad,stroke});
    const txt = (x,y,v,size=16,weight=400,color=p.ink,tracking=0,heading) => add({t:'t',x,y,v,size,weight,color,tracking,heading});
    const icon = (x,y,key,size=22,color=p.ink) => add({t:'i',x,y,key,size,color});
    const art = (key,x,y,w,h=w) => add({t:'art',key,x,y,w,h});
    const hit = (x,y,w,h,act,label) => add({t:'hit',x,y,w,h,act,label});
    const rule = (y,x=20,w=350) => rect(x,y,w,1,p.rule);
    const lines = (x,y,content,size=15,gap=22,color=p.soft) => content.forEach((v,i)=>txt(x,y+i*gap,v,size,400,color));
    const title = (text,y=79) => { group('Page title'); txt(20,y,text,38,800,p.ink,-1.8,1) };
    const section = (text,y) => { group(text); txt(20,y,text,23,750,p.ink,-.8,2) };
    const surface = (x,y,w,h) => rect(x,y,w,h,p.tint,13);
    function brand() {
      group('Molterra');
      txt(20,22,'Molterra',20,750,p.ink,-.75);
    }
    function back(label,act) {
      group('Back navigation');
      rect(20,18,37,37,p.tint,19); icon(28,26,'back',20); txt(67,28,label,15,600);
      hit(16,13,193,47,act,label);
    }
    function button(y,label,act,primary=true,enabled=true) {
      group(label); rect(20,y,350,52,enabled?(primary?p.ink:p.tint):p.disabled,11);
      const fg=enabled?(primary?p.white:p.ink):p.muted;
      txt(38,y+15,label,17,700,fg,-.3); icon(328,y+15,'arrow',21,fg);
      if(enabled)hit(20,y,350,52,act,label);
    }
    function row(y,label,value) {
      txt(20,y,label,14,450,p.soft); txt(148,y-1,value,15,650,p.ink,-.24); rule(y+25);
    }
    function menu(y,label,detail,glyph,act,accessibilityLabel=label) {
      group(label); surface(20,y+7,43,43); icon(31,y+18,glyph,21);
      txt(77,y+7,label,17,700,p.ink,-.4); txt(77,y+31,detail,14,450,p.soft,-.15);
      if(act){icon(350,y+17,'chevron',18);hit(20,y,350,57,act,accessibilityLabel)}
      rule(y+59,76,294);
    }
    function nav(selected) {
      group('Main navigation'); rect(0,758,W,86,p.white); rule(758,0,W);
      const tabs=[['start','Services','grid'],['inbox','Inbox','inbox'],['history','History','clock'],['privacy','Privacy','lock']];
      tabs.forEach(([id,label,glyph],i)=>{
        const tabWidth=W/tabs.length,cx=(i+0.5)*tabWidth,fg=selected===id?p.ink:p.muted;
        if(selected===id)rect(cx-14,759,28,3,p.ink,1);
        icon(cx-11,776,glyph,22,fg); txt(cx-(label==='Services'?22:label==='Privacy'?20:label==='History'?18:14),807,label,12,selected===id?750:500,fg);
        hit(i*tabWidth,762,tabWidth,66,'go:'+id,label);
      });
    }
    function largeTile(x,y,label,key,act,accessibilityLabel) {
      group(label); surface(x,y,170,111); art(key,x+93,y+1,73);
      txt(x+14,y+77,label,19,750,p.ink,-.65); hit(x,y,170,111,act,accessibilityLabel);
    }
    function smallTile(x,y,label,key,act) {
      group(label); surface(x,y,80,64); art(key,x+15,y+4,50,55);
      const offset={History:18,Shortcuts:8,Privacy:16,Study:22}[label];
      txt(x+offset,y+73,label,14,650,p.ink,-.3); hit(x,y,80,96,act,label);
    }
    function feature(y,asset,eyebrow,headline,foot) {
      group(eyebrow); surface(20,y,350,143); art(asset,258,y+19,96);
      txt(36,y+19,eyebrow,14,600,p.soft,-.15);
      txt(36,y+47,headline,36,800,p.ink,-1.65);
      txt(36,y+103,foot,14,500,p.soft,-.17);
    }
    function info(y,glyph,label,description) {
      group(label); icon(21,y+1,glyph,21); txt(57,y,label,17,700,p.ink,-.3);
      lines(57,y+29,description,15,21);
    }
    const linkedGrant=s.linkedAtAcceptance&&!s.removed&&!s.linkWithdrawn;
    const linkLabel=linkedGrant?'Linked for 30 days':s.linkedAtAcceptance?'Permission withdrawn':'Category only';
    const decisionDate=s.priorReceipt?'Dec 9':'Dec 8';
    rect(0,0,W,H,p.white);

    if(key==='start'){
      brand(); title('Services',66); section('Participate',129);
      largeTile(20,168,'Find offers','offer','go:inbox','Explore the offer inbox');
      largeTile(200,168,s.linked?'Your source':'Link a source','merchant',s.linked?'go:privacy':'go:verify',s.linked?'Manage your source':'Connect a merchant source');
      smallTile(20,294,'History','history','go:history');
      smallTile(110,294,'Shortcuts','reminder','go:reminders');
      smallTile(200,294,'Privacy','privacy','go:privacy');
      smallTile(290,294,'Study','study','go:linkage');
      group('Section divider'); rect(0,412,W,8,p.tint);
      section('Purchase study',451);
      menu(499,'Contribution reward','$0.25 simulated credit per category','receipt','go:inbox','Explore the offer inbox');
      menu(576,'Connected sources',s.linked?'One verified merchant':'No merchant connected','store',s.linked?'go:privacy':'go:verify','Manage merchant sources');
      menu(653,'Study permissions','Review what you share with Molterra','lock','go:privacy','Review study permissions');
      nav('start');
    } else if(key==='verify'){
      back('Services','go:start'); title('Connect a source');
      lines(20,143,['Connect your account with the pilot merchant','to receive eligible checkout offers.']);
      group('Merchant connection'); surface(20,214,350,135); art('merchant',264,234,91);
      txt(37,237,'Merchant source',14,600,p.soft); txt(36,269,'Pilot merchant',24,750,p.ink,-.8);
      txt(37,309,'Synthetic checkout source',14,450,p.soft);
      section('How it works',394);
      info(445,'link','Verify your account',['The merchant confirms when a checkout','qualifies for this study.']);
      rule(526,57,313);
      info(552,'receipt','Review each offer',['You choose the purchase category and','approve the terms before sharing.']);
      lines(20,676,['Disconnect your source at any time in Privacy.'],14);
      button(749,'Simulate verified link','connect');
    } else if(key==='inbox'){
      brand();title('Offers',69);
      const pending=s.linked&&s.decision==='pending'&&!s.expired;
      if(pending){
        feature(141,'offer','Purchase category','$0.25','Simulated USD credit');
        group('Offer deadline');icon(21,308,'clock',19);txt(50,309,'Expires Dec 9 at 4:00 PM',15,500,p.soft);
      }else{
        group('Offer status');surface(20,141,350,143);art(s.expired?'history':s.linked?'offer':'merchant',263,163,91);
        txt(36,163,'Offer status',14,600,p.soft);txt(36,198,s.expired?'Offer expired':'No open offers',24,750,p.ink,-.85);
        txt(36,241,!s.linked?'Source verification required':'No decision is needed',14,450,p.soft);
        txt(20,309,s.expired?'The deadline for this offer has passed.':s.linked?'New eligible offers will appear here.':'Connect a merchant to receive invitations.',15,450,p.soft);
      }
      const act=pending?'review':!s.linked?'go:verify':s.expired?'go:exception':'go:history';
      const label=pending?'Review offer':!s.linked?'Connect a source':s.expired?'See details':'View history';
      button(353,label,act);
      group('Section divider');rect(0,447,W,8,p.tint);section('Offer settings',489);
      menu(540,s.linked?'Pilot merchant linked':'No source linked',s.linked?'Eligible checkouts only':'Verify your merchant account','store',s.linked?'go:privacy':'go:verify');
      menu(617,'Purchase reminders','Optional, on this device','bell','go:reminders','Explore Shortcuts');
      nav('inbox');
    } else if(key==='review'){
      back('Offer inbox','go:inbox');title('Purchase category');
      lines(20,142,['You choose the category. The merchant only','confirmed that a checkout qualified.']);
      group('Category choices');
      categories.forEach((c,i)=>{
        const x=20+(i%2)*180,y=209+Math.floor(i/2)*57,on=s.category===c;
        rect(x,y,170,48,on?p.ink:p.tint,10);
        txt(x+12,y+14,c,16,on?700:600,on?p.white:p.ink,-.3);
        rect(x+139,y+15,17,17,on?p.white:p.tint,9,on?p.white:p.muted);
        if(on)icon(x+140,y+16,'check',15,p.ink);
        hit(x,y,170,48,'category:'+c,'Choose '+c);
      });
      section('Sharing terms',349);
      row(396,'Field','Purchase category');row(432,'Recipient','Molterra');row(468,'Purpose','Purchase category research');
      row(504,'Retained for','30 days after approval');row(540,'Offer expires','Dec 9, 4:00 PM');row(576,'Reward','$0.25 simulated USD');
      if(s.offerLinked)row(612,'Link within study','This category for 30 days');
      txt(20,659,!s.category?'Choose one category to continue.':s.offerLinked?'Study linkage applies to this category.':'Only your chosen category is shared.',14,500,p.soft);
      button(701,'Share category','accept',true,!!s.category);button(764,'Decline offer','decline',false);
    } else if(key==='receipt'){
      back('Offer inbox','go:inbox');title(s.removed?'Category removed':s.decision==='declined'?'Offer declined':'Category shared');
      feature(144,'history','This contribution',s.decision==='declined'?'$0.00':'$0.25',s.decision==='declined'?'No credit issued':'Simulated credit recorded');
      section('Decision receipt',329);
      row(382,'Decision',s.decision==='declined'?'Declined':'Accepted');row(422,'Category',s.removed?'Removed':s.decision==='declined'?'None shared':s.category);
      row(462,'Recipient','Molterra');row(502,'Decision time',s.priorReceipt?'Dec 9, 1:15 PM':'Dec 8, 4:15 PM');
      row(542,'Retention ends',s.removed||s.decision==='declined'?'—':s.priorReceipt?'Jan 8, 1:15 PM':'Jan 7, 4:15 PM');
      row(582,'Study linkage',s.decision==='declined'?'None':linkLabel);
      button(671,'View your history','go:history');nav('history');
    } else if(key==='history'){
      brand();title('Your history',69);
      const balance=s.priorReceipt?(s.decision==='accepted'?'$0.50':'$0.25'):(s.decision==='accepted'?'$0.25':'$0.00');
      feature(140,'history','Study credits',balance,'Simulated USD balance');
      section('Contributions',317);group('Contribution history');
      if(s.decision==='pending'){
        txt(20,375,s.priorReceipt?'Earlier contribution':'No decisions yet',19,700,p.ink,-.5);
        lines(20,409,s.priorReceipt?['Dec 8 · Category only','Excluded from study linkage.']:['Your accepted and declined offers appear here.']);
      }else{
        txt(20,375,s.removed?'Category removed':s.decision==='declined'?'Offer declined':'Purchase category',19,700,p.ink,-.5);
        txt(20,409,s.decision==='declined'?decisionDate+' · No category shared':s.removed?decisionDate+' · Credit retained':s.category+' · '+decisionDate,15,450,p.soft);
        if(s.decision==='accepted')txt(20,435,linkLabel,14,600,p.ink);
        icon(348,393,'chevron',20);hit(20,365,350,91,'go:receipt','Open decision receipt');
      }
      rule(462);
      if(s.priorReceipt&&s.decision!=='pending')txt(20,478,'Earlier receipt · Dec 8 · Category only',14,500,p.soft);
      section('Study permissions',531);
      menu(576,s.historyLink?'Linkage enabled':'Linkage off',s.historyLink?'Within this study only':'Optional repeat-purchase research','layers','go:linkage');
      if(s.historyLink&&s.decision==='accepted'&&!s.offerLinked&&!s.removed&&!s.priorReceipt)button(671,'Preview a new linked offer','nextOffer',false);
      nav('history');
    } else if(key==='privacy'){
      brand();title('Privacy',69);section('Connected sources',142);
      group('Source connection');surface(20,188,350,106);art('merchant',277,202,73);
      txt(36,210,'Pilot merchant',20,750,p.ink,-.5);txt(36,249,s.linked?'Connected to your account':'No source connected',15,450,p.soft);
      button(307,s.linked?'Disconnect source':'Connect a source',s.linked?'unlink':'go:verify',false);
      group('Section divider');rect(0,399,W,8,p.tint);section('Study settings',440);
      menu(491,'Study linkage',s.historyLink?'Enabled for future approvals':'Off by default','layers','go:linkage');
      menu(564,'Contribution removal',s.decision==='accepted'&&!s.removed?'One shared category':'No active category','lock','go:remove');
      menu(637,'Shortcuts','Manage on-device reminders','bell','go:reminders');nav('privacy');
    } else if(key==='reminders'){
      back('Privacy','go:privacy');title('Shortcuts');
      group('Built-in reminder');surface(20,146,350,147);art('reminder',263,172,87);
      txt(36,167,'Built-in action',14,600,p.soft);
      txt(36,203,s.manualRan?'Check in with':'Purchase reminder',23,750,p.ink,-.75);
      txt(36,235,s.manualRan?'Molterra':'Run it when you choose.',s.manualRan?23:15,s.manualRan?750:450,s.manualRan?p.ink:p.soft);
      button(307,'Try built-in reminder','manual');
      group('Section divider');rect(0,402,W,8,p.tint);
      section('Optional automation',444);
      lines(20,493,['On a supported iPhone, a shortcut can show','a local reminder when the selected merchant','sends a notification.'],15,23);
      txt(20,589,s.permission?'iOS 27 · Verified template required':'Merchant notifications are off.',14,600,p.soft);
      if(!s.permission)txt(20,618,'The built-in reminder still works.',14,450,p.soft);
      button(671,s.permission?'Preview Apple handoff':'Try the manual reminder',s.permission?'go:handoff':'manual',false);nav('privacy');
    } else if(key==='handoff'){
      back('Purchase reminders','go:reminders');title('Open in Shortcuts');
      lines(20,143,['Apple opens the template preview and asks','you to review the automation.']);
      group('Template summary');surface(20,218,350,129);art('reminder',270,238,83);
      txt(36,242,'Shortcut template',14,600,p.soft);txt(36,279,'Purchase reminder',22,750,p.ink,-.7);
      section('On your iPhone',395);
      info(449,'device','Review the trigger',['Confirm the selected merchant app and','the local reminder action.']);
      rule(529,57,313);info(554,'check','Confirm in Shortcuts',['Enable the automation if Apple asks.','Notification text stays on your device.']);
      txt(20,677,'Device installation is outside this preview.',14,500,p.soft);
      button(750,'Back to reminders','go:reminders');
    } else if(key==='linkage'){
      back('Your history','go:history');title('Study linkage');
      group('Current permission');surface(20,145,350,129);art('study',264,164,91);
      txt(36,166,'Repeat-purchase study',14,600,p.soft);
      txt(36,201,s.historyLink?'Enabled':'Off',31,800,p.ink,-1.1);txt(36,244,'Proposed study terms · v2',14,450,p.soft);
      section('What you allow',316);
      lines(20,364,['Molterra may link future accepted purchase','categories within this study to understand','repeat purchases.'],16,24);
      group('Permission terms');row(463,'Duration','30 days per approval');row(503,'Reward','Same simulated credit');
      lines(20,566,['Earlier categories stay outside this study view.','Each new linked offer shows its own terms.'],15,23);
      button(699,s.historyLink?'Turn off study linkage':'Allow future linkage',s.historyLink?'linkOff':'linkOn');
      button(764,'Back to history','go:history',false);
    } else if(key==='exception'){
      back('Offer inbox','go:inbox');title(s.expired?'Offer expired':'You’re offline');
      group('Offer status');surface(20,152,350,160);art(s.expired?'history':'offer',265,184,86);
      txt(36,179,'Offer status',14,600,p.soft);txt(36,216,s.expired?'Closed':'Waiting to send',24,750,p.ink,-.7);
      txt(36,272,s.expired?'Dec 9 at 4:00 PM':'Connection required',14,450,p.soft);
      section(s.expired?'What happens next':'Try again online',363);
      lines(20,415,s.expired?['This offer closed before a decision was made.','No category or credit was recorded.']:['Reconnect to check whether the offer is still','available before submitting your decision.'],16,24);
      button(750,s.expired?'Back to inbox':'Simulate reconnection',s.expired?'go:inbox':'reconnect');
    } else if(key==='remove'){
      back('Privacy','go:privacy');title('Remove contribution');
      const active=s.decision==='accepted'&&!s.removed;
      group('Contribution');surface(20,148,350,136);art('privacy',263,170,90);
      txt(36,171,'Purchase category',14,600,p.soft);
      txt(36,207,active?s.category||'Shared category':'No active category',23,750,p.ink,-.8);
      txt(36,251,active?'Shared with Molterra':'Nothing to remove',14,450,p.soft);
      if(active){
        section('After removal',329);
        info(382,'lock','Study access ends',['Your shared category is removed from','the study and your history.']);
        rule(466,57,313);info(492,'receipt','Your credit stays',['The simulated credit and decision receipt','remain in your ledger.']);
        txt(20,630,'Removal is simulated in this preview.',14,500,p.soft);
        button(699,'Simulate category removal','remove');
      }
      button(764,'Back to Privacy','go:privacy',false);
    }
    return scene;
  }
  function esc(value) {
    return String(value).replace(/[<>&"']/g,c=>({'<':'&lt;','>':'&gt;','&':'&amp;','"':'&quot;',"'":'&apos;'}[c]));
  }
  function svg(key, state, interactive=false) {
    const slug = name => name.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/-$/,'');
    function draw(o) {
      if(o.t==='r')return '<rect x="'+o.x+'" y="'+o.y+'" width="'+o.w+'" height="'+o.h+'" rx="'+o.rad+'" fill="'+o.fill+'"'+(o.stroke?' stroke="'+o.stroke+'"':'')+'/>';
      if(o.t==='t')return '<text'+(o.heading?' role="heading" aria-level="'+o.heading+'"':'')+' x="'+o.x+'" y="'+(o.y+o.size*.83)+'" fill="'+o.color+'" font-family="DM Sans, Arial, sans-serif" font-size="'+o.size+'" font-weight="'+o.weight+'" letter-spacing="'+o.tracking+'">'+esc(o.v)+'</text>';
      if(o.t==='i')return '<g transform="translate('+o.x+' '+o.y+') scale('+o.size/24+')" fill="none" stroke="'+o.color+'" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="'+icons[o.key]+'"/></g>';
      if(o.t==='art')return '<image x="'+o.x+'" y="'+o.y+'" width="'+o.w+'" height="'+o.h+'" preserveAspectRatio="xMidYMid meet" aria-hidden="true" href="'+MolterraArt[o.key]+'"/>';
      if(!interactive)return '';
      return '<g role="button" tabindex="0" aria-label="'+esc(o.label)+'" data-action="'+esc(o.act)+'"><title>'+esc(o.label)+'</title><rect x="'+o.x+'" y="'+o.y+'" width="'+o.w+'" height="'+o.h+'" rx="8" fill="transparent"/></g>';
    }
    let activeGroup='',index=0;
    const layers=screen(key,state).map(o=>{
      const element=draw(o);if(!element)return '';
      if(o.part===activeGroup)return element;
      const close=activeGroup?'</g>':'';
      activeGroup=o.part;index++;
      return close+'<g id="'+key+'-'+slug(activeGroup)+'-'+index+'" aria-label="'+esc(activeGroup)+'">'+element;
    }).join('')+'</g>';
    return '<svg xmlns="http://www.w3.org/2000/svg" width="'+W+'" height="'+H+'" viewBox="0 0 '+W+' '+H+'" role="'+(interactive?'group':'img')+'" aria-label="'+esc(names[key])+'"><title>'+esc(names[key])+'</title>'+layers+'</svg>';
  }
  return {p,W,H,categories,initial,previewState,names,order,icons,screen,svg};
})();
