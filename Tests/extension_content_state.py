#!/usr/bin/env python3
"""Repeated tab/panel/PiP lifetimes: bounded grant/owner state and footprint.
The fixtures and HTTP server are local; every browser profile is disposable.
"""
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import split_view as sv
sv.use('extension-content-state')
work=Path(tempfile.mkdtemp(prefix='search-content-state-'))
bundle='com.officecommun.search.contentstate'
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        b=b'<!doctype html><html><head><script>window.atStart=document.documentElement.dataset.injected</script></head><body>state fixture</body></html>'
        self.send_response(200);self.send_header('Content-Length',str(len(b)));self.send_header('Content-Type','text/html');self.end_headers();self.wfile.write(b)
    def log_message(self,*_):pass

def wait(check):
    end=time.monotonic()+12
    while time.monotonic()<end:
        v=check()
        if v:return v
        time.sleep(.05)
    raise AssertionError('condition did not become true')
def footprint():
    pid,=sv.pids()
    out=subprocess.check_output(['footprint','-f','bytes','--noCategories','-p',pid],text=True)
    return round(int(re.search(r'phys_footprint:\s*(\d+)',out)[1])/1048576,1)

def main():
    t=sv.T();samples=[]
    server=ThreadingHTTPServer(('127.0.0.1',0),H);threading.Thread(target=server.serve_forever,daemon=True).start()
    A=f'http://127.0.0.1:{server.server_port}';B=A.replace('127.0.0.1','localhost')
    app=work/'Search.app';shutil.copytree(sv.APP,app,symlinks=True)
    subprocess.run(['/usr/libexec/PlistBuddy','-c',f'Set :CFBundleIdentifier {bundle}',str(app/'Contents/Info.plist')],check=True)
    subprocess.run(['codesign','-f','-s','-','--deep',str(app)],check=True,capture_output=True);sv.APP=str(app)
    ext=work/'fixture';ext.mkdir()
    (ext/'manifest.json').write_text(json.dumps({'manifest_version':3,'name':'Lifecycle fixture','version':'1',
        'content_scripts':[{'matches':['http://127.0.0.1/*','http://localhost/*']+[f'https://site{x}.invalid/*' for x in range(64)],
                            'js':['content.js'],'run_at':'document_start','all_frames':True}]}))
    (ext/'content.js').write_text('/*'+'x'*131072+'*/\n'+'document.documentElement.dataset.injected="yes";')
    try:
        sv.setup();sv.launch()
        neutral=sv.sp('open',url='about:blank')['resultID']
        sv.cmd({'do':'ext-folder','path':str(ext),'yes':True})
        eid=wait(lambda:next((x['id'] for x in sv.cmd({'do':'extensions'})['extensions'] if x['loaded']),None))
        for n in range(12):
            sv.cmd({'do':'content-sites','missingKey':bool(n%2)})
            tab=sv.sp('open',url=A+f'/doc?cycle={n}')['resultID']
            wait(lambda:sv.ev(tab,'window.atStart')=='yes')
            sv.cmd({'do':'sidepanel','action':'site','url':B+f'/panel?cycle={n}'})
            def panel(js):return sv.cmd({'do':'sidepanel','action':'eval','js':js}).get('value')
            wait(lambda:panel('window.atStart')=='yes')
            sv.cmd({'do':'meetpip','action':'fixture'})
            def pip(js):return sv.cmd({'do':'meetpip','action':'eval','js':js}).get('value')
            wait(lambda:pip("document.readyState === 'complete' && document.body?.textContent === 'fixture'") is True)
            pip(f'(()=>{{const f=document.createElement("iframe");f.src={json.dumps(B+"/pip")};document.body.appendChild(f);}})();void 0')
            wait(lambda:sv.cmd({'do':'content-sites'})['frames']>=4)
            sv.sp('close',id=tab)
            sv.cmd({'do':'sidepanel','action':'close'})
            sv.cmd({'do':'meetpip','action':'close'})
            wait(lambda:sv.cmd({'do':'ext-sites','id':eid})['granted']==[])
            state=sv.cmd({'do':'content-sites'})
            t.ok(f'cycle {n}: temporary grants, pending entries and auxiliary owners return to zero',
                 state['automatic']==0 and state['pending']==0 and state['auxiliary']==0 and state['independent']==0,state)
            samples.append({'cycle':n,'MiB':footprint(),'state':state})
            if n%4==3:
                sv.cmd({'do':'ext-enable','id':eid,'on':False})
                off=sv.cmd({'do':'content-sites'})
                t.ok(f'cycle {n}: disable clears all frame ownership',off['owners']==0 and off['automatic']==0,off)
                sv.cmd({'do':'ext-enable','id':eid,'on':True})
                wait(lambda:any(x['id']==eid and x['loaded'] for x in sv.cmd({'do':'extensions'})['extensions']))
        sv.cmd({'do':'ext-remove','id':eid})
        wait(lambda:not sv.cmd({'do':'extensions'})['extensions'])
        final=sv.cmd({'do':'content-sites'})
        t.ok('uninstall leaves no tracked frames or grants',all(final[k]==0 for k in ['owners','frames','pending','automatic','independent','auxiliary']),final)
        print(json.dumps({'samples':samples,'final':final},indent=2),flush=True)
    finally:
        t.done();sv.finish();server.shutdown();shutil.rmtree(work,ignore_errors=True)
        for kind in ['WebKit','Caches','HTTPStorages']:
            p=Path.home()/'Library'/kind/bundle
            if p.is_dir():shutil.rmtree(p)
            (Path.home()/'Library'/kind/(bundle+'.binarycookies')).unlink(missing_ok=True)
    return int(bool(t.failed))
if __name__=='__main__':raise SystemExit(main())
