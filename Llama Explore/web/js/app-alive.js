// =====================================================================
//  Telling the control server that the app is open   (the same in both apps)
//
//  The app's control server stops when its window closes (see "Is the app
//  still open?" in server/Server.ps1). So the page says "hello" every
//  5 seconds, and says when its window closes.
// =====================================================================

import { controlFetch, callControl } from './api.js';

const HELLO_EVERY = 5000;   // milliseconds

export function keepAppAlive() {
  const sayHello = () => callControl('/api/hello').catch(() => {});
  sayHello();
  setInterval(sayHello, HELLO_EVERY);

  // "keepalive" lets the request finish even though the page is going away
  addEventListener('pagehide', () => {
    controlFetch('/api/closing', undefined, { keepalive: true });
  });
}
