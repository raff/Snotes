'use strict';

const md = window.markdownit({
  html: true,
  linkify: true,
  // A newline in a paragraph is a line break, as in a notes app or a GitHub
  // comment.
  breaks: true,
  highlight(code, language) {
    if (language && hljs.getLanguage(language)) {
      try { return hljs.highlight(code, { language, ignoreIllegals: true }).value; } catch (_) {}
    }
    return '';
  },
});
md.use(window.markdownitTaskLists)
  .use(window.markdownitDeflist)
  .use(window.markdownitFootnote)
  // No shortcuts: "8)" and ":/" are usually not meant as faces.
  .use(window.markdownitEmoji, { shortcuts: {} });

// Fenced blocks that are drawn rather than shown: ```mermaid, ```abc for music,
// and ```!name for a filter. They keep their source until `draw` replaces it.
const plainFence = md.renderer.rules.fence;
md.renderer.rules.fence = (tokens, index, ...rest) => {
  const info = tokens[index].info.trim();
  if (info !== 'mermaid' && info !== 'abc' && !info.startsWith('!')) return plainFence(tokens, index, ...rest);
  return '<pre data-draw="' + md.utils.escapeHtml(info) + '"' + srcAttr(tokens[index]) + '><code>'
    + md.utils.escapeHtml(tokens[index].content) + '</code></pre>\n';
};

// The lines of the source a block came from, "start,end", so that a copy can
// take its Markdown.
function srcAttr(token) {
  return token.map ? ' data-src="' + token.map.join(',') + '"' : '';
}

md.core.ruler.push('source_lines', (state) => {
  for (const token of state.tokens) {
    if (token.map && token.nesting >= 0) token.attrSet('data-src', token.map.join(','));
  }
});

// Mermaid and abcjs are large, so each is loaded when a note first needs it.
const nonce = document.currentScript.nonce;
const dark = window.matchMedia('(prefers-color-scheme: dark)');
const libraries = new Map();
let diagrams = 0;

function load(file) {
  if (!libraries.has(file)) {
    libraries.set(file, new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.nonce = nonce;
      script.src = 'lib/' + file;
      script.onload = resolve;
      script.onerror = () => reject(new Error(file + ' could not be loaded.'));
      document.head.append(script);
    }));
  }
  return libraries.get(file);
}

async function mermaidHTML(source) {
  await load('mermaid.min.js');
  const mermaid = window.mermaid;
  mermaid.initialize({
    startOnLoad: false,
    suppressErrorRendering: true,
    theme: dark.matches ? 'dark' : 'default',
  });
  return (await mermaid.render('mermaid-' + diagrams++, source)).svg;
}

// One picture for each tune of the block.
async function abcHTML(source) {
  await load('abcjs-basic.min.js');
  // abcjs measures its text, so it has to draw on the page: out of sight.
  const sheet = document.createElement('div');
  sheet.style.cssText = 'position: absolute; visibility: hidden';
  const tunes = Array.from({ length: window.ABCJS.numberOfTunes(source) },
    () => sheet.appendChild(document.createElement('div')));
  document.body.append(sheet);
  try {
    window.ABCJS.renderAbc(tunes, source);
    // A viewBox lets a wide score shrink to fit, and abcjs sets the size of
    // its container, which would clip it then.
    return tunes.map((tune) => {
      const svg = tune.querySelector('svg');
      if (!svg) return '';
      svg.setAttribute('viewBox', '0 0 ' + svg.getAttribute('width') + ' ' + svg.getAttribute('height'));
      return svg.outerHTML;
    }).join('');
  } finally {
    sheet.remove();
  }
}

// A filter's SVG is shown as a picture, in which nothing can run; anything
// else as text.
async function filterHTML(name, source) {
  const output = await window.webkit.messageHandlers.filter.postMessage({ name, source });
  if (/^\s*(<\?xml[^>]*>\s*|<!DOCTYPE[^>]*>\s*|<!--[\s\S]*?-->\s*)*<svg[\s>]/i.test(output)) {
    return '<img alt="" src="data:image/svg+xml;charset=utf-8,' + encodeURIComponent(output) + '">';
  }
  return '<pre><code>' + md.utils.escapeHtml(output) + '</code></pre>';
}

// What each block last showed, so that typing elsewhere does not make it blink.
const drawn = new Map();

