// =====================================================================
//  File tools: look into folders and read files on your computer   ("Files" toggle)
//
//  Only the folders you list in Settings (and everything inside them) can be
//  read, and nothing can be changed. The control server checks every path
//  against that list (server/Files.ps1), whatever the model asks for.
// =====================================================================

import { $ } from '../shared/util.js';
import { formatBytes } from '../shared/format.js';
import { readFile } from '../shared/file-reader.js';
import { controlFetch } from '../shared/api.js';

const PART_CHARS = 20000;   // long files are handed over in parts of this size

// The folders listed in Settings, one per line
export function readableFolders() {
  return $('readableFolders').value.split('\n').map((line) => line.trim()).filter(Boolean);
}

// Built fresh for each answer, so the model always sees the current folder list
export function fileTools() {
  const folders = readableFolders().join('; ') || '(none)';
  return [
    {
      definition: {
        name: 'list_folder',
        description: 'List the files and folders inside a folder on the user\'s computer. ' +
                     `You may look inside these folders and everything in them: ${folders}. ` +
                     'Call it without a path to start from those folders.',
        parameters: {
          type: 'object',
          properties: { path: { type: 'string', description: 'Full path of the folder, e.g. C:\\Users\\me\\Documents' } },
        },
      },
      run: (args) => listFolder(args.path),
      describe: (args) => ['Looked in', args.path || 'the readable folders'],
    },
    {
      definition: {
        name: 'read_file',
        description: 'Read a file on the user\'s computer: text, code, CSV, JSON, PDF or Word (.docx). ' +
                     'Only files inside the folders listed for list_folder. ' +
                     `Long files come in parts of ${PART_CHARS} characters; ask for the next part with "part".`,
        parameters: {
          type: 'object',
          properties: {
            path: { type: 'string', description: 'Full path of the file' },
            part: { type: 'integer', description: 'Which part to read, starting at 1 (default 1)' },
          },
          required: ['path'],
        },
      },
      run: (args) => readAllowedFile(args.path, args.part),
      describe: (args) => ['Read', args.path + (args.part > 1 ? ` (part ${args.part})` : '')],
    },
  ];
}

// Asks the control server; it answers with an error if the path is not allowed
async function askServer(address, path) {
  const response = await controlFetch(address, JSON.stringify({ path: path || '' }));
  if (!response.ok) throw new Error((await response.json()).error || `error ${response.status}`);
  return response;
}

async function listFolder(path) {
  const { folder, entries, more } = await (await askServer('/api/files/list', path)).json();
  if (!folder) return 'Folders you may read:\n' + entries.map((entry) => entry.name).join('\n');
  if (entries.length === 0) return `${folder} is empty.`;

  const lines = entries.map((entry) => entry.folder
    ? `[folder] ${entry.name}`
    : `${entry.name}  (${formatBytes(entry.size)}, changed ${entry.modified})`);
  const cut = more ? `\n... and more (only the first ${entries.length} are shown)` : '';
  return `Inside ${folder}:\n${lines.join('\n')}${cut}`;
}

async function readAllowedFile(path, part) {
  if (!path) throw new Error('No file path given');
  const response = await askServer('/api/files/read', path);
  const name = path.split(/[\\/]/).pop();
  const file = new File([await response.blob()], name, { type: response.headers.get('Content-Type') || '' });

  // The same reading as for attached files (PDF, Word, text)
  const content = await readFile(file);
  if (content.type === 'image') {
    return 'This is a picture. This tool reads only text; ask the user to attach the picture to a message instead.';
  }

  const parts = Math.max(1, Math.ceil(content.text.length / PART_CHARS));
  const number = Math.min(Math.max(1, Number(part) || 1), parts);
  const text = content.text.slice((number - 1) * PART_CHARS, number * PART_CHARS);
  const header = `File: ${path} (${formatBytes(file.size)})` + (parts > 1 ? `, part ${number} of ${parts}` : '');
  return `${header}\n\n${text}`;
}
