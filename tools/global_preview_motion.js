/* Private preview: motion supports inspection and interaction, not decoration. */
(() => {
  'use strict';
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const ease = 'cubic-bezier(0.16, 1, 0.3, 1)';
  const animations = new Map();
  function animate(el, frames, duration = 300) {
    if (!el || motion.matches || !el.animate || document.hidden) return;
    animations.get(el)?.cancel();
    const a = el.animate(frames, {duration, easing: ease});
    animations.set(el, a);
    const cleanup = () => { if (animations.get(el) === a) animations.delete(el); };
    a.finished.then(cleanup, cleanup);
  }
  motion.addEventListener('change', () => {
    if (motion.matches) {
      for (const a of animations.values()) a.cancel();
      animations.clear();
    }
  });

  // The original recording remains the focal cinematic moment. Pause when
  // offscreen, hidden, or inspecting another screenshot; remember manual pause.
  const video = document.getElementById('hero-video');
  const toggle = document.getElementById('hero-motion');
  let inspectorOpen = false;
  if (video && toggle) {
    let wantsPlay = !motion.matches;
    let loaded = false;
    let visible = false;
    let pending = false;
    video.autoplay = false;
    const sync = () => { toggle.textContent = video.paused ? 'Play demo' : 'Pause demo'; };
    function syncPlayback() {
      const allowed = wantsPlay && visible && !document.hidden && !inspectorOpen;
      if (!allowed) { video.pause(); sync(); return; }
      if (pending || !video.paused) return;
      if (!loaded) {
        video.querySelectorAll('source[data-src]').forEach(s => { s.src = s.dataset.src; });
        video.load();
        loaded = true;
      }
      pending = true;
      Promise.resolve(video.play()).then(() => {
        pending = false;
        if (!wantsPlay || !visible || document.hidden || inspectorOpen) video.pause();
        sync();
      }, () => { pending = false; sync(); });
    }
    function measure() {
      const r = video.getBoundingClientRect();
      visible = r.bottom > 0 && r.top < innerHeight;
      syncPlayback();
    }
    video.addEventListener('play', sync);
    video.addEventListener('pause', sync);
    toggle.addEventListener('click', () => {
      wantsPlay = video.paused;
      measure();
    });
    motion.addEventListener('change', () => { wantsPlay = !motion.matches; syncPlayback(); });
    document.addEventListener('visibilitychange', syncPlayback);
    document.addEventListener('preview-inspector-change', syncPlayback);
    if ('IntersectionObserver' in window) {
      new IntersectionObserver(entries => {
        visible = entries[0].isIntersecting;
        syncPlayback();
      }).observe(video);
    } else {
      window.addEventListener('scroll', measure, {passive:true});
      window.addEventListener('resize', measure, {passive:true});
    }
    toggle.hidden = false;
    measure();
  }

  // A short, one-time reveal for the catalog and large device/player media.
  // Nothing is hidden before JS runs; no scroll listeners or layout animation.
  if ('IntersectionObserver' in window && !motion.matches) {
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        observer.unobserve(entry.target);
        animate(entry.target, [
          {opacity: .78, transform: 'translateY(10px)'},
          {opacity: 1, transform: 'translateY(0)'}
        ], 430);
      }
    }, {threshold: .18});
    document.querySelectorAll('.catalog-media, .device-editorial .wide-shot, #player figure')
      .forEach(el => observer.observe(el));
    motion.addEventListener('change', () => { if (motion.matches) observer.disconnect(); });
  }

  // Native disclosure semantics remain intact; animate only newly opened content.
  document.querySelectorAll('.catalog-more, .download-details, .faq-list details, .release-changelog')
    .forEach(details => details.addEventListener('toggle', () => {
      if (!details.open) return;
      [...details.children].filter(el => el.tagName !== 'SUMMARY').forEach(el =>
        animate(el, [{opacity:.68, transform:'translateY(-4px)'}, {opacity:1, transform:'translateY(0)'}], 220));
    }));

  // Screenshot links still work without JS, with modifier keys, or in browsers
  // without dialog support. Native modal provides focus containment and Escape.
  const dialog = document.getElementById('capture-inspector');
  if (!dialog || typeof dialog.showModal !== 'function') return;
  const picture = dialog.querySelector('img');
  const label = dialog.querySelector('#capture-inspector-title');
  const close = dialog.querySelector('button');
  let trigger = null;
  document.querySelectorAll('main a.capture-screen').forEach(link => {
    link.setAttribute('aria-haspopup', 'dialog');
    link.addEventListener('click', event => {
      if (event.defaultPrevented || event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      const img = link.querySelector('img');
      if (!img) return;
      event.preventDefault();
      trigger = link;
      label.textContent = img.alt;
      picture.alt = img.alt;
      picture.src = link.href;
      dialog.showModal();
      inspectorOpen = true;
      document.dispatchEvent(new Event('preview-inspector-change'));
      document.documentElement.classList.add('inspector-open');
      close.focus({preventScroll:true});
      animate(dialog, [{opacity:0, transform:'scale(.985)'},{opacity:1,transform:'scale(1)'}], 340);
    });
  });
  close.addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', event => { if (event.target === dialog) dialog.close(); });
  dialog.addEventListener('close', () => {
    animations.get(dialog)?.cancel();
    inspectorOpen = false;
    document.dispatchEvent(new Event('preview-inspector-change'));
    document.documentElement.classList.remove('inspector-open');
    trigger?.focus({preventScroll:true});
    picture.removeAttribute('src');
    trigger = null;
  });
})();
