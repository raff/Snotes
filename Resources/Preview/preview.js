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
  .use(window.markdownitFootnote);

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
  '<div class="katex-display">' + mathHTML(tokens[index].content, true) + '</div>\n';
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

function render(text) {
  out.innerHTML = md.render(text);
}

function setFontSize(pixels) {
  out.style.fontSize = pixels + 'px';
}

// `fraction` is how far down the editor is, from 0 to 1.
function setScroll(fraction) {
  const range = document.documentElement.scrollHeight - window.innerHeight;
  window.scrollTo(0, range > 0 ? fraction * range : 0);
}
