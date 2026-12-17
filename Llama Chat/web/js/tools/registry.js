// =====================================================================
//  Tools the model can use
//
//    always           calculate (calculator.js), get_current_datetime (below)
//    "Web" toggle     web_search, open_webpage (web-tools.js)
//    "Files"          list_folder, read_file (file-tools.js)
//    "Library"        search_library, read_library_page (library-tools.js), offline
//    Web + Files      web tools ask you before each search or page (permission.js)
//    Web + Library    the same: the library keeps searches on this computer, so going
//                     online is your choice each time
//
//  We describe each tool to the model. When the model wants one, it replies
//  with the tool's name and inputs instead of text; we run the tool, hand the
//  result back, and the model continues its answer (see conversation.js).
//
//  Each tool is { definition, run(args), describe(args) }:
//    definition  what the model is told: name, what it does, its inputs
//    run         does the work and returns text for the model
//    describe    [what was done, details] for the box on screen
//  To add a tool, write one like that and put it in the list below.
// =====================================================================

import { $ } from '../util.js';
import { calculatorTool } from './calculator.js';
import { webTools } from './web-tools.js';
import { fileTools, readableFolders } from './file-tools.js';
import { libraryTools, libraryFolder } from './library-tools.js';
import { askFirst } from './permission.js';

// What the "Allow this?" window says about why it asks
const FILES_HINT = 'Files is on, so the model may have read your files. Check that nothing private is in the text above.';
const LIBRARY_HINT = 'The offline library is on, so searches stay on this computer unless you allow this one to go online.';

const dateTimeTool = {
  definition: {
    name: 'get_current_datetime',
    description: "Get the user's current local date, time and time zone.",
    parameters: { type: 'object', properties: {} },
  },
  run: () => {
    const now = new Date();
    const readable = now.toLocaleString('en-US', { dateStyle: 'full', timeStyle: 'long' });
    const timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    return `${readable}\nTime zone: ${timeZone}`;
  },
  describe: () => ['Checked the date and time', ''],
};

// The tools the model may use right now, depending on the toggles.
// With Files on, web tools ask you first (see permission.js): otherwise text
// from your files could be sent off your computer in a search or web address.
// With the Library on, they ask too, and the model is told to try the library first.
export function availableTools() {
  const filesOn = $('filesToggle').checked && readableFolders().length > 0;
  const libraryOn = $('libraryToggle').checked && libraryFolder() !== '';
  const tools = [calculatorTool, dateTimeTool];
  if (libraryOn) tools.push(...libraryTools);
  if ($('toolsToggle').checked) {
    const web = libraryOn ? webTools.map(libraryFirst) : webTools;
    if (filesOn) tools.push(...web.map((tool) => askFirst(tool, FILES_HINT)));
    else if (libraryOn) tools.push(...web.map((tool) => askFirst(tool, LIBRARY_HINT)));
    else tools.push(...web);
  }
  if (filesOn) tools.push(...fileTools());
  return tools;
}

// A web tool whose description sends the model to the offline library first
function libraryFirst(tool) {
  const description = tool.definition.description +
    ' Try search_library first: this goes on the internet, and the user is asked each time.';
  return { ...tool, definition: { ...tool.definition, description } };
}

// In the format the model expects
export function toolDefinitions(tools) {
  return tools.map((tool) => ({ type: 'function', function: tool.definition }));
}

// Runs one tool and returns its result as text. Errors are returned as text too,
// so the model can read what went wrong and try something else.
export async function runTool(tools, name, args) {
  const tool = tools.find((t) => t.definition.name === name);
  if (!tool) return `Unknown tool: ${name}`;
  try {
    return String(await tool.run(args));
  } catch (error) {
    return `Error: ${error.message}`;
  }
}

// A short description for the screen, as [what was done, details]
export function describeTool(tool) {
  // Not a real tool: the note shown while older messages are summarized (compaction.js)
  if (tool.name === 'compact_conversation') {
    return [tool.result ? 'Summarized earlier messages to make room' : 'Summarizing earlier messages to make room…', ''];
  }
  const everyTool = [calculatorTool, dateTimeTool, ...webTools, ...fileTools(), ...libraryTools];
  const known = everyTool.find((t) => t.definition.name === tool.name);
  return known ? known.describe(tool.args || {}) : ['Used the tool', tool.name];
}