async function draw(pre, interactive) {
  const info = pre.dataset.draw;
  const source = pre.textContent;
  const key = info + '\n' + source;
  let shown = pre;
  const show = (html) => {
    const block = document.createElement('div');
    block.className = 'drawn';
    if (pre.dataset.src) block.dataset.src = pre.dataset.src;
    block.innerHTML = html;
    if (interactive) block.querySelectorAll(':scope > pre').forEach(addCopyButton);
    shown.replaceWith(block);
    shown = block;
  };
  const before = drawn.get(key);
  if (before !== undefined) show(before);
  // Diagrams and music depend on their source alone; the app knows if a filter
  // changed.
  const builtIn = { mermaid: mermaidHTML, abc: abcHTML }[info];
  if (before !== undefined && builtIn) return;
  try {
    const html = builtIn
      ? await builtIn(source) : await filterHTML(info.slice(1).trim(), source);
    if (drawn.size > 200) drawn.clear();
    drawn.set(key, html);
    if (html !== before) show(html);
  } catch (error) {
    drawn.delete(key);
    const message = document.createElement('div');
    message.className = 'draw-error';
    message.textContent = error.message || String(error);
    if (shown !== pre) shown.replaceWith(pre);
    pre.before(message);
  }
}

// Math is taken out before the rest of the Markdown can change it: "\\" and
// "_" mean other things there.
function mathHTML(source, display) {
  try {
    return katex.renderToString(source, { displayMode: display, throwOnError: false });
  } catch (error) {
    return '<code class="math-error">' + md.utils.escapeHtml(source) + '</code>';
  }
}

// $$ ... $$ on lines of its own, or several lines.
md.block.ruler.before('fence', 'math_block', (state, startLine, endLine, silent) => {
  let start = state.bMarks[startLine] + state.tShift[startLine];
  if (state.sCount[startLine] - state.blkIndent >= 4) return false;
  if (state.src.slice(start, start + 2) !== '$$') return false;
  const first = state.src.slice(start + 2, state.eMarks[startLine]);
  let content = '';
  let line = startLine;
  const closing = first.indexOf('$$');
  if (closing >= 0) {
    // Opens and closes on one line, with nothing after it.
    if (first.slice(closing + 2).trim() !== '') return false;
    content = first.slice(0, closing);
  } else {
    content = first;
    let found = false;
    while (++line < endLine) {
      const text = state.src.slice(state.bMarks[line] + state.tShift[line], state.eMarks[line]);
      const end = text.indexOf('$$');
      if (end >= 0) {
        if (text.slice(end + 2).trim() !== '') return false;
        content += '\n' + text.slice(0, end);
        found = true;
        break;
      }
      content += '\n' + text;
    }
    if (!found) return false;
  }
  if (silent) return true;
  const token = state.push('math_block', 'div', 0);
  token.content = content.trim();
  token.map = [startLine, line + 1];
  token.markup = '$$';
  state.line = line + 1;
  return true;
}, { alt: ['paragraph', 'reference', 'blockquote', 'list'] });

// $...$ and $$...$$ inside a paragraph. "$5 and $6" is not math: with spaces
// inside the dollar signs, the text must look like TeX.
md.inline.ruler.before('escape', 'math_inline', (state, silent) => {
  const src = state.src;
  const pos = state.pos;
  if (src.charCodeAt(pos) !== 0x24) return false;
  const display = src.charCodeAt(pos + 1) === 0x24;
  const open = display ? 2 : 1;
  let end = pos + open;
  for (;;) {
    end = src.indexOf('$', end);
    if (end < 0) return false;
    if (src.charCodeAt(end - 1) === 0x5c) { end++; continue; }
    if (display && src.charCodeAt(end + 1) !== 0x24) { end++; continue; }
    break;
  }
  const content = src.slice(pos + open, end);
  if (content.trim() === '') return false;
  if (/^\s|\s$/.test(content) && !/[\\^_{}]/.test(content)) return false;
  const after = src.charCodeAt(end + open);
  if (!display && after >= 0x30 && after <= 0x39) return false;
  if (!silent) {
    const token = state.push('math_inline', 'span', 0);
    token.content = content.trim();
    token.meta = { display };
  }
  state.pos = end + open;
  return true;
});

md.renderer.rules.math_block = (tokens, index) =>
  '<div class="katex-display"' + srcAttr(tokens[index]) + '>' + mathHTML(tokens[index].content, true) + '</div>\n';
md.renderer.rules.math_inline = (tokens, index) =>
  mathHTML(tokens[index].content, tokens[index].meta.display);

// Headings get ids like GitHub's, so that "#some-heading" links work.
md.core.ruler.push('heading_ids', (state) => {
  const used = new Map();
  state.tokens.forEach((token, index) => {
    if (token.type !== 'heading_open') return;
    const text = state.tokens[index + 1].children
      .filter((child) => child.type === 'text' || child.type === 'code_inline')
      .map((child) => child.content).join('');
    let slug = text.toLowerCase().trim()
      .replace(/[^\p{L}\p{N}\s_-]/gu, '').replace(/\s/g, '-');
    const count = used.get(slug) || 0;
    used.set(slug, count + 1);
    if (count > 0) slug += '-' + count;
    token.attrSet('id', slug);
  });
});

