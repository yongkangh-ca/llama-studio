// =====================================================================
//  Telling the control server that this app is open
//
//  Llama Chat and Llama Explore share one control server. It keeps running
//  while either app is open and stops when both are closed (see "Which apps
//  are open" in server/Server.ps1). So each page says "hello" every 5 seconds,
//  and says when its window closes.
// =====================================================================

import { controlFetch, callControl } from './api.js';

const HELLO_EVERY = 5000;   // milliseconds

// appName: 'chat' or 'explore'
export function keepAppAlive(appName) {
  const sayHello = () => callControl('/api/hello', { app: appName }).catch(() => {});
  sayHello();
  setInterval(sayHello, HELLO_EVERY);

  // "keepalive" lets the request finish even though the page is going away
  addEventListener('pagehide', () => {
    controlFetch('/api/closing', JSON.stringify({ app: appName }), { keepalive: true });
  });
}
