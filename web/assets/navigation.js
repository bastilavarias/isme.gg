(() => {
  'use strict';
  const menu = document.querySelector('.menu-toggle');
  const links = document.querySelector('#site-links');
  if (menu && links) {
    const compact = matchMedia('(max-width: 940px)');
    const close = (restore = false) => {
      links.classList.remove('is-open');
      menu.setAttribute('aria-expanded', 'false');
      menu.setAttribute('aria-label', 'Open navigation');
      if (restore && compact.matches) menu.focus();
    };
    menu.addEventListener('click', () => {
      if (links.classList.contains('is-open')) return close();
      links.classList.add('is-open');
      menu.setAttribute('aria-expanded', 'true');
      menu.setAttribute('aria-label', 'Close navigation');
      links.querySelector('a')?.focus();
    });
    links.addEventListener('click', event => {
      if (event.target.closest('a')) close();
    });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape' && links.classList.contains('is-open')) close(true);
    });
    document.addEventListener('click', event => {
      if (!event.target.closest('.site-nav')) close();
    });
    compact.addEventListener('change', () => close());
    document.documentElement.classList.add('menu-ready');
  }
  const sticky = document.querySelector('.sticky-download');
  const target = document.querySelector('#download');
  if (sticky && target) {
    const mobile = matchMedia('(max-width: 600px)');
    let queued = false;
    const update = () => {
      queued = false;
      const show = mobile.matches && target.getBoundingClientRect().bottom < 64;
      sticky.hidden = !show;
      document.body.classList.toggle('has-sticky-download', show);
    };
    const schedule = () => {
      if (!queued) { queued = true; requestAnimationFrame(update); }
    };
    window.addEventListener('scroll', schedule, {passive:true});
    window.addEventListener('resize', schedule, {passive:true});
    mobile.addEventListener('change', schedule);
    update();
  }
})();
