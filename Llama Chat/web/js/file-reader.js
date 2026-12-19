// =====================================================================
//  Reading a file into something the model can take in
//
//    pictures             -> made smaller, as a "data:" picture
//    PDF, Word, text/code -> plain text (very long files are cut off)
//
//  Used for files you attach (chat/attachments.js) and for files the
//  model reads itself (tools/file-tools.js).
//  The PDF and Word readers are big, so they load only when first needed.
// =====================================================================

import { limitText, loadScript } from './util.js';
import { limit } from './config.js';

// In config/limits.json: maxFileChars (longer files are cut off: the model's memory is
// limited) and maxImageSize (pictures are shrunk to at most this many pixels wide/high)

const TEXT_EXTENSIONS = [
  'txt', 'md', 'csv', 'tsv', 'json', 'xml', 'html', 'htm', 'css', 'js', 'ts', 'py', 'java',
  'c', 'cpp', 'h', 'cs', 'go', 'rs', 'rb', 'php', 'sql', 'sh', 'bat', 'ps1', 'yaml', 'yml',
  'ini', 'toml', 'log', 'tex',
];

// Reads one file (a File or Blob with a name) and returns
// { type: 'image', dataUrl } or { type: 'file', text }
export async function readFile(file) {
  const extension = file.name.split('.').pop().toLowerCase();

  if (file.type.startsWith('image/')) {
    return { type: 'image', dataUrl: await shrinkImage(file) };
  }
  if (extension === 'pdf') {
    return { type: 'file', text: limitText(await readPdf(file), limit('maxFileChars')) };
  }
  if (extension === 'docx') {
    return { type: 'file', text: limitText(await readWord(file), limit('maxFileChars')) };
  }
  if (extension === 'doc') {
    throw new Error('Old .doc files are not supported. Open the file in Word and save it as .docx.');
  }
  if (file.type.startsWith('text/') || TEXT_EXTENSIONS.includes(extension)) {
    return { type: 'file', text: limitText(await file.text(), limit('maxFileChars')) };
  }
  throw new Error('This kind of file is not supported.\nYou can add pictures, PDF, Word (.docx) and text/code files.');
}

// Makes big pictures smaller, so they don't fill up the model's memory
async function shrinkImage(file) {
  const picture = await createImageBitmap(file);
  const scale = Math.min(1, limit('maxImageSize') / Math.max(picture.width, picture.height));

  const canvas = document.createElement('canvas');
  canvas.width = Math.round(picture.width * scale);
  canvas.height = Math.round(picture.height * scale);
  const pen = canvas.getContext('2d');
  pen.fillStyle = '#ffffff';                          // white behind see-through parts
  pen.fillRect(0, 0, canvas.width, canvas.height);
  pen.drawImage(picture, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL('image/jpeg', 0.9);         // the picture as text: "data:image/jpeg;base64,..."
}

// Gets the text out of every page of a PDF (using the pdf.js library)
async function readPdf(file) {
  await loadScript('/vendor/pdf.min.js');
  pdfjsLib.GlobalWorkerOptions.workerSrc = '/vendor/pdf.worker.min.js';

  const pdf = await pdfjsLib.getDocument({
    data: await file.arrayBuffer(),
    cMapUrl: '/vendor/cmaps/',   // needed for Chinese, Japanese and Korean text
    cMapPacked: true,
  }).promise;

  const pages = [];
  let foundText = false;
  for (let number = 1; number <= pdf.numPages; number++) {
    const page = await pdf.getPage(number);
    const content = await page.getTextContent();
    const text = content.items
      .map((piece) => piece.str + (piece.hasEOL ? '\n' : ''))
      .join('')
      // Some PDFs store Chinese characters as look-alike "radical" symbols
      // (U+2F06 instead of U+4E8C, "two"); fix those
      .replace(/[\u2e80-\u2fdf]/g, (symbol) => symbol.normalize('NFKC'));
    if (text.trim()) foundText = true;
    pages.push(`--- Page ${number} ---\n${text}`);
  }

  if (!foundText) {
    throw new Error('This PDF contains no text (it is probably scanned pictures).\nTake screenshots of the pages and paste them instead.');
  }
  return pages.join('\n\n');
}

// Gets the text out of a Word file (using the mammoth library)
async function readWord(file) {
  await loadScript('/vendor/mammoth.browser.min.js');
  const result = await mammoth.extractRawText({ arrayBuffer: await file.arrayBuffer() });
  return result.value;
}
