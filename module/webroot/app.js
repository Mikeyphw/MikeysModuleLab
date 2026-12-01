'use strict';
(() => {
 const $ = id => document.getElementById(id);
 const base = '/system/bin/sh /data/adb/modules/mikeysmodulelab/control.sh ';
 const allowed = new Set(['ui-status','youtube on','youtube off','bridge on','bridge off','debug on','debug off','all on','all off','ui-bridge','ui-logs youtube','ui-logs bridge']);
 const ids = ['youtube','bridge','debug','allon','alloff','inspect','ytlog','bridgelog'];
 let state = null, busy = false, seq = 0, wasHidden = document.hidden;
 function exec(action) {
   if (!allowed.has(action)) return Promise.reject(new Error('Unsupported action'));
   if (!window.ksu || typeof window.ksu.exec !== 'function') return Promise.reject(new Error('Open this page in a compatible root-manager WebUI and allow shell access.'));
   return new Promise((resolve,reject) => {
     const name = '__modulelab_cb_' + (++seq);
     const timer = setTimeout(() => { delete window[name]; reject(new Error('Root command timed out. Refresh before retrying.')); }, 20000);
     function done(err,out,stderr) { clearTimeout(timer); delete window[name]; if (Number(err) === 0) resolve(String(out ?? '')); else reject(new Error(String(stderr || out || ('Root command failed ('+err+')')).slice(0,1200))); }
     window[name] = done;
     try { window.ksu.exec(base + action, '{}', name); } catch (e) { clearTimeout(timer); delete window[name]; reject(e); }
   });
 }
 function parse(raw) {
   const fields = Object.create(null);
   for (const line of raw.trim().split(/\r?\n/)) { const match = /^([a-z]+)=([A-Za-z0-9,.-]+)$/.exec(line); if (!match || Object.hasOwn(fields,match[1])) throw new Error('Invalid controller status'); fields[match[1]]=match[2]; }
   const rules={settings:/^[01]{2}$/,valid:/^[01]$/,parent:/^[01]$/,debug:/^[01]$/,renderer:/^(skiagl|skiavk|unset|other|unknown)$/,running:/^(yes|no|unknown)$/,pids:/^(none|[1-9][0-9]*(,[1-9][0-9]*)*)$/,processcount:/^(0|[1-9][0-9]*)$/,boot:/^[01]$/,version:/^(unknown|[0-9]+\.[0-9]+\.[0-9]+(?:[.-][A-Za-z0-9]+)*)$/};
   if (Object.keys(fields).length!==Object.keys(rules).length || Object.entries(rules).some(([k,r])=>!r.test(fields[k]||''))) throw new Error('Invalid controller status');
   const count=Number(fields.processcount), pids=fields.pids==='none'?[]:fields.pids.split(',');
   if(count!==pids.length || new Set(pids).size!==count || (fields.running==='yes')!==(count>0)) throw new Error('Inconsistent process status');
   return fields;
 }
 function controls() { for (const id of ids) $(id).disabled = busy || !state || (['youtube','bridge','debug','allon','alloff'].includes(id) && state.parent !== '1'); $('refresh').disabled=busy; }
 function render() {
   $('version').textContent=state.version==='unknown'?'ROOT TOOLKIT':'ROOT TOOLKIT · '+state.version;
   $('count').textContent = (Number(state.settings[0])+Number(state.settings[1]))+' / 2';
   $('youtube').setAttribute('aria-checked',String(state.settings[0]==='1'));
   $('bridge').setAttribute('aria-checked',String(state.settings[1]==='1'));
   $('debug').setAttribute('aria-checked',String(state.debug==='1'));
   $('renderer').textContent=({skiagl:'OpenGL',skiavk:'Vulkan',unset:'System default',other:'Other',unknown:'Unknown'})[state.renderer];
   $('running').textContent=({yes:'Running',no:'Not running',unknown:'Unknown'})[state.running];
   $('pids').textContent=state.running==='unknown'?'Detection unavailable':state.running==='no'?'No processes':state.processcount+' · PID '+state.pids.split(',').join(', ');
   $('status').textContent=state.valid==='0'?'Invalid settings: disabled for safety. Use Enable all or Disable all to repair.':state.parent==='0'?'Parent module disabled or pending removal. Enable it and reboot.':state.boot==='0'?'Android is still booting.': 'Configuration loaded · runtime changes reconcile in background.';
 }
 async function refresh() { state=parse(await exec('ui-status')); render(); }
 async function run(action,detail) {
   if(busy) return; busy=true; controls(); $('status').textContent=action?'Applying request…':'Refreshing…';
   try {
     let actionError=null;
     if(action){try {const result=await exec(action); if(detail){$('detailtitle').textContent=detail;$('output').textContent=result||'No output.';$('details').hidden=false;}} catch(e){actionError=e;}}
     try {await refresh();} catch(e){if(actionError) throw new Error(String(actionError.message||actionError)+'; refresh failed: '+String(e.message||e)); throw e;}
     if(actionError) $('status').textContent=String(actionError.message||actionError);
   } catch(e){state=null;$('count').textContent='— / 2';$('running').textContent='Unknown';$('pids').textContent='Status unavailable';$('renderer').textContent='Unknown';$('status').textContent=String(e.message||e);}
   finally {busy=false;controls();}
 }
 for(const id of ['youtube','bridge','debug']) $(id).addEventListener('click',()=>{if(state)run(id+' '+($(id).getAttribute('aria-checked')==='true'?'off':'on'));});
 $('allon').addEventListener('click',()=>run('all on'));$('alloff').addEventListener('click',()=>run('all off'));$('refresh').addEventListener('click',()=>run());
 $('inspect').addEventListener('click',()=>run('ui-bridge','Bridge inspection'));$('ytlog').addEventListener('click',()=>run('ui-logs youtube','YouTube logs'));$('bridgelog').addEventListener('click',()=>run('ui-logs bridge','Bridge logs'));$('close').addEventListener('click',()=>{$('details').hidden=true;});
 document.addEventListener('visibilitychange',()=>{const returned=wasHidden&&!document.hidden;wasHidden=document.hidden;if(returned&&!busy)run();});
 // No periodic root requests: background daemon owns process monitoring.
 run();
})();
