import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const { items } = JSON.parse(read('../assets/catalog.json'));
const html = read('../remote_web/index.html');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];

// Exercise the page's own catalogue rendering and input handler offline.
function element() {
  return {
    children: [], dataset: {}, value: '',
    append(...nodes) { this.children.push(...nodes); },
    replaceChildren() { this.children = []; },
    classList: { toggle() {} },
    style: { removeProperty() {} },
    querySelectorAll: () => [],
    addEventListener() {}, setAttribute() {}, focus() {},
  };
}
const nodes = new Map();
function byId(id) {
  if (!nodes.has(id)) nodes.set(id, element());
  return nodes.get(id);
}
const context = createContext({
  document: {
    ...element(), body: element(), createElement: element,
    getElementById: byId, querySelector: byId,
  },
  window: { scrollTo() {} }, location: { hash: '' }, history: { replaceState() {} },
  clearTimeout,
  items: [...items, {
    id: 'film', title: 'Open Movies', genre: '动画', summary: '短片',
    episodes: [{ id: 'spring', title: 'Spring in May' }],
  }],
});
await runInContext(script, context);
runInContext('model = { items }', context);
byId('go').onclick();

function search(query) {
  byId('query').value = query;
  byId('query').oninput();
  const visible = byId('shows').children.filter(row => !row.hidden);
  assert.equal(byId('empty').hidden, visible.length > 0);
  return visible.map(row => row.dataset.id);
}

assert.equal(items.length, 8);
const misses = [];
for (const show of items) {
  const initials = show.pinyin.split(' ').map(word => word[0]).join('');
  for (const query of [show.title, initials]) {
    if (!search(query).includes(show.id)) misses.push(query);
  }
}
assert.deepEqual(misses, []);
assert.deepEqual(search('T T F Y S'), ['roof']);
assert.deepEqual(search('yqsg'), ['valley']);
assert.deepEqual(search('海岛悬疑'), ['tide']);
assert.deepEqual(search('退潮线'), ['tide']);
assert.deepEqual(search(' openMOVIES '), ['film']);
assert.deepEqual(search('SPRING IN MAY'), ['film']);
assert.deepEqual(search('does-not-exist'), []);
assert.equal(search('').length, items.length + 1);
console.log('Remote search passed for 8 titles, 8 initials, genres and episodes.');
