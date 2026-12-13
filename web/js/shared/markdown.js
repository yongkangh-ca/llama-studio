// =====================================================================
//  Turning the model's Markdown text into HTML:
//  headings, lists, tables, code (colored) and math formulas
//
//  Libraries used (loaded in chat.html and explore.html):
//    marked     Markdown -> HTML
//    DOMPurify  removes anything unsafe from the HTML
//    katex      draws math formulas
//    hljs       colors code (highlight.js)
// =====================================================================

import { escapeHtml, copyText } from './util.js';

marked.setOptions({ gfm: true, breaks: true });   // GitHub-style Markdown (tables etc.)
hljs.configure({ ignoreUnescapedHTML: true });

// Finds math in text:  $$...$$   \[...\]   (shown on its own line)
//                      \(...\)   $...$     (shown inside the sentence)
// For $...$ the text must not start or end with a space, and no digit may
// follow it, so prices like "$5 and $10" are left alone.
const MATH_PATTERN = /\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)|\$(?=\S)([^$\n]+?)(?<=\S)\$(?!\d)/g;

export function renderMarkdown(text) {
  const formulas = [];

  // Step 1: take the math out and leave a marker like ⟪math0⟫ in its place.
  // (Otherwise the Markdown step would change characters like _ and \ inside it.)
  // Code is split off first, so a "$" inside code is never treated as math.
  const pieces = text.split(/(```[\s\S]*?(?:```|$)|`[^`\n]*`)/);
  for (let i = 0; i < pieces.length; i += 2) {   // even pieces = normal text, odd = code
    pieces[i] = pieces[i].replace(MATH_PATTERN, (whole, block1, block2, inline1, inline2) => {
      const isBlock = block1 !== undefined || block2 !== undefined;
      formulas.push({ tex: block1 ?? block2 ?? inline1 ?? inline2, isBlock });
      return `⟪math${formulas.length - 1}⟫`;
    });
  }

  // Step 2: Markdown -> HTML, then remove anything unsafe
  const html = keepPicturesFromLoading(DOMPurify.sanitize(marked.parse(pieces.join(''))));

  // Step 3: put the math back, drawn as real formulas
  return html.replace(/⟪math(\d+)⟫/g, (marker, number) => {
    const formula = formulas[number];
    try {
      return katex.renderToString(formula.tex, { displayMode: formula.isBlock, throwOnError: false });
    } catch {
      return `<span class="math-error">${escapeHtml(formula.tex)}</span>`;
    }
  });
}

// A picture from a web address loads by itself, and its address could carry your
// data to that site (for example if a web page tricked the model into writing one).
// So only pictures stored inside the answer ("data:" pictures) are shown; any other
// picture becomes a link that shows its full address, and you decide whether to open it.
// (The page's security rule in Server.ps1 would block such pictures anyway.)
function keepPicturesFromLoading(html) {
  const box = document.createElement('template');   // pictures inside a <template> never load
  box.innerHTML = html;

  for (const picture of box.content.querySelectorAll('img')) {
    const address = picture.getAttribute('src') || '';
    if (/^data:image\//i.test(address)) continue;
    const link = document.createElement('a');
    link.href = address;
    link.textContent = `[picture${picture.alt ? ': ' + picture.alt : ''}] ${address}`;
    picture.replaceWith(link);
  }
  // Hovering over a link shows where it really goes
  for (const link of box.content.querySelectorAll('a[href]')) link.title = link.href;

  return box.innerHTML;
}

// Adds a language label and a Copy button to every code block.
// "addColors" is off while the model is still writing (coloring is slow),
// and on for the finished answer.
export function decorateCodeBlocks(container, addColors) {
  for (const code of container.querySelectorAll('pre > code')) {
    const languageMatch = code.className.match(/language-(\S+)/);
    const language = languageMatch ? languageMatch[1] : '';
    if (addColors && language && hljs.getLanguage(language)) hljs.highlightElement(code);

    const block = document.createElement('div');
    block.className = 'code-block';
    block.innerHTML = '<div class="code-header"><span></span><button>Copy</button></div>';
    block.querySelector('span').textContent = language || 'code';
    block.querySelector('button').onclick = (event) => copyText(code.textContent, event.currentTarget);

    const pre = code.parentElement;
    pre.replaceWith(block);
    block.appendChild(pre);
  }
}
