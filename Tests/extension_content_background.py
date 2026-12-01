#!/usr/bin/env python3
"""Content-only hosts needed by background/optional APIs stay eager.
Uses loopback only, copied hidden app, and disposable extension packages.
--diagnose-background-routing additionally asserts DNR/webRequest handling of
worker fetch; these two checks also fail on upstream 9564bb02, whose fetch
proxy bypasses WebKit's network hooks. They are diagnostic, not new regressions.
"""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import split_view as sv

sv.use('extension-content-background')
work = Path(tempfile.mkdtemp(prefix='search-content-background-'))
bundle = 'com.officecommun.search.contentbackground'

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b'background-ok'
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Set-Cookie', 'review2=ok; Path=/; SameSite=Lax')
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *_): pass

def wait(check):
    end=time.monotonic()+15
    while time.monotonic()<end:
        value=check()
        if value:return value
        time.sleep(.1)
    raise AssertionError('condition did not become true')

def main():
    t=sv.T()
    server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    url=f'http://127.0.0.1:{server.server_port}'
    app=work/'Search.app'
    shutil.copytree(sv.APP,app,symlinks=True)
    plist=str(app/'Contents/Info.plist')
    subprocess.run(['/usr/libexec/PlistBuddy','-c',f'Set :CFBundleIdentifier {bundle}',plist],check=True)
    subprocess.run(['codesign','-f','-s','-','--deep',str(app)],check=True,capture_output=True)
    sv.APP=str(app)
    try:
        sv.setup();sv.launch()
        for label, extra in [
            ('worker-fetch',{'background':{'service_worker':'worker.js'}}),
            ('popup-fetch',{'action':{'default_popup':'page.html'}}),
            ('optional-cookies',{'optional_permissions':['cookies']}),
            ('optional-request',{'optional_permissions':['webRequest']}),
            ('optional-dnr',{'optional_permissions':['declarativeNetRequestWithHostAccess']}),
            ('worker-apis',{'background':{'service_worker':'worker.js'},
                            'permissions':['cookies','webRequest','declarativeNetRequest']}),
        ]:
            folder=work/label;folder.mkdir()
            manifest={'manifest_version':3,'name':label,'version':'1',
                      'content_scripts':[{'matches':['http://127.0.0.1/*','https://unvisited.invalid/*'],
                                          'js':['content.js']}],**extra}
            (folder/'manifest.json').write_text(json.dumps(manifest))
            (folder/'content.js').write_text('void 0')
            (folder/'page.html').write_text('<!doctype html><title>background APIs</title>')
            (folder/'worker.js').write_text('''
let requests=0;
try { chrome.webRequest.onBeforeRequest.addListener(() => { requests++; }, {urls:['http://127.0.0.1/*']}); } catch (_) {}
chrome.runtime.onMessage.addListener((message,sender,reply)=>{
  (async()=>{
    try {
      if(message.rules) {
        await chrome.declarativeNetRequest.updateDynamicRules({removeRuleIds:[3001],addRules:[{
          id:3001,priority:1,action:{type:'block'},condition:{urlFilter:'/denied',resourceTypes:['xmlhttprequest']}}]});
      }
      const response=await fetch(message.url,{credentials:'include'});
      const text=await response.text();
      let cookie=null;
      if(message.cookies) cookie=await chrome.cookies.get({url:message.url,name:'review2'});
      reply({text,cookie,requests});
    } catch(e) {reply({error:String(e),requests});}
  })(); return true;
});
''')
            sv.cmd({'do':'ext-folder','path':str(folder),'yes':True})
            ext=wait(lambda: next((x for x in sv.cmd({'do':'extensions'})['extensions'] if x['name']==label and x['loaded']),None))
            eid=ext['id']
            sites=sv.cmd({'do':'ext-sites','id':eid})['granted']
            t.ok(label+': unvisited content hosts are granted before a site opens',
                 'http://127.0.0.1/*' in sites and 'https://unvisited.invalid/*' in sites,sites)
            if 'background' in extra:
                page=sv.cmd({'do':'ext-page','id':eid,'path':'page.html'})['id']
                wait(lambda:sv.ev(page,"document.readyState==='complete' && typeof chrome !== 'undefined'"))
                def message(data):
                    sv.ev(page,f"window.answer=null;chrome.runtime.sendMessage({json.dumps(data)},x=>window.answer=x);void 0")
                    return wait(lambda:sv.ev(page,'window.answer'))
                result=message({'url':url+'/allowed','cookies':label=='worker-apis'})
                t.ok(label+': background fetch works without a site tab',result.get('text')=='background-ok',result)
                if label=='worker-apis':
                    t.ok('cookies can read the unvisited host',(result.get('cookie') or {}).get('value')=='ok',result)
                    blocked=message({'url':url+'/denied','rules':True})
                    if '--diagnose-background-routing' in sys.argv:
                        t.ok('webRequest observes the background request',result.get('requests',0)>0,result)
                        t.ok('DNR blocks the background request on an unvisited host','error' in blocked,blocked)
                    else:
                        print('Background routing diagnostics (also fail upstream): '+json.dumps({
                            'webRequestObserved':result.get('requests',0)>0,'DNRBlocked':'error' in blocked}),flush=True)
                sv.sp('close',id=page)
            sv.cmd({'do':'ext-remove','id':eid})
            wait(lambda:not any(x['id']==eid for x in sv.cmd({'do':'extensions'})['extensions']))
        counts=sv.cmd({'do':'content-sites'})
        t.ok('eager-only contexts leave no automatic grants',counts['automatic']==0,counts)
    finally:
        t.done();sv.finish();server.shutdown();shutil.rmtree(work,ignore_errors=True)
        for kind in ['WebKit','Caches','HTTPStorages']:
            path=Path.home()/'Library'/kind/bundle
            if path.is_dir():shutil.rmtree(path)
            (Path.home()/'Library'/kind/(bundle+'.binarycookies')).unlink(missing_ok=True)
    return int(bool(t.failed))

if __name__=='__main__':raise SystemExit(main())
