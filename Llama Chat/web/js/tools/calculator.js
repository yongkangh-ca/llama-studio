// =====================================================================
//  Calculator tool: lets the model compute on your computer   (always on)
//
//  Models are bad at exact arithmetic, so they write a little JavaScript
//  and we run it. It runs in a sealed-off sandbox (calculator-worker.js)
//  that can only compute: no network, no files, no access to this app.
// =====================================================================

import { limitText } from '/shared/js/util.js';

const TIME_LIMIT = 10000;         // stop code that runs longer than 10 seconds
const MAX_RESULT_CHARS = 8000;

export const calculatorTool = {
  definition: {
    name: 'calculate',
    description: 'Compute something exactly by running JavaScript on the user\'s computer. ' +
                 'Use it for any arithmetic, percentages, dates, unit conversions, statistics or longer calculations, ' +
                 'instead of doing them in your head. ' +
                 'A single expression returns its value, e.g. "1234 * 5678" or "sqrt(2) * PI". ' +
                 'For several lines, end with "return <value>"; console.log() output is shown too. ' +
                 'Math functions work without "Math." Use BigInt (e.g. 2n ** 100n) for very large whole numbers. ' +
                 'No internet or file access.',
    parameters: {
      type: 'object',
      properties: { code: { type: 'string', description: 'JavaScript expression or code' } },
      required: ['code'],
    },
  },
  run: (args) => calculate(args.code),
  describe: (args) => ['Calculated', args.code || ''],
};

function calculate(code) {
  if (!code) throw new Error('No code given');

  return new Promise((resolve) => {
    const worker = new Worker('js/tools/calculator-worker.js');
    const finish = (text) => {
      clearTimeout(timer);
      worker.terminate();
      resolve(limitText(text, MAX_RESULT_CHARS));
    };
    const timer = setTimeout(() => finish(`Error: stopped after ${TIME_LIMIT / 1000} seconds (too slow, or an endless loop).`), TIME_LIMIT);

    worker.onmessage = (event) => {
      const { result, error, printed } = event.data;
      const output = printed.length ? `Printed:\n${printed.join('\n')}\n\n` : '';
      finish(error ? `${output}Error: ${error}` : `${output}Result: ${result}`);
    };
    worker.onerror = (event) => finish(`Error: ${event.message || 'the calculator could not start'}`);
    worker.postMessage(code);
  });
}
