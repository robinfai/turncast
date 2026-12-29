(() => {
  'use strict';
  const root = document.documentElement;
  const system = window.matchMedia('(prefers-color-scheme: dark)');
  const key = 'turncast-docs-theme';
  let preference = 'auto';
  try {
    const saved = localStorage.getItem(key);
    if (['light', 'dark'].includes(saved)) preference = saved;
  } catch { /* File previews can run without storage. */ }

  function sync() {
    const value = preference === 'auto' ? (system.matches ? 'dark' : 'light') : preference;
    root.dataset.theme = value;
    const filename = key => 'diagrams/' + key + (value === 'dark' ? '' : '-light') + '.svg?v=folio1';
    document.querySelectorAll('[data-plate]').forEach(link => {
      const url = filename(link.dataset.plate);
      link.setAttribute('href', url);
      const img = link.querySelector('img');
      if (img) img.setAttribute('src', url);
    });
    const dialog = document.querySelector('#viewer[open]');
    if (dialog && dialog.dataset.plate) {
      const url = filename(dialog.dataset.plate);
      dialog.querySelector('img').src = url;
      dialog.querySelector('a').href = url;
    }
    document.querySelectorAll('[data-appearance]').forEach(btn =>
      btn.setAttribute('aria-pressed', String(btn.dataset.appearance === preference)));
    document.querySelector('meta[name="theme-color"]').content = value === 'dark' ? '#141311' : '#faf7ef';
  }
  sync();
  system.addEventListener('change', sync);
  document.addEventListener('DOMContentLoaded', () => {
    sync();
    document.querySelector('.appearance').addEventListener('click', event => {
      const choice = event.target.closest('button[data-appearance]');
      if (!choice) return;
      preference = choice.dataset.appearance;
      sync();
      try { localStorage.setItem(key, preference); } catch { /* Keep this page's choice. */ }
    });

    const viewer = document.getElementById('viewer');
    if (typeof viewer.showModal !== 'function') return;
    document.querySelectorAll('.diagram-link').forEach(link => {
      link.addEventListener('click', event => {
        if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
        event.preventDefault();
        viewer.dataset.plate = link.dataset.plate;
        const caption = link.getAttribute('aria-label').replace('放大查看', '');
        viewer.querySelector('strong').textContent = caption;
        const img = viewer.querySelector('img');
        img.src = link.href;
        img.alt = caption;
        viewer.querySelector('a').href = link.href;
        viewer.showModal();
        viewer.querySelector('.plate-scroll').scrollLeft = 0;
      });
    });
    viewer.querySelector('button').addEventListener('click', () => viewer.close());
    viewer.addEventListener('click', e => { if (e.target === viewer) viewer.close(); });
  });
})();
