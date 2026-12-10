/* Shared, synthetic design fixture for the offline prototype and local Figma importer. */
const MolterraKit = (() => {
  const p = { paper:'#F7F5F0', ink:'#21302B', soft:'#55605A', olive:'#3B634D', teal:'#1F4A3D', mint:'#DDEBD2', rule:'#DEDED1', white:'#FFFFFF', tint:'#EFF2E9', coral:'#983F31', peach:'#F6E6D1' };
  const W=390,H=844, categories=['Groceries','Transport','Dining','Other'];
  const initial=()=>({linked:false,category:'',decision:'pending',historyLink:false,offerLinked:false,linkedAtAcceptance:false,online:true,expired:false,removed:false,permission:true,manualRan:false,offerIssued:false,priorReceipt:false,linkWithdrawn:false});
  const icons={
    arrow:'M4 12H20 M14 6l6 6-6 6', back:'M16 5l-7 7 7 7', check:'M4 12l5 5L20 6',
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
  const names={start:'Study invitation',verify:'Source verification',inbox:'Offer inbox',review:'Category and consent',receipt:'Contribution receipt',history:'Your history',privacy:'Study privacy',reminders:'Shortcuts',linkage:'Optional study linkage',handoff:'Apple handoff',exception:'Offer unavailable',remove:'Remove a contribution'};
  const order=Object.keys(names);
  const previewState=(key)=>Object.assign(initial(), {linked:!['start','verify'].includes(key),offerIssued:!['start','verify'].includes(key),category:['review','receipt','history','remove'].includes(key)?'Groceries':'',decision:['receipt','history','remove'].includes(key)?'accepted':'pending',expired:key==='exception'});
  function screen(key,s) {
    const a=[]; const add=(o)=>(a.push(o),o);
    const rect=(x,y,w,h,fill=p.white,rad=0,stroke)=>add({t:'r',x,y,w,h,fill,rad,stroke});
    const txt=(x,y,v,size=15,weight=400,color=p.ink)=>add({t:'t',x,y,v,size,weight,color});
    const lines=(x,y,vs,size=15,gap=23,color=p.soft,weight=400)=>vs.forEach((v,i)=>txt(x,y+i*gap,v,size,weight,color));
    const icon=(x,y,key,size=24,color=p.olive)=>add({t:'i',x,y,key,size,color});
    const dot=(x,y,size,color=p.olive)=>rect(x,y,size,size,color,size/2);
    const line=(x,y,w,color=p.rule)=>rect(x,y,w,1,color);
    const hit=(x,y,w,h,act,label)=>add({t:'hit',x,y,w,h,act,label});
    const box=(x,y,w,h,fill=p.white,stroke=p.rule)=>rect(x,y,w,h,fill,16,stroke);
    const primary=(y,label,act,enabled=true)=>{rect(24,y,342,56,enabled?p.teal:'#DADDD6',16);txt(44,y+17,label,17,600,enabled?p.white:p.soft);icon(317,y+16,'arrow',24,enabled?p.white:p.soft);if(enabled)hit(24,y,342,56,act,label)};
    const secondary=(y,label,act)=>{rect(24,y,342,46,p.paper,13,p.rule);txt(44,y+13,label,15,600);hit(24,y,342,46,act,label)};
    const section=(y,label)=>txt(24,y,label,17,600);
    const row=(y,label,value)=>{txt(43,y,label,13,400,p.soft);txt(160,y-1,value,14,600)};
    const back=(label,act)=>{icon(20,81,'back',21);txt(46,81,label,14,550,p.olive);hit(14,68,215,44,act,label)};
    const title=(label,y=132)=>txt(24,y,label,32,600);
    const nav=(selected)=>{rect(0,754,390,90,p.paper);line(0,754,390);const items=[['inbox','Inbox','inbox'],['history','History','clock'],['privacy','Privacy','lock']];items.forEach(([id,name,glyph],i)=>{const cx=65+i*130,on=selected===id;if(on)rect(cx-25,764,50,26,p.mint,13);icon(cx-10,767,glyph,20,on?p.teal:p.soft);txt(cx-(name.length*3.2),795,name,12,on?650:450,on?p.teal:p.soft);hit(i*130,757,130,61,'go:'+id,name)})};
    const item=(y,label,sub,glyph,act)=>{icon(42,y+15,glyph);txt(82,y+10,label,16,600);txt(82,y+35,sub,13,400,p.soft);icon(325,y+21,'arrow',18);hit(24,y,342,60,act,label)};
    const step=(y,glyph,head,desc)=>{rect(24,y+1,38,38,p.tint,12);icon(31,y+8,glyph,24);txt(76,y,head,16,600);txt(76,y+24,desc,13,400,p.soft)};
    const expl=(y,glyph,title,description)=>{box(24,y,342,135,p.tint,p.rule);icon(44,y+19,glyph,25);txt(44,y+55,title,17,600);lines(44,y+83,description,14,20)};
    rect(0,0,W,H,p.paper);txt(25,14,'9:41',15,650);[4,7,10,13].forEach((n,i)=>rect(308+i*4,29-n,3,n,p.ink,1));rect(335,19,24,10,p.paper,3,p.ink);rect(337,21,19,6,p.ink,1);rect(360,22,2,4,p.ink,1);
    txt(24,47,'Molterra',21,650);rect(263,47,103,24,p.tint,12);dot(275,55,6,p.olive);txt(286,52,'TestFlight pilot',11,550,p.olive);
    const linkedGrant=s.linkedAtAcceptance&&!s.removed&&!s.linkWithdrawn;
    const linkLabel=linkedGrant?'Linked for 30 days':s.linkedAtAcceptance?'Permission withdrawn':'Category only';
    const decisionDate=s.priorReceipt?'Dec 9':'Dec 8';
    if(key==='start'){
      title('Purchase study',103);lines(24,157,['Choose which purchase categories','you share with Molterra.'],17,25);
      box(24,230,342,184,p.teal,p.teal);txt(46,253,'Per accepted offer',14,500,p.mint);txt(44,287,'$0.25',50,550,p.white);txt(46,358,'Simulated USD credit',15,500,p.mint);icon(284,283,'receipt',54,p.mint);
      section(443,'How participation works');step(486,'link','Verify one merchant account','A linked checkout can trigger an offer.');step(547,'receipt','Choose a category','Review the exact terms for each offer.');step(608,'clock','Keep a receipt of your decision','The shared category is kept for 30 days.');
      primary(704,'Connect a merchant source','go:verify');secondary(769,'Explore the offer inbox','go:inbox');
    } else if(key==='verify'){
      back('Study invitation','go:start');title('Connect a source');lines(24,186,['Confirm that the participating merchant','can match checkouts to your account.']);
      box(24,262,342,127);icon(44,283,'store',30);txt(94,282,'Pilot merchant',18,600);txt(94,310,'Synthetic checkout source',13,400,p.soft);line(44,344,302);txt(44,357,'Status',13,400,p.soft);txt(184,356,'Awaiting verification',14,600,p.olive);
      section(432,'What linking allows');lines(24,470,['A verified checkout can create an invitation.','You choose the category later. Linking alone','does not approve a contribution.']);expl(580,'lock','Unlink at any time',['Find source controls under Privacy.']);primary(745,'Simulate verified link','connect');
    } else if(key==='inbox'){
      title('Your offers',104);lines(24,157,['Review each invitation on your own time.'],15);
      const pending=s.linked && s.decision==='pending'&&!s.expired;box(24,222,342,246,pending?p.teal:p.tint,pending?p.teal:p.rule);const fg=pending?p.white:p.ink,muted=pending?p.mint:p.soft;
      icon(44,244,pending?'receipt':'inbox',28,muted);txt(44,290,pending?'Purchase category':s.expired?'Offer expired':'No open offers',26,600,fg);
      lines(44,338,pending?['$0.25 simulated credit','Expires Dec 9 at 4:00 PM']:!s.linked?['Connect a source to receive','eligible checkout invitations.']:['New eligible offers will appear here.'],15,24,muted);
      const act=pending?'review':!s.linked?'go:verify':s.expired?'go:exception':'go:history',label=pending?'Review offer':!s.linked?'Connect a source':s.expired?'See details':'View history';
      rect(44,407,302,44,pending?p.mint:p.white,12);txt(60,421,label,14,600,p.teal);icon(307,419,'arrow',20);hit(44,407,302,44,act,label);
      section(513,'Your source');box(24,547,342,71);item(552,s.linked?'Pilot merchant linked':'No source linked',s.linked?'Verified checkouts only':'Connect from Privacy','store',s.linked?'go:privacy':'go:verify');
      txt(24,665,'Reminders are optional.',14,500,p.soft);txt(24,692,'Explore Shortcuts',15,600,p.olive);hit(24,678,270,52,'go:reminders','Explore Shortcuts');nav('inbox');
    } else if(key==='review'){
      back('Offer inbox','go:inbox');title('Purchase category');lines(24,183,['Which category best describes this purchase?','The merchant only confirmed an eligible event.'],14,21);
      categories.forEach((c,i)=>{const x=24+((i%2)*175),y=250+Math.floor(i/2)*51,on=s.category===c;rect(x,y,167,44,on?p.mint:p.white,12,on?p.olive:p.rule);txt(x+12,y+13,c,15,on?650:450);rect(x+137,y+14,15,15,on?p.teal:p.white,8,on?p.teal:p.soft);if(on)icon(x+138,y+15,'check',13,p.white);hit(x,y,167,44,'category:'+c,'Choose '+c)});
      section(365,'Sharing terms'); box(24,401,342,s.offerLinked?243:216);
      row(421,'Field','Purchase category');row(452,'Recipient','Molterra');row(483,'Purpose','Purchase category research');row(514,'Retained','30 days after approval');row(545,'Offer expires','Dec 9, 4:00 PM');row(576,'Reward','$0.25 simulated USD');if(s.offerLinked)row(607,'Link within study','This category · 30 days');
      txt(24,656,!s.category?'Choose one category to continue.':s.offerLinked?'This study may link your category for 30 days.':'Only your chosen category is shared.',14,500,p.soft);primary(690,'Share category','accept',!!s.category);secondary(755,'Decline offer','decline');
    } else if(key==='receipt'){
      back('Offer inbox','go:inbox');title(s.removed?'Category removed':s.decision==='declined'?'Offer declined':'Category shared');
      box(24,204,342,198,p.teal,p.teal);rect(44,225,42,42,p.mint,21);icon(54,235,'check',22,p.teal);txt(44,287,s.decision==='declined'?'$0.00':'$0.25',44,600,p.white);txt(45,349,s.decision==='declined'?'No simulated credit issued':'Simulated credit recorded',15,500,p.mint);
      section(444,'Decision receipt');box(24,481,342,178);row(495,'Decision',s.decision==='declined'?'Declined':'Accepted');row(521,'Category',s.removed?'Removed':s.decision==='declined'?'None shared':s.category);row(547,'Recipient','Molterra');row(573,'Decision time',s.priorReceipt?'Dec 9, 1:15 PM':'Dec 8, 4:15 PM');row(599,'Retention ends',s.removed||s.decision==='declined'?'—':s.priorReceipt?'Jan 8, 1:15 PM':'Jan 7, 4:15 PM');row(625,'Study linkage',s.decision==='declined'?'None':linkLabel);
      primary(682,'View your history','go:history');nav('history');
    } else if(key==='history'){
      title('Your history',104);lines(24,157,['Your contribution receipts and simulated credits.'],14,22);
      box(24,214,342,117,p.teal,p.teal);txt(44,233,'Simulated balance',14,550,p.mint);txt(43,264,s.priorReceipt?(s.decision==='accepted'?'$0.50':'$0.25'):(s.decision==='accepted'?'$0.25':'$0.00'),37,600,p.white);
      section(369,'Contribution history');box(24,409,342,115);
      if(s.decision==='pending'){txt(44,431,s.priorReceipt?'Earlier contribution':'No decision yet',17,600);lines(44,466,s.priorReceipt?['Dec 8 · Category only','Excluded from the linked study.']:['An accepted or declined offer creates','a receipt here.'],14,20)}
      else{txt(44,431,s.removed?'Category removed':s.decision==='declined'?'Offer declined':'Purchase category',17,600);txt(44,462,s.decision==='declined'?decisionDate+' · No category shared':s.removed?decisionDate+' · Credit retained':s.category+' · '+decisionDate,14,400,p.soft);if(s.decision==='accepted')txt(44,486,linkLabel,13,500,p.olive);icon(324,447,'arrow',20);hit(24,409,342,115,'go:receipt','Open decision receipt')}
      if(s.priorReceipt&&s.decision!=='pending')txt(25,529,'Earlier receipt · Dec 8 · Category only',13,400,p.soft);
      section(554,'Study linkage');box(24,593,342,74);item(600,s.historyLink?'Linkage enabled':'Linkage off',s.historyLink?'Within this study only':'Separate permission for research','layers','go:linkage');
      if(s.historyLink&&s.decision==='accepted'&&!s.offerLinked&&!s.removed&&!s.priorReceipt)secondary(687,'Preview a new linked offer','nextOffer');nav('history');
    } else if(key==='privacy'){
      title('Privacy',104);lines(24,157,['Manage source access and research permissions.'],14,20);
      section(218,'Source access');box(24,256,342,120);item(262,s.linked?'Pilot merchant linked':'No linked source',s.linked?'New eligible offers are allowed':'Verification required','store',s.linked?'unlink':'go:verify');line(44,331,302);txt(44,345,s.linked?'Disconnect source':'Connect a source',14,600,p.olive);hit(24,329,342,45,s.linked?'unlink':'go:verify',s.linked?'Disconnect source':'Connect a source');
      section(414,'Research permissions');box(24,450,342,139);item(453,'Study linkage',s.historyLink?'Enabled for future approvals':'Off by default','layers','go:linkage');line(44,518,302);item(523,'Contribution removal',s.decision==='accepted'&&!s.removed?'One shared category':'No active category','lock','go:remove');
      box(24,623,342,74,p.tint);item(630,'Shortcuts','Optional, on this device','bell','go:reminders');nav('privacy');
    } else if(key==='reminders'){
      back('Privacy','go:privacy');title('Purchase reminders');lines(24,185,['Choose how you want a local reminder.','Rewards and inbox access work either way.']);
      box(24,264,342,134,p.teal,p.teal);icon(43,286,'bell',27,p.mint);if(s.manualRan){txt(44,321,'Check in with Molterra',21,600,p.white);txt(44,351,'when you have a moment.',18,450,p.mint)}else{txt(44,332,'Show Molterra Reminder',20,600,p.white);txt(44,364,'Built in to the app. No setup.',14,450,p.mint)}
      section(442,'Optional automation');lines(24,479,['On a supported iPhone, a team-prepared','shortcut can react to a selected merchant’s','notification and show a generic reminder.']);
      txt(24,594,s.permission?'iOS 27 · verified template required':'Merchant alerts are disabled.',14,550,p.olive);
      primary(636,s.permission?'Preview Apple handoff':'Try the manual reminder',s.permission?'go:handoff':'manual');secondary(702,'Try built-in reminder','manual');nav('privacy');
    } else if(key==='handoff'){
      back('Purchase reminders','go:reminders');title('Continue in Shortcuts');lines(24,185,['The iPhone opens Apple’s template preview.','The next confirmation belongs to Apple.']);
      expl(269,'device','On the participant’s iPhone',['Review the prepared action and trigger.','Enable the automation if Apple asks.']);section(458,'Template under test');lines(24,495,['One approved merchant app.','One local, generic reminder.','No notification text is sent to Molterra.']);lines(24,626,['This prototype stops at the handoff.','A physical-device import is still required.'],14,22);
      primary(728,'Back to reminders','go:reminders');
    } else if(key==='linkage'){
      back('Your history','go:history');title('Study linkage');lines(24,184,['Optional permission for repeat-purchase','research within this study.'],16,23);
      box(24,265,342,131,p.teal,p.teal);icon(43,283,'layers',26,p.mint);txt(44,329,s.historyLink?'Linkage enabled':'Linkage is off',24,600,p.white);txt(44,362,'Proposed study terms · v2',14,500,p.mint);
      lines(24,437,['Allow Molterra to link future accepted','categories in this study for 30 days after','each approval. This helps researchers','understand repeat purchases.'],16,24);
      lines(24,562,['Prior categories stay outside this view.','Any new linked offer must show these terms.','The simulated reward is the same.'],14,22);
      primary(678,s.historyLink?'Turn off study linkage':'Allow future linkage',s.historyLink?'linkOff':'linkOn');secondary(747,'Back to history','go:history');
    } else if(key==='exception'){
      back('Offer inbox','go:inbox');title(s.expired?'Offer expired':'You’re offline');
      expl(221,s.expired?'clock':'device',s.expired?'This offer has closed':'Decision not submitted',s.expired?['The deadline was Dec 9 at 4:00 PM.','No category or credit was recorded.']:['Reconnect to check availability before','submitting your decision.']);
      primary(475,s.expired?'Back to inbox':'Simulate reconnection',s.expired?'go:inbox':'reconnect');
    } else if(key==='remove'){
      back('Privacy','go:privacy');title('Contribution removal');
      const active=s.decision==='accepted'&&!s.removed;
      expl(221,'lock',active?'Remove the shared category?':'No active category',active?['Your research category will be removed.','The simulated credit stays in your ledger.']:['There is no shared category to remove.']);
      if(active){lines(24,412,['This design requires deletion to reach every','authorized copy. Production needs a verified','erasure workflow before this can ship.'],14,22);primary(567,'Simulate category removal','remove')}
      secondary(653,'Back to Privacy','go:privacy');
    }
    rect(144,832,102,4,p.ink,2);return a;
  }
  const esc=s=>String(s).replace(/[<>&"']/g,c=>({'<':'&lt;','>':'&gt;','&':'&amp;','"':'&quot;',"'":'&apos;'}[c]));
  function svg(key,s,interactive=false) {
    const sections={
      start:[[220,'Invitation'],[426,'Reward'],[690,'Participation'],[830,'Actions']],
      verify:[[244,'Introduction'],[405,'Source'],[571,'Verification'],[730,'Disconnect'],[830,'Actions']],
      inbox:[[210,'Introduction'],[480,'Offer'],[640,'Source'],[751,'Shortcuts']],
      review:[[240,'Introduction'],[352,'Category options'],[650,'Sharing terms'],[830,'Decision']],
      receipt:[[193,'Introduction'],[420,'Credit'],[670,'Decision receipt'],[751,'Actions']],
      history:[[200,'Introduction'],[350,'Balance'],[550,'Contributions'],[750,'Study permissions']],
      privacy:[[199,'Introduction'],[394,'Source controls'],[611,'Study controls'],[750,'Shortcuts']],
      reminders:[[250,'Introduction'],[410,'Built-in reminder'],[626,'Optional automation'],[751,'Actions']],
      linkage:[[245,'Introduction'],[408,'Permission state'],[657,'Study terms'],[829,'Actions']],
      handoff:[[250,'Introduction'],[432,'Apple handoff'],[700,'Template'],[830,'Actions']],
      exception:[[207,'Introduction'],[450,'Availability'],[830,'Recovery']],
      remove:[[204,'Introduction'],[547,'Removal details'],[830,'Actions']]
    };
    let group='',groups=0;
    const slug=v=>String(v).toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/-$/,'');
    const band=o=>o.y<42?'System status':o.y<74?'Brand':o.y>=830?'Home indicator':(sections[key].find(e=>o.y<e[0])||[0,'Navigation'])[1];
    const draw=o=>{
       if(o.t==='r')return '<rect x="'+o.x+'" y="'+o.y+'" width="'+o.w+'" height="'+o.h+'" rx="'+o.rad+'" fill="'+o.fill+'"'+(o.stroke?' stroke="'+o.stroke+'"':'')+'/>';
       if(o.t==='t')return '<text x="'+o.x+'" y="'+(o.y+o.size*.83)+'" fill="'+o.color+'" font-family="Inter, Arial, sans-serif" font-size="'+o.size+'" font-weight="'+o.weight+'">'+esc(o.v)+'</text>';
       if(o.t==='i')return '<g transform="translate('+o.x+' '+o.y+') scale('+o.size/24+')" fill="none" stroke="'+o.color+'" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"><path d="'+icons[o.key]+'"/></g>';
       return interactive?'<g role="button" tabindex="0" aria-label="'+esc(o.label)+'" data-action="'+esc(o.act)+'"><title>'+esc(o.label)+'</title><rect x="'+o.x+'" y="'+o.y+'" width="'+o.w+'" height="'+o.h+'" rx="8" fill="transparent"/></g>':'';
    };
    const nodes=screen(key,s).map((o,i)=>{
      const element=draw(o);if(!element)return '';
      const name=i===0?'Canvas':band(o);
      if(group===name)return element;
      const closing=group?'</g>':'';group=name;groups++;
      return closing+'<g id="'+key+'-'+slug(name)+'-'+groups+'" aria-label="'+esc(name)+'">'+element;
    }).join('')+'</g>';
    return '<svg xmlns="http://www.w3.org/2000/svg" width="'+W+'" height="'+H+'" viewBox="0 0 '+W+' '+H+'" role="'+(interactive?'group':'img')+'" aria-label="'+esc(names[key])+'"><title>'+esc(names[key])+'</title>'+nodes+'</svg>';
  }
  return {p,W,H,categories,initial,previewState,names,order,icons,screen,svg};
})();
