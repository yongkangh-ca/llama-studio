// =====================================================================
//  Tools the model can use
//
//    always           calculate (calculator.js), get_current_datetime (below)
//    "Web" toggle     web_search, open_webpage (web-tools.js)
//    a project chat   list_folder, read_file: the project's files (file-tools.js)
//    Web + project    web tools ask you before each search or page (permission.js)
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
import { state } from '../state.js';
import { calculatorTool } from './calculator.js';
import { webTools } from './web-tools.js';
import { fileTools } from './file-tools.js';
import { askFirst } from './permission.js';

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

// The tools the model may use in this chat, depending on the toggles and its project.
// In a project chat, web tools ask you first (see permission.js): otherwise text
// from the project's files could be sent off your computer in a search or web address.
export function availableTools(chat) {
  const project = chat && chat.project && state.projects.some((p) => p.name === chat.project) ? chat.project : '';
  const tools = [calculatorTool, dateTimeTool];
  if ($('toolsToggle').checked) tools.push(...(project ? webTools.map(askFirst) : webTools));
  if (project) tools.push(...fileTools(project));
  return tools;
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
  const everyTool = [calculatorTool, dateTimeTool, ...webTools, ...fileTools('')];
  const known = everyTool.find((t) => t.definition.name === tool.name);
  return known ? known.describe(tool.args || {}) : ['Used the tool', tool.name];
}
