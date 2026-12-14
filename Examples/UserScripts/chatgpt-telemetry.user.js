// ==UserScript==
// @name         ChatGPT local telemetry responses
// @description  Answer two telemetry POSTs locally when a filter list blocks them.
// @match        https://chatgpt.com/*
// @run-at       document-start
// @inject-into  page
// @noframes
// ==/UserScript==
(() => {
  'use strict';
  const site = 'https://chatgpt.com';
  if (location.origin !== site || window !== window.top) return;

  // Some lists pair a block with a noopjson redirect. A block on its own
  // rejects fetch, so the page may try again. Only install this script if
  // you want these two requests handled locally even when Shield is paused.
  function telemetry(input, init) {
    const request = input instanceof Request;
    const method = init?.method ?? (request ? input.method : 'GET');
    if (typeof method !== 'string' || method.toUpperCase() !== 'POST') return false;
    if (!request && typeof input !== 'string' && !(input instanceof URL)) return false;

    let url;
    try {
      url = new URL(request ? input.url : input, document.baseURI);
    } catch {
      return false;
    }
    if (url.origin !== site || url.username || url.password) return false;
    return url.pathname === '/ces/statsc/flush' ||
      (url.pathname === '/ces/v1/rgstr' && url.search.startsWith('?k=client-'));
  }

  const original = window.fetch;
  window.fetch = function fetch(input, init) {
    if (!telemetry(input, init)) return Reflect.apply(original, this, arguments);
    const signal = init?.signal !== undefined ? init.signal : input instanceof Request ? input.signal : null;
    if (signal?.aborted) return Promise.reject(signal.reason);
    return Promise.resolve(Response.json({}));
  };
})();
