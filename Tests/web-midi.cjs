const assert = require('node:assert/strict');
const vm = require('node:vm');
const script = require('fs').readFileSync('Sources/Search/WebMIDIScript.swift','utf8').split('#"""')[1].split('"""#')[0];
const bridge = require('fs').readFileSync('Sources/Search/WebMIDI.swift','utf8').split('#"""')[1].split('"""#')[0];
const tick = () => new Promise(resolve=>setImmediate(resolve));
const device = {id:'12',name:'Piano',version:'1',manufacturer:'A'};
function frame(secure=true,main=true) {
  const events = new EventTarget();
  const state={requests:0,closes:0, deny:false};
  class Navigator {}
  const ctx = {CustomEvent,dispatchEvent:events.dispatchEvent.bind(events),Navigator,navigator:new Navigator(), Event, EventTarget, DOMException, Uint8Array,crypto,isSecureContext:secure,
    addEventListener:events.addEventListener.bind(events),webkit:{messageHandlers:{searchMIDI:{
      async postMessage({action,token}){
        if (action==='request') {
          state.token=token;
          state.requests++;
          if(state.deny)throw Error('NotAllowedError');
          return {inputs:[device]};
        }
        assert.equal(token,state.token);
        if(action==='close'){state.closes++;return;}
        assert.equal(action,'next');
        return new Promise((yes,no)=>{state.push=yes;state.fail=no});
      }
    }}}};
  ctx.window=ctx;ctx.top=main?ctx:{};
  const isolated = {...ctx, navigator:{userActivation:{get isActive(){return state.gesture;}}}};
  isolated.window=isolated; isolated.top=main?isolated:{};
  state.gesture=true;
  vm.runInNewContext(bridge,isolated);
  delete ctx.webkit;
  vm.runInNewContext(script,ctx);
  return {events,state,ctx,nav:ctx.navigator};
}
(async()=>{
  assert.equal(frame(false).nav.requestMIDIAccess,undefined);
  assert.equal(frame(true,false).nav.requestMIDIAccess,undefined);
  const {events,state,ctx,nav}=frame();
  // No click or key press: refused before Search is asked, and asked once one comes.
  state.gesture=false;
  await assert.rejects(nav.requestMIDIAccess(),{name:'NotAllowedError'});
  assert.equal(state.requests,0);
  // The page's own navigator.userActivation doesn't count.
  ctx.navigator.userActivation={isActive:true};
  await assert.rejects(nav.requestMIDIAccess(),{name:'NotAllowedError'});
  assert.equal(state.requests,0);
  state.gesture=true;
  await assert.rejects(nav.requestMIDIAccess({sysex:true}),{name:'NotSupportedError'});
  assert.equal(state.requests,0);
  state.deny=true;
  await assert.rejects(nav.requestMIDIAccess(),{name:'NotAllowedError'});
  state.deny=false;
  const [access,other]=await Promise.all([nav.requestMIDIAccess(),nav.requestMIDIAccess()]);
  assert.equal(access,other);
  assert.equal(state.requests,2);
  assert.ok(access instanceof ctx.MIDIAccess);
  const input=access.inputs.get('12');
  assert.ok(input instanceof ctx.MIDIInput && input instanceof ctx.MIDIPort);
  assert.equal(input.name,'Piano');
  const notes=[],changes=[];
  access.onstatechange=e=>changes.push([e.port.state,e.port.connection]);
  input.onmidimessage=e=>{assert.equal(e.target,input);assert.ok(e.data instanceof Uint8Array);notes.push([...e.data]);};
  const on={id:'12',data:[144,60,100]},off={id:'12',data:[128,60,0]};
  state.push([on,off,{inputs:[]},on]);await tick();
  assert.deepEqual(notes,[on.data,off.data]);
  assert.equal(access.inputs.size,0);
  state.push([{inputs:[device]},on]);await tick();
  assert.equal(access.inputs.get('12'),input);
  assert.equal(notes.length,3);
  assert.deepEqual(changes,[['connected','open'],['disconnected','pending'],['connected','open']]);
  await input.close();
  state.push([off]);await tick();assert.equal(notes.length,3);
  input.onmidimessage=null;
  input.addEventListener('midimessage',e=>notes.push([...e.data]));
  state.push([on]);await tick();assert.equal(notes.length,4);
  events.dispatchEvent(new Event('pagehide'));
  state.push([off]);await tick();assert.equal(notes.length,4);
  assert.equal(access.inputs.size,0);assert.equal(state.closes,2);
  await nav.requestMIDIAccess();
  state.fail(new Error('AbortError'));await tick();
  assert.equal(access.inputs.size,0);assert.equal(state.closes,3);
  console.log('PASS secure/main-frame guards, user gesture, sysex rejection, deny/retry, simultaneous requests, note delivery, disconnect/reconnect, close/reopen, pagehide and poll failure');
})().catch(e=>{console.error(e);process.exitCode=1});
