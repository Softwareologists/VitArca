/**
 * Starts the hero chart when it comes into view, then draws the strand through every knot
 * and fills it in as the reader scrolls.
 */
(() => {
  document.documentElement.classList.add('js');
  const chart = document.querySelector('.hero-chart');
  if (chart && 'IntersectionObserver' in window) {
    const seen = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) {
        chart.classList.add('play');
        seen.disconnect();
      }
    }, { threshold: 0.5 });
    seen.observe(chart);
  } else if (chart) {
    chart.classList.add('play');
  }

  const track = document.querySelector('.track');
  if (!track) return;
  const svg = track.querySelector('.strand');
  const ghost = svg.querySelector('.ghost');
  const drawn = svg.querySelector('.drawn');
  const knots = [...track.querySelectorAll('.knot')];
  const still = window.matchMedia('(prefers-reduced-motion: reduce)');
  let length = 0;
  let points = [];
  let queued = false;

  function layout() {
    const box = track.getBoundingClientRect();
    svg.setAttribute('viewBox', `0 0 ${box.width} ${box.height}`);
    points = knots.map((knot) => {
      const r = knot.getBoundingClientRect();
      return [r.left + r.width / 2 - box.left, r.top + r.height / 2 - box.top];
    });
    const d = points.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)}`).join(' ');
    ghost.setAttribute('d', d);
    drawn.setAttribute('d', d);
    length = drawn.getTotalLength();
    drawn.style.strokeDasharray = `${length} ${length}`;
    track.classList.add('has-strand');
    update();
  }

  function lengthAtY(y) {
    let lo = 0;
    let hi = length;
    for (let i = 0; i < 24; i += 1) {
      const mid = (lo + hi) / 2;
      if (drawn.getPointAtLength(mid).y < y) lo = mid;
      else hi = mid;
    }
    return lo;
  }

  function update() {
    queued = false;
    const reach = still.matches
      ? Infinity
      : window.innerHeight * 0.62 - track.getBoundingClientRect().top;
    const shown = reach === Infinity ? length : lengthAtY(reach);
    drawn.style.strokeDashoffset = `${length - shown}`;
    knots.forEach((knot, i) => knot.classList.toggle('lit', points[i][1] <= reach + 1));
  }

  function queue() {
    if (queued) return;
    queued = true;
    window.requestAnimationFrame(update);
  }

  window.addEventListener('scroll', queue, { passive: true });
  window.addEventListener('resize', layout);
  still.addEventListener('change', update);
  track.querySelectorAll('img').forEach((img) => img.addEventListener('load', layout));
  if (document.fonts) document.fonts.ready.then(layout);
  layout();
})();
