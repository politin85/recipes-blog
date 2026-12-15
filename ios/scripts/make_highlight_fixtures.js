#!/usr/bin/env node
// Builds RecipesTests/HighlightFixtures.json: the output of the website's own
// step-text functions (lifted verbatim from ../recipe.html) for every live recipe,
// so the Swift port can be checked against the real thing.
// Run from the ios/ directory: node scripts/make_highlight_fixtures.js
const fs = require('fs');
const path = require('path');

const API = 'https://tts-proxy-production-675e.up.railway.app';
const html = fs.readFileSync(path.join(__dirname, '..', '..', 'recipe.html'), 'utf8');

function slice(from, to) {
  const a = html.indexOf(from);
  const b = html.indexOf(to, a);
  if (a < 0 || b < 0) throw new Error(`could not find block: ${from}`);
  return html.slice(a, b);
}

const source = [
  slice('const FRACS', '// ── Hero'),
  slice('function cleanStepText(text)', 'function stepTimerList(s)'),
  slice('const _AMOUNT_STRIP_RE', 'function setOpen(sid, open)'),
].join('\n');

const site = new Function(`
  let recipe, ratio = 1;
  ${source}
  function mentions(ing, text) {
    const variants = [...new Set([ing.display_name, ing.name].filter(Boolean).map(n => n.trim()).filter(Boolean))]
      .sort((a, b) => b.length - a.length)
      .map(v => v.replace(/[.*+?^\${}()|[\\]\\\\]/g, '\\\\$&').replace(/\\s+/g, '\\\\s+'));
    if (!variants.length) return false;
    const sfx = /\\s/.test((ing.display_name || ing.name || '').trim()) ? '' : _ING_SUFFIX;
    const re = new RegExp(\`(^|\${_ING_BOUNDARY})(?:\${_ING_PREFIX_ALT})?(?:\${variants.join('|')})\${sfx}(?=$|\${_ING_BOUNDARY})\`);
    return re.test(text);
  }
  return {
    formatAmount,
    formatDuration,
    cleanStepText,
    mentions,
    highlight(r, rt, text) {
      recipe = r; ratio = rt;
      return highlightIngredients(text);
    },
  };
`)();

(async () => {
  const list = await (await fetch(`${API}/api/recipes`)).json();
  const out = { amounts: [], durations: [], recipes: [] };

  for (const unit of [null, 'גרם', 'ג׳', 'מ״ל', 'מ"ל', 'כפית', 'כפות', 'כפית שטוחה', 'ליטר', 'קילו', 'יח׳', 'שיניים']) {
    for (const n of [0, 0.1, 0.124, 0.125, 0.25, 0.3, 0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 2.75, 3, 7.5, 9.7, 70, 166.5, 333.3, 1000]) {
      out.amounts.push({ n, unit, text: site.formatAmount(n, unit) });
    }
  }
  for (const m of [0, 5, 45, 59, 60, 75, 90, 363, 381, 1440]) out.durations.push({ m, text: site.formatDuration(m) });

  for (const row of list) {
    const r = await (await fetch(`${API}/api/recipes/${row.id}`)).json();
    const base = r.servings || 1;
    const fixture = {
      id: r.id,
      servings: r.servings,
      ingredients: r.ingredients.map(({ id, name, display_name, amount, unit, note }) => ({ id, name, display_name, amount, unit, note })),
      steps: [],
    };
    for (const s of r.steps) {
      fixture.steps.push({
        text: s.text,
        cleaned: site.cleanStepText(s.text),
        mentions: r.ingredients.map(ing => site.mentions(ing, s.text || '')),
        cases: [1, 3, 0.5, 1.5 / base].map(rt => ({ ratio: rt, html: site.highlight(r, rt, site.cleanStepText(s.text)) })),
      });
    }
    out.recipes.push(fixture);
  }

  const dest = path.join(__dirname, '..', 'RecipesTests', 'HighlightFixtures.json');
  fs.writeFileSync(dest, JSON.stringify(out));
  const steps = out.recipes.reduce((n, r) => n + r.steps.length, 0);
  console.log(`wrote ${out.recipes.length} recipes, ${steps} steps → ${dest}`);
})();
