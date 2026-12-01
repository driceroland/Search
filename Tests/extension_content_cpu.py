#!/usr/bin/env python3
"""Navigation CPU with 30 synthetic content-only extensions, no external sites.
Usage: python3 Tests/extension_content_cpu.py /path/to/Search.app
Reports main-process CPU (proc_pid_rusage), wall time and idle CPU. Run builds
serially on the same machine without a compiler running. This is a stress
cohort for deferred grants, not a measurement of every third-party extension.
"""
import ctypes
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import split_view as sv

sv.use('extension-content-cpu')
work = Path(tempfile.mkdtemp(prefix='search-content-cpu-'))
bundle = 'com.officecommun.search.contentcpu'
libproc = ctypes.CDLL('/usr/lib/libproc.dylib')
# rusage_info CPU fields use Mach absolute ticks on macOS, including arm64.
class Timebase(ctypes.Structure):
    _fields_ = [('numer', ctypes.c_uint32), ('denom', ctypes.c_uint32)]
timebase = Timebase()
if ctypes.CDLL('/usr/lib/libSystem.B.dylib').mach_timebase_info(ctypes.byref(timebase)):
    raise OSError('mach_timebase_info failed')
tick_ms = timebase.numer / timebase.denom / 1e6

def cpu(pid):
    data = ctypes.create_string_buffer(256)
    if libproc.proc_pid_rusage(int(pid), 0, ctypes.byref(data)):
        raise OSError('proc_pid_rusage failed')
    values = (ctypes.c_uint64 * 2).from_buffer(data, 16)
    return sum(values) * tick_ms

def wait(check):
    end = time.monotonic() + 15
    while time.monotonic() < end:
        if check(): return
        time.sleep(.02)
    raise AssertionError('timed out')

try:
    app = work / 'Search.app'
    shutil.copytree(sys.argv[1], app, symlinks=True)
    plist = str(app / 'Contents/Info.plist')
    subprocess.run(['/usr/libexec/PlistBuddy', '-c', f'Set :CFBundleIdentifier {bundle}', plist], check=True)
    subprocess.run(['/usr/libexec/PlistBuddy', '-c', 'Delete :LSEnvironment', plist], capture_output=True)
    subprocess.run(['codesign', '-f', '-s', '-', '--deep', str(app)], check=True, capture_output=True)
    sv.APP = str(app)
    sv.setup()
    sv.launch()
    for index in range(30):
        folder = work / str(index)
        folder.mkdir()
        (folder / 'manifest.json').write_text(json.dumps({
            'manifest_version': 3, 'name': f'CPU fixture {index}', 'version': '1',
            'content_scripts': [{'matches': [f'https://site{n}.invalid/*' for n in range(16)]
                                + ['http://127.0.0.1/*', 'http://localhost/*'],
                                'js': ['content.js'], 'run_at': 'document_start', 'all_frames': True}]}))
        (folder / 'content.js').write_text(f'document.documentElement.dataset.cpuFixture{index} = "yes";')
        sv.cmd({'do': 'ext-folder', 'path': str(folder), 'yes': True})
    wait(lambda: sum(x['loaded'] for x in sv.cmd({'do': 'extensions'})['extensions']) == 30)
    tab = sv.sp('open', url=sv.BASE + '/warmup')['resultID']
    wait(lambda: sv.ev(tab, 'document.readyState') == 'complete')
    wait(lambda: sv.ev(tab, "Object.keys(document.documentElement.dataset).filter(x => x.startsWith('cpuFixture')).length") == 30)
    pid, = sv.pids()
    time.sleep(2)
    before = cpu(pid)
    time.sleep(2)
    idle = (cpu(pid) - before) / 2
    results = []
    for round_ in range(4):
        for cross in (False, True):
            start = time.monotonic()
            before = cpu(pid)
            for n in range(20):
                host = sv.BASE.replace('127.0.0.1', 'localhost') if cross and n % 2 else sv.BASE
                url = host + f'/nav-{round_}-{cross}-{n}'
                sv.cmd({'do': 'go', 'id': tab, 'url': url})
                wait(lambda: sv.ev(tab, 'location.href') == url and sv.ev(tab, 'document.readyState') == 'complete')
            results.append({'round': round_, 'cross_origin': cross, 'cpu_ms_per_navigation': (cpu(pid)-before)/20,
                            'wall_ms_per_navigation': (time.monotonic()-start)*1000/20})
    print(json.dumps({'extensions': 30, 'idle_cpu_ms_per_second': idle, 'samples': results}, indent=2), flush=True)
finally:
    sv.finish()
    shutil.rmtree(work, ignore_errors=True)
    for kind in ('WebKit', 'Caches', 'HTTPStorages'):
        shutil.rmtree(Path.home() / 'Library' / kind / bundle, ignore_errors=True)
