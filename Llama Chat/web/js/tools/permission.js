// =====================================================================
//  Asking you before the model does something risky
//
//  When "Files" is on, the model may have read your files. A web search or
//  a web page address could then carry some of that text off your computer
//  (for example if a file or page tricked the model). So before each search
//  or page, this window shows exactly what would be sent and waits for you.
// =====================================================================

import { $ } from '/shared/js/util.js';

// Shows the question and the exact text; resolves to true for "Allow"
export function askPermission(question, detail) {
  const dialog = $('permissionDialog');
  $('permissionQuestion').textContent = question;
  $('permissionDetail').textContent = detail;
  dialog.returnValue = '';           // closing with Escape counts as "Block"
  dialog.showModal();
  return new Promise((resolve) => {
    dialog.addEventListener('close', () => resolve(dialog.returnValue === 'allow'), { once: true });
  });
}

// Wraps a tool so it asks first. A tool that can ask says what to show in "permission".
export function askFirst(tool) {
  return {
    ...tool,
    run: async (args) => {
      const [question, detail] = tool.permission(args);
      if (!(await askPermission(question, detail))) {
        return 'The user did not allow this. Do not try it again; answer with what you have.';
      }
      return tool.run(args);
    },
  };
}
