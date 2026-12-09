// Wowhead BiS guide exporter (manual refresh of a single guide).
//
// 1. Open a Wowhead Forever BiS guide, e.g.
//      https://www.wowhead.com/forever/guide/classes/mage/frost/bis-gear
// 2. Paste this file into the browser console (F12 > Console).
// 3. Move the downloaded wowhead-<class>-<spec>.json into tools/raw/guides/
// 4. Run: python tools/build_data.py
//
// It captures every table in the guide body that links to items, with the headings above it.
// tools/build_data.py decides which tables are BiS lists (header Rank | Item | Source).
//
// The same script exports an "Enchants & Consumables" guide, e.g.
//      https://www.wowhead.com/forever/guide/classes/mage/frost/enchants-consumables-pve-dps
// Move that download (wowhead-extras-<class>-<spec>-<role>.json) into tools/raw/extras/ instead.
(() => {
  const REF = /(item|npc|zone|quest|spell|object|faction|currency|skill)=(\d+)/;
  const ref = (a) => {
    const m = (a.getAttribute('href') || '').match(REF);
    return m ? [m[1], Number(m[2]), a.textContent.trim()] : null;
  };
  const clean = (el) => el.textContent.trim().replace(/\s+/g, ' ');

  const root = document.querySelector('#guide-body');
  if (!root) throw new Error('No #guide-body found: is this a Wowhead guide page?');

  // Nearest H2/H3/H4 above a table, walking up through wrappers.
  const headings = (table) => {
    const out = {};
    for (let el = table; el && el !== root; el = el.parentElement) {
      for (let p = el.previousElementSibling; p; p = p.previousElementSibling) {
        if (/^H[2-4]$/.test(p.tagName) && !out[p.tagName]) out[p.tagName] = clean(p);
      }
    }
    return out;
  };

  // Enchants & Consumables guides: enchants link to spells, and a heading only counts until the next
  // higher one, so headings are tracked in document order.
  const extras = location.pathname.match(/\/([^/]+)\/([^/]+)\/enchants-consumables-pve-([a-z]+)$/i);
  const inOrder = new Map();
  if (extras) {
    let h = { H2: '', H3: '', H4: '' };
    for (const el of root.querySelectorAll('h2,h3,h4,table')) {
      if (el.tagName === 'TABLE') inOrder.set(el, { ...h });
      else if (el.tagName === 'H2') h = { H2: clean(el), H3: '', H4: '' };
      else if (el.tagName === 'H3') h = { ...h, H3: clean(el), H4: '' };
      else h = { ...h, H4: clean(el) };
    }
  }

  const tables = [];
  for (const table of root.querySelectorAll('table')) {
    if (!table.querySelector(extras ? 'a[href*="item="],a[href*="spell="]' : 'a[href*="item="]')) continue;
    if (extras && table.querySelector('table')) continue;
    const trs = [...table.querySelectorAll('tr')];
    const h = extras ? inOrder.get(table) : headings(table);
    tables.push({
      h2: h.H2 || '', h3: h.H3 || '', h4: h.H4 || '',
      head: [...trs[0].children].map(clean),
      rows: trs.slice(1).map((tr) => [...tr.children].map((c) => ({
        t: clean(c),
        r: [...c.querySelectorAll('a[href]')].map(ref).filter(Boolean),
      }))),
    });
  }

  const key = extras
    ? [extras[1], extras[2], extras[3].toLowerCase()].join('/')
    : location.pathname.replace('/forever/guide/classes/', '');
  const out = { [key]: { url: location.pathname, title: document.title, at: new Date().toISOString(), tables } };
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([JSON.stringify(out)], { type: 'application/json' }));
  a.download = extras
    ? 'wowhead-extras-' + key.split('/').join('-') + '.json'
    : 'wowhead-' + key.split('/').slice(0, 2).join('-') + '.json';
  document.body.appendChild(a);
  a.click();
  console.log(`Exported ${tables.length} tables from ${key}`);
})();
