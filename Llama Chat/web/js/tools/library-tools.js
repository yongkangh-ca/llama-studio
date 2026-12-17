// =====================================================================
//  Library tools: search and read the offline library   ("Library" toggle)
//
//  The offline library is a folder of books from Kiwix (.zim files): an
//  offline Wikipedia, dictionaries, programming docs and Q&A. Its folder is
//  set in Settings. The control server searches it with Kiwix's own program
//  (server/Library.ps1): nothing leaves this computer, so these tools never
//  ask first. While the library is on, the web tools do ask (registry.js).
// =====================================================================

import { $ } from '../util.js';
import { callControl } from '../api.js';
import { limit } from '../config.js';
import { pageToText } from './web-tools.js';

// The library folder from Settings ('' if none)
export function libraryFolder() {
  return $('libraryFolder').value.trim();
}

export const libraryTools = [
  {
    definition: {
      name: 'search_library',
      description: 'Search the offline library on this computer (no internet, private). It has Wikipedia ' +
                   'in Chinese and English, Chinese and English Wiktionary dictionaries (meanings, ' +
                   'translations, pronunciation), and programming documentation and Q&A: official docs ' +
                   'for 240+ languages and tools (DevDocs), Stack Exchange sites (Stack Overflow, Super User, ' +
                   'Unix, Server Fault, Computer Science, Security and more), Wikibooks, ArchWiki. ' +
                   'Use this first, before web_search. Search words work best short, in the language of ' +
                   'the books you want. Returns titles, links and short texts; read a page with read_library_page.',
      parameters: {
        type: 'object',
        properties: {
          query: { type: 'string', description: 'What to search for, a few words' },
          collection: {
            type: 'string',
            enum: ['everything', 'encyclopedia', 'dictionary', 'programming'],
            description: 'Where to search: encyclopedia = Wikipedia, dictionary = Wiktionary, ' +
                         'programming = docs and Q&A for computer science. Default: everything',
          },
        },
        required: ['query'],
      },
    },
    run: (args) => searchLibrary(args.query, args.collection),
    describe: (args) => ['Searched the offline library for', args.query || ''],
  },
  {
    definition: {
      name: 'read_library_page',
      description: 'Read a page of the offline library, by the link search_library gave (it starts with /content/). ' +
                   'Long pages come in parts; ask for the next part with "part".',
      parameters: {
        type: 'object',
        properties: {
          link: { type: 'string', description: 'The link from search_library, starting with /content/' },
          part: { type: 'integer', description: 'Which part to read, starting at 1 (default 1)' },
        },
        required: ['link'],
      },
    },
    run: (args) => readLibraryPage(args.link, args.part),
    describe: (args) => ['Read from the offline library', libraryPageName(args.link) + (args.part > 1 ? ` (part ${args.part})` : '')],
  },
];

async function searchLibrary(query, collection) {
  const answer = await callControl('/api/library/search', { query, collection: collection || 'everything' });
  if (answer.error) throw new Error(answer.error);
  if (answer.results.length === 0) return `Nothing found in the offline library for "${query}".`;
  return 'Results from the offline library:\n\n' + answer.results
    .map((result, i) => `${i + 1}. ${result.title}  [${result.book}]\n   ${result.link}\n   ${result.snippet}`)
    .join('\n\n');
}

async function readLibraryPage(link, part) {
  const page = await callControl('/api/library/read', { link });
  if (page.error) throw new Error(page.error);

  const { title, text } = pageToText(page.html);
  const partChars = limit('libraryPageChars');
  const partCount = Math.max(1, Math.ceil(text.length / partChars));
  const partNumber = Math.min(Math.max(1, part || 1), partCount);
  const partText = text.slice((partNumber - 1) * partChars, partNumber * partChars);
  const more = partNumber < partCount ? `\n\n(Part ${partNumber} of ${partCount}. Ask for part ${partNumber + 1} to read on.)` : '';
  return `Title: ${title}\nLink: ${link}\n\n${partText}${more}`;
}

// The last part of a link, readable: "/content/wikipedia_en_all/Alan_Turing" -> "Alan Turing"
function libraryPageName(link) {
  const lastPart = String(link || '').split('/').pop();
  try {
    return decodeURIComponent(lastPart).replace(/_/g, ' ');
  } catch {
    return lastPart;
  }
}

// Fills the line under the library folder in Settings: how many books, or what is missing
export async function showLibraryStatus() {
  const statusLine = $('libraryStatus');
  try {
    const status = await callControl('/api/library/status');
    if (!status.folder) statusLine.textContent = '';
    else if (status.problem) statusLine.textContent = status.problem;
    else statusLine.textContent = `${status.books} books ready.`;
  } catch {
    statusLine.textContent = '';
  }
}
