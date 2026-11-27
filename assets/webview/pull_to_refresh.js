(() => {
  if (window.__metapimPullRefresh || !window.MetapiMPullRefresh) return;
  window.__metapimPullRefresh = true;
  let start;
  const options = { passive: true, capture: true };
  const atTop = (nodes) => nodes.every((node) => node.scrollTop <= 1);
  document.addEventListener('touchstart', (event) => {
    start = undefined;
    const target = event.target;
    if (event.touches.length !== 1 || !target?.closest ||
        target.closest('input, textarea, select, [contenteditable], dialog, [role="dialog"]')) return;
    const scrollers = [document.scrollingElement].filter(Boolean);
    for (let node = target; node; node = node.parentElement) {
      if (node.scrollHeight > node.clientHeight &&
          /^(auto|scroll)$/.test(window.getComputedStyle(node).overflowY)) scrollers.push(node);
    }
    if (atTop(scrollers)) start = { point: event.touches[0], scrollers };
  }, options);
  document.addEventListener('touchmove', (event) => {
    if (!start) return;
    const p = event.touches[0];
    if (event.touches.length !== 1 || p.identifier !== start.point.identifier ||
        p.clientY < start.point.clientY - 12 || !atTop(start.scrollers)) start = undefined;
  }, options);
  document.addEventListener('touchcancel', () => { start = undefined; }, options);
  document.addEventListener('touchend', (event) => {
    const gesture = start;
    start = undefined;
    if (!gesture || event.touches.length || !atTop(gesture.scrollers)) return;
    const p = Array.from(event.changedTouches).find((t) => t.identifier === gesture.point.identifier);
    if (!p) return;
    const dy = p.clientY - gesture.point.clientY;
    const dx = Math.abs(p.clientX - gesture.point.clientX);
    if (dy >= 75 && dy > dx * 1.5) window.MetapiMPullRefresh.postMessage('refresh');
  }, options);
})();
