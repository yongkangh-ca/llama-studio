// =====================================================================
//  File tools: look into a project's folder and read its files   (project chats)
//
//  A chat in a project (projects.js) may read the files in that project's
//  folder, Llama Chat/Projects/<name>, and everything inside it. Nothing can
//  be changed. The control server checks every path against the project
//  folder (server/project_files.py), whatever the model asks for.
// =====================================================================

import { formatBytes } from '../format.js';
import { readFile } from '../file-reader.js';
import { controlFetch } from '../api.js';

const PART_CHARS = 20000;   // long files are handed over in parts of this size

// Built fresh for each answer, for the project of the chat being answered
export function fileTools(project) {
  return [
    {
      definition: {
        name: 'list_folder',
        description: `List the files and folders of this chat's project "${project}": files the user added ` +
                     'for this project. Call it without a path to see the project folder itself; give a ' +
                     'folder inside it (e.g. "week 1") to look deeper.',
        parameters: {
          type: 'object',
          properties: { path: { type: 'string', description: 'A folder inside the project, e.g. "week 1" (empty: the project folder)' } },
        },
      },
      run: (args) => listFolder(project, args.path),
      describe: (args) => ['Looked in', args.path || 'the project folder'],
    },
    {
      definition: {
        name: 'read_file',
        description: 'Read a file of this chat\'s project: text, code, CSV, JSON, PDF or Word (.docx). ' +
                     'Give its path inside the project folder, as list_folder shows it, e.g. "notes.pdf" or "week 1/slides.pdf". ' +
                     `Long files come in parts of ${PART_CHARS} characters; ask for the next part with "part".`,
        parameters: {
          type: 'object',
          properties: {
            path: { type: 'string', description: 'Path of the file inside the project folder' },
            part: { type: 'integer', description: 'Which part to read, starting at 1 (default 1)' },
          },
          required: ['path'],
        },
      },
      run: (args) => readAllowedFile(project, args.path, args.part),
      describe: (args) => ['Read', args.path + (args.part > 1 ? ` (part ${args.part})` : '')],
    },
  ];
}

// Asks the control server; it answers with an error if the path is not allowed
async function askServer(address, project, path) {
  const response = await controlFetch(address, JSON.stringify({ project, path: path || '' }));
  if (!response.ok) throw new Error((await response.json()).error || `error ${response.status}`);
  return response;
}

async function listFolder(project, path) {
  const { folder, entries, more } = await (await askServer('/api/files/list', project, path)).json();
  if (entries.length === 0) return `${folder} is empty.`;

  const lines = entries.map((entry) => entry.folder
    ? `[folder] ${entry.name}`
    : `${entry.name}  (${formatBytes(entry.size)}, changed ${entry.modified})`);
  const cut = more ? `\n... and more (only the first ${entries.length} are shown)` : '';
  return `Inside ${folder}:\n${lines.join('\n')}${cut}`;
}

async function readAllowedFile(project, path, part) {
  if (!path) throw new Error('No file path given');
  const response = await askServer('/api/files/read', project, path);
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
