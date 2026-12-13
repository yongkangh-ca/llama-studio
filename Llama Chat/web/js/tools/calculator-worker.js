// =====================================================================
//  The calculator's sandbox (used by calculator.js)
//
//  This file runs in its own background thread ("worker"): it cannot see
//  the page, your chats or your files. The control server sends it with a
//  strict security rule (Content-Security-Policy, see Server.ps1) that also
//  blocks every network request and every other script. So the only thing
//  code in here can do is compute, and calculator.js stops it after 10 seconds.
// =====================================================================

// Math functions can be used without "Math.", e.g. sqrt(2) or PI * r ** 2
const MATH_NAMES = Object.getOwnPropertyNames(Math);
const MATH_VALUES = MATH_NAMES.map((name) => Math[name]);

self.onmessage = async (event) => {
  const code = String(event.data);
  const printed = [];
  console.log = (...parts) => printed.push(parts.map(show).join(' '));

  try {
    // "await" waits for code that finishes later (a Promise); other values pass straight through
    const result = await compile(code)(...MATH_VALUES);
    self.postMessage({ result: show(result), printed });
  } catch (error) {
    self.postMessage({ error: String(error), printed });
  }
};

// One expression ("2 ** 64") gives its value straight away.
// Several lines need "return" for the value.
function compile(code) {
  try {
    return new Function(...MATH_NAMES, '"use strict";\nreturn (\n' + code + '\n);');
  } catch {
    return new Function(...MATH_NAMES, '"use strict";\n' + code);
  }
}

// Turns any result into readable text
function show(value) {
  if (typeof value === 'string') return value;
  if (typeof value === 'bigint') return value.toString();
  if (value === undefined) return 'undefined';
  if (typeof value === 'number' || typeof value === 'boolean' || value === null) return String(value);
  if (typeof value === 'function') return '(a function)';
  try {
    return JSON.stringify(value, (key, item) => {
      if (typeof item === 'bigint') return item.toString();
      if (item instanceof Map) return Object.fromEntries(item);
      if (item instanceof Set) return [...item];
      return item;
    }, 2);
  } catch {
    return String(value);
  }
}
