#!/usr/bin/env python3
"""Music-pin states through the app and a local, digitally silent WAV.

Build first. No remote music service, credentials, or audible audio.
The unit tests render the glyph and press the actual speaker button; this
probe checks that the same state comes from real WebKit playback and mute.
"""
import sys,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import split_view as sv

sv.use("music-notes")
t=sv.T()
SILENT="""(function () {
  var r=8000,n=r*90,b=new ArrayBuffer(44+n*2),d=new DataView(b);
  function s(o,t){ for(var i=0;i<t.length;i++)d.setUint8(o+i,t.charCodeAt(i)); }
  s(0,'RIFF');d.setUint32(4,36+n*2,true);s(8,'WAVEfmt ');
  d.setUint32(16,16,true);d.setUint16(20,1,true);d.setUint16(22,1,true);
  d.setUint32(24,r,true);d.setUint32(28,r*2,true);d.setUint16(32,2,true);
  d.setUint16(34,16,true);s(36,'data');d.setUint32(40,n*2,true);
  for(var i=0;i<n;i++) { d.setInt16(44+i*2,0,true); }
  for(var i=0;i<n;i++) { if(d.getInt16(44+i*2,true)!==0) throw 'not silent'; }
  var a=document.createElement('audio');a.id='music-silent';a.src=URL.createObjectURL(new Blob([b],{type:'audio/wav'}));
  document.body.appendChild(a);a.play().catch(function(){});return 1;
})()"""

def mark(id): return sv.cmd({"do":"musicnote","id":id})
def setting(on): return sv.cmd({"do":"settings","set":"pins.musicNotes","value":on})
def until(check,within=15):
    end=time.time()+within
    while time.time()<end:
        if check():return True
        time.sleep(0.35)
    return False

def fixture(pinned=True,path="music-note-fixture"):
    id=sv.page(path)
    sv.cmd({"do":"select","id":id})
    sv.cmd({"do":"wait","id":id,"seconds":5})
    if pinned:sv.cmd({"do":"pin","id":id})
    sv.ev(id,SILENT)
    t.ok("real silent WebKit stream starts",until(lambda:mark(id)["noisy"]),mark(id))
    return id

try:
    sv.setup(sidebar=True,**{"test.musicPinFixture":True,"float.leave":False})
    sv.launch()
    a=fixture()
    t.ok("default: classic speaker, no note",mark(a)["speaker"] and not mark(a)["note"],mark(a))
    setting(True)
    t.ok("audible pinned music fixture: note",mark(a)["note"],mark(a))
    t.ok("visible music tab: no background player row",not mark(a)["playerNote"],mark(a))
    b=fixture(False)
    t.ok("switch away: notes move from pin to its background player",until(lambda:mark(a)["playerNote"] and not mark(a)["note"]),mark(a))
    t.ok("unpinned audio keeps its tab speaker",mark(b)["speaker"] and not mark(b)["note"] and not mark(b)["playerNote"],mark(b))
    quiet=sv.page("quiet")
    sv.cmd({"do":"select","id":quiet})
    t.ok("two background players, including an unpinned music tab",until(lambda:mark(a)["playerNote"] and mark(b)["playerNote"]), (mark(a),mark(b)))
    t.ok("the unpinned tab still has no pin animation",not mark(b)["note"],mark(b))
    setting(False)
    t.ok("setting off removes both player decorations",not mark(a)["playerNote"] and not mark(b)["playerNote"],(mark(a),mark(b)))
    setting(True)
    p=sv.cmd({"do":"player","act":"still"})
    t.ok("pause from footer player leaves that row, without notes",until(lambda:mark(b)["stilled"] and not mark(b)["playerNote"]),mark(b))
    t.ok("other music row continues",mark(a)["playerNote"],mark(a))
    sv.cmd({"do":"player","act":"play"})
    t.ok("resume from footer restores its notes",until(lambda:mark(b)["playerNote"]),mark(b))
    sv.cmd({"do":"pin","id":b})
    t.ok("no duplicate animation on pinned background music",mark(a)["playerNote"] and mark(b)["playerNote"] and not mark(a)["note"] and not mark(b)["note"],(mark(a),mark(b)))
    sv.cmd({"do":"settings","set":"tabs.layout","value":"icons"})
    t.ok("icons-only: no mini-player, pins keep their notes",until(lambda:mark(a)["note"] and mark(b)["note"] and not mark(a)["playerNote"] and not mark(b)["playerNote"]),(mark(a),mark(b)))
    sv.cmd({"do":"settings","set":"tabs.layout","value":"left"})
    sv.cmd({"do":"select","id":b})
    t.ok("visible favorite has notes at its pin again",until(lambda:mark(a)["playerNote"] and mark(b)["note"] and not mark(b)["playerNote"]),(mark(a),mark(b)))
    sv.cmd({"do":"mute","id":a})
    t.ok("muting one restores only its speaker; its player decoration stops",mark(a)["muted"] and mark(a)["speaker"] and not mark(a)["note"] and not mark(a)["playerNote"] and mark(b)["note"],(mark(a),mark(b)))
    sv.ev(b,"document.getElementById('music-silent').pause();1")
    t.ok("paused stream loses note",until(lambda:not mark(b)["noisy"] and not mark(b)["note"] and not mark(b)["playerNote"]),mark(b))
    setting(False)
    t.ok("disabled: no notes",not mark(a)["note"] and not mark(b)["note"],(mark(a),mark(b)))
finally:
    t.done();sv.finish()
sys.exit(1 if t.failed else 0)
