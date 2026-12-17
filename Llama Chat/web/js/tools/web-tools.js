// =====================================================================
//  Web tools: search the web, open a web page   ("Web" toggle)
//
//  The page may not download from other sites itself, so the control
//  server downloads for it (server/WebPages.ps1).
// =====================================================================

import { limitText } from '../util.js';
import { downloadPage } from '../api.js';

const MAX_PAGE_CHARS = 12000;   // longer web pages are cut off

export const webTools = [
  {
    definition: {
      name: 'web_search',
      description: 'Search for information: Wikipedia first, then the wider web (DuckDuckGo) if Wikipedia has nothing. ' +
                   'Returns titles, links and short texts. Use it for facts you are not sure about, or recent events.',
      parameters: {
        type: 'object',
        properties: { query: { type: 'string', description: 'What to search for' } },
        required: ['query'],
      },
    },
    run: (args) => webSearch(args.query),
    describe: (args) => ['Searched the web for', args.query || ''],
    permission: (args) => ['The model wants to search the web for this (it will be sent to Wikipedia, maybe DuckDuckGo):', args.query || ''],
  },
  {
    definition: {
      name: 'open_webpage',
      description: 'Open a web page and return its text. Use it to read a search result in detail.',
      parameters: {
        type: 'object',
        properties: { url: { type: 'string', description: 'Full address, starting with http:// or https://' } },
        required: ['url'],
      },
    },
    run: (args) => openWebpage(args.url),
    describe: (args) => ['Opened', args.url || ''],
    permission: (args) => ['The model wants to open this web page (the whole address is sent to that site):', args.url || ''],
  },
];

// Searches Wikipedia first. Only if Wikipedia has nothing, searches the wider web
// with DuckDuckGo (which sometimes blocks automated searches).
async function webSearch(query) {
  if (!query) throw new Error('No search words given');

  // 1. Wikipedia first: always available, and the results include the article text
  let problem;
  try {
    const articles = await searchWikipedia(query);
    if (articles.length) {
      return 'Results from Wikipedia (encyclopedia articles; may not cover very recent news):\n\n' +
             formatResults(articles);
    }
    problem = 'Wikipedia found nothing';
  } catch (error) {
    problem = `Wikipedia failed (${error.message})`;
  }

  // 2. Only if Wikipedia has nothing: the wider web, through DuckDuckGo
  try {
    const results = await searchDuckDuckGo(query);
    if (results.length) return `${problem}, so these are web results from DuckDuckGo:\n\n` + formatResults(results);
    return `No results found for "${query}". (${problem}; DuckDuckGo found nothing either)`;
  } catch (error) {
    return `No results found for "${query}". (${problem}; ${error.message})`;
  }
}

// Turns results into numbered text for the model
function formatResults(results) {
  return results.map((r, i) => `${i + 1}. ${r.title}\n   ${r.url}\n   ${r.snippet}`).join('\n\n');
}

async function searchDuckDuckGo(query) {
  const page = await downloadPage('https://html.duckduckgo.com/html/', { q: query });

  // Pick the results out of DuckDuckGo's page (skipping ads)
  const doc = new DOMParser().parseFromString(page.html, 'text/html');
  const results = [];
  for (const result of doc.querySelectorAll('.result:not(.result--ad)')) {
    const link = result.querySelector('.result__a');
    if (!link) continue;
    const snippet = result.querySelector('.result__snippet');
    results.push({
      title: link.textContent.trim(),
      url: realLink(link.getAttribute('href')),
      snippet: snippet ? snippet.textContent.trim() : '',
    });
    if (results.length === 8) break;
  }

  if (results.length === 0 && page.html.includes('anomaly')) {
    throw new Error('DuckDuckGo is limiting searches right now');
  }
  return results;
}

// Searches Wikipedia in the language of the question first, then in English.
// Each result includes the article's first paragraphs, so the model often
// doesn't need to open the page.
async function searchWikipedia(query) {
  for (const language of wikipediaLanguages(query)) {
    const params = new URLSearchParams({
      action: 'query', format: 'json', redirects: '1',
      generator: 'search', gsrsearch: query, gsrlimit: '5',        // find 5 articles
      prop: 'extracts|info', inprop: 'url',                        // with their address...
      exintro: '1', explaintext: '1', exlimit: '5',                // ...and first paragraphs as plain text
    });
    if (language === 'zh') params.set('variant', 'zh-cn');         // Simplified Chinese characters

    const page = await downloadPage(`https://${language}.wikipedia.org/w/api.php?${params}`);
    if (page.status !== 200) throw new Error(`Wikipedia answered with error ${page.status}`);

    const found = Object.values(JSON.parse(page.html).query?.pages || {})
      .sort((a, b) => a.index - b.index)                           // best match first
      .map((article) => ({
        title: `${article.title} (Wikipedia)`,
        url: article.fullurl,
        snippet: limitText((article.extract || '').trim(), 800),
      }));
    if (found.length) return found;
  }
  return [];
}

// Which Wikipedias to try, based on the writing in the question
function wikipediaLanguages(query) {
  if (/[\u3040-\u30ff]/.test(query)) return ['ja', 'en'];   // Japanese kana
  if (/[\uac00-\ud7af]/.test(query)) return ['ko', 'en'];   // Korean
  if (/[\u4e00-\u9fff]/.test(query)) return ['zh', 'en'];   // Chinese characters
  return ['en'];
}

// DuckDuckGo sometimes wraps links like  //duckduckgo.com/l/?uddg=<real link>
function realLink(href) {
  const url = new URL(href, 'https://duckduckgo.com');
  return url.searchParams.get('uddg') || url.href;
}

async function openWebpage(url) {
  const page = await downloadPage(url);
  if (!page.html) return `This address is not a readable web page (it is "${page.type}").`;

  const { title, text } = pageToText(page.html);
  const warning = page.status >= 400 ? `(The site answered with error ${page.status}.)\n` : '';
  return `${warning}Title: ${title}\nAddress: ${page.url}\n\n${limitText(text, MAX_PAGE_CHARS)}`;
}

// The readable text of a web page: its title, and its main text without menus,
// scripts and ads. The offline library's pages use it too (library-tools.js).
export function pageToText(html) {
  const doc = new DOMParser().parseFromString(html, 'text/html');

  // Throw away menus, scripts, ads and other parts that are not the main text
  doc.querySelectorAll('script, style, noscript, svg, nav, header, footer, aside, form, iframe, button')
    .forEach((element) => element.remove());

  // Put a line break after each paragraph, heading, list item... so words don't run together
  doc.querySelectorAll('p, div, br, li, tr, h1, h2, h3, h4, h5, h6, pre, blockquote, section, article')
    .forEach((element) => element.append('\n'));

  const main = doc.querySelector('article') || doc.querySelector('main') || doc.body;
  const text = (main ? main.textContent : '')
    .replace(/[ \t ]+/g, ' ')     // many spaces (also non-breaking ones) -> one
    .replace(/\n[ \t]+/g, '\n')        // spaces at the start of lines
    .replace(/\n{3,}/g, '\n\n')        // many empty lines -> one
    .trim();

  return { title: doc.title, text };
}