const out = document.getElementById('out');

// A task's item says which line of the note it is on, so a click can find it.
md.core.ruler.push('task_lines', (state) => {
  for (const token of state.tokens) {
    if (token.type === 'list_item_open' && token.map
        && (token.attrGet('class') || '').includes('task-list-item')) {
      token.attrSet('data-line', String(token.map[0]));
    }
  }
});

const copyIcon = '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M5.5 5.5h8v8h-8zM3 10.5h-.5v-8h8V3"/></svg>';
const copiedIcon = '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3 8.5l3.5 3.5L13 4.5"/></svg>';

// The app listens for these: only the preview beside the editor has it.
function tellApp(message) {
  window.webkit.messageHandlers.snotes.postMessage(message);
}

function addCopyButton(pre) {
  const block = document.createElement('div');
  block.className = 'code-block';
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'copy-code';
  button.title = 'Copy';
  button.setAttribute('aria-label', 'Copy code');
  button.innerHTML = copyIcon;
  button.addEventListener('click', () => {
    tellApp({ copy: pre.textContent.replace(/\n$/, '') });
    button.innerHTML = copiedIcon;
    setTimeout(() => { button.innerHTML = copyIcon; }, 1200);
  });
  pre.replaceWith(block);
  block.append(pre, button);
}

let last;

// `interactive` adds what only works on screen, in the app: export and print
// leave it out. Done when every diagram and filter is drawn.
function render(text, interactive) {
  last = [text, interactive];
  out.innerHTML = md.render(text);
  if (interactive) out.querySelectorAll('pre:not([data-draw])').forEach(addCopyButton);
  const done = Promise.all([...out.querySelectorAll('pre[data-draw]')]
    .map((pre) => draw(pre, interactive)));
  if (!interactive) return done;
  out.querySelectorAll('li[data-line] input.task-list-item-checkbox').forEach((box) => {
    box.disabled = false;
    box.addEventListener('click', (event) => {
      // The box changes when the note's text has, and the page is redrawn.
      event.preventDefault();
      tellApp({ toggleLine: Number(box.closest('li[data-line]').dataset.line) });
    });
  });
  return done;
}

// A copy takes the Markdown of the blocks the selection touches, whole, so
// that it pastes into a note as it was written. Apps that take rich text get
// the selection as shown.
document.addEventListener('copy', (event) => {
  const selection = window.getSelection();
  if (!last || selection.isCollapsed || !selection.rangeCount) return;
  const range = selection.getRangeAt(0);
  // Not a block the selection only ends at the start of, as after a triple click.
  const touched = [...out.querySelectorAll('[data-src]')].filter((element) => {
    const contents = document.createRange();
    contents.selectNodeContents(element);
    return range.compareBoundaryPoints(Range.START_TO_END, contents) > 0
      && range.compareBoundaryPoints(Range.END_TO_START, contents) < 0;
  });
  if (!touched.length) return;
  // The innermost block at each end of the selection; else, for an end
  // between blocks, the outermost lines of the innermost blocks selected.
  const at = (node, offset, after) => {
    if (node.nodeType === Node.ELEMENT_NODE) node = node.childNodes[after ? offset - 1 : offset] || node;
    for (; node && node !== out; node = node.parentNode) {
      if (touched.includes(node)) return node.dataset.src.split(',').map(Number);
    }
  };
  const leaves = touched.filter((element) =>
    !touched.some((other) => other !== element && element.contains(other)))
    .map((element) => element.dataset.src.split(',').map(Number));
  const start = (at(range.startContainer, range.startOffset, false)
    || [Math.min(...leaves.map(([from]) => from))])[0];
  const end = (at(range.endContainer, range.endOffset, true)
    || [0, Math.max(...leaves.map(([, to]) => to))])[1];
  const html = document.createElement('div');
  html.append(range.cloneContents());
  event.clipboardData.setData('text/plain',
    last[0].split(/\r\n?|\n/).slice(start, end).join('\n').replace(/\n+$/, ''));
  event.clipboardData.setData('text/html', html.innerHTML);
  event.preventDefault();
});

// Diagrams have the theme's colors drawn into them.
dark.addEventListener('change', () => {
  drawn.clear();
  if (last) render(...last);
});

function setFontSize(pixels) {
  out.style.fontSize = pixels + 'px';
}

// `fraction` is how far down the editor is, from 0 to 1.
function setScroll(fraction) {
  const range = document.documentElement.scrollHeight - window.innerHeight;
  window.scrollTo(0, range > 0 ? fraction * range : 0);
}
