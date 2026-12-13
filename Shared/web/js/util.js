// =====================================================================
//  Small helpers used all over the app (both windows)
//  Sizes, numbers and dates as text: see format.js
// =====================================================================

// Shortcut: $('name') finds the element with id="name"
export const $ = (id) => document.getElementById(id);

// Icons used in the page (simple line drawings)
export const ICONS = {
  pencil: '<svg viewBox="0 0 24 24"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/></svg>',
  trash:  '<svg viewBox="0 0 24 24"><path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/></svg>',
  copy:   '<svg viewBox="0 0 24 24"><rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>',
  file:   '<svg viewBox="0 0 24 24"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6"/></svg>',
  send:   '<svg viewBox="0 0 24 24"><path d="M12 19V5M5 12l7-7 7 7"/></svg>',
  stop:   '<svg viewBox="0 0 24 24"><rect x="7" y="7" width="10" height="10" rx="1.5" fill="currentColor"/></svg>',
};

// Makes text safe to put inside HTML (so "<b>" shows as text, not bold)
export function escapeHtml(text) {
  return text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
}

// Copies text, and shows "Copied" on the button for a moment
export async function copyText(text, button) {
  await navigator.clipboard.writeText(text);
  const original = button.innerHTML;
  button.textContent = 'Copied';
  setTimeout(() => (button.innerHTML = original), 1500);
}

// Cuts very long text and says so
export function limitText(text, maxChars) {
  if (text.length <= maxChars) return text;
  return text.slice(0, maxChars) + `\n\n[... cut off: only the first ${maxChars} characters are included]`;
}

// Loads a library the first time it is needed (instead of at start-up).
// Asking again for the same file just waits for the first load.
const loadingScripts = {};
export function loadScript(src) {
  if (!loadingScripts[src]) {
    loadingScripts[src] = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = src;
      script.onload = resolve;
      script.onerror = () => reject(new Error('Could not load ' + src));
      document.head.appendChild(script);
    });
  }
  return loadingScripts[src];
}
