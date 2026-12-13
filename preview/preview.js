'use strict';
// Preview of Sprites/cats.json: gallery of all animations + simulated Touch Bar.
const BAR_W = 1085, BAR_H = 30;
const GALLERY_SCALE = 8;

function renderFrame(rows, palette) {
  const h = rows.length, w = rows[0].length;
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  const g = c.getContext('2d');
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const ch = rows[y][x];
      if (ch === '.') continue;
      g.fillStyle = palette[ch];
      g.fillRect(x, y, 1, 1);
    }
  }
  return c;
}

function loadEffects(json) {
  const fx = {};
  for (const [name, e] of Object.entries(json.effects || {})) {
    const frames = e.frames.map(f => renderFrame(f, e.palette));
    fx[name] = { anims: { loop: { fps: e.fps, frames } }, w: frames[0].width, h: frames[0].height };
  }
  return fx;
}

function loadCats(json) {
  const cats = {};
  for (const [name, cat] of Object.entries(json.cats)) {
    const anims = {};
    let w = 0, h = 0;
    for (const [an, a] of Object.entries(cat.animations)) {
      const frames = a.frames.map(f => renderFrame(f, cat.palette));
      w = frames[0].width; h = frames[0].height;
      anims[an] = { fps: a.fps, frames };
    }
    cats[name] = { anims, w, h };
  }
  return cats;
}

function buildGallery(cats, effects) {
  const root = document.getElementById('gallery');
  const entries = [];
  const all = Object.entries(cats).concat(Object.entries(effects).map(([n, e]) => ['effect ' + n, e]));
  for (const [name, cat] of all) {
    for (const [an, a] of Object.entries(cat.anims)) {
      const box = document.createElement('div');
      box.className = 'anim';
      const label = document.createElement('div');
      label.className = 'label';
      label.textContent = `${name} / ${an}: ${a.frames.length} kl., ${a.fps} fps`;
      const c = document.createElement('canvas');
      c.width = cat.w; c.height = cat.h;
      c.style.width = cat.w * GALLERY_SCALE + 'px';
      c.style.height = cat.h * GALLERY_SCALE + 'px';
      box.append(label, c);
      root.append(box);
      entries.push({ ctx: c.getContext('2d'), a, w: cat.w, h: cat.h });
    }
  }
  return entries;
}

// Always a valid index, even for negative or NaN time.
function frameIndex(t, a) {
  const n = a.frames.length;
  const i = Math.floor(t * a.fps);
  return Number.isFinite(i) ? ((i % n) + n) % n : 0;
}

// ---- simulated Touch Bar -------------------------------------------------
class Actor {
  constructor(cat, x) {
    this.cat = cat; this.x = x; this.dir = 1;
    this.anim = 'walk'; this.animT = 0;
    this.speed = 0;          // px/s along dir
    this.hidden = false;
    this.timer = 2 + Math.random() * 3;
  }
  set(anim, speed) {
    if (this.anim !== anim) { this.anim = anim; this.animT = 0; }
    this.speed = speed;
  }
  update(dt, bounce) {
    this.animT += dt;
    this.x += this.dir * this.speed * dt;
    const max = BAR_W - this.cat.w;
    if (this.x < 0) { this.x = 0; if (bounce) this.dir = 1; }
    if (this.x > max) { this.x = max; if (bounce) this.dir = -1; }
  }
  draw(ctx) {
    if (this.hidden) return;
    const a = this.cat.anims[this.anim];
    const f = a.frames[frameIndex(this.animT, a)];
    const y = BAR_H - this.cat.h;
    ctx.save();
    if (this.dir < 0) {
      ctx.translate(Math.round(this.x) + this.cat.w, y);
      ctx.scale(-1, 1);
      ctx.drawImage(f, 0, 0);
    } else {
      ctx.drawImage(f, Math.round(this.x), y);
    }
    ctx.restore();
  }
}

function startBar(cats, effects, status) {
  const canvas = document.getElementById('bar');
  const ctx = canvas.getContext('2d');
  ctx.imageSmoothingEnabled = false;
  const ginger = new Actor(cats.ginger, 200);
  const calico = new Actor(cats.calico, 700);
  calico.dir = -1;
  const actors = [ginger, calico];
  let mode = 'wander';
  let scene = null;

  function wander(a, dt) {
    a.timer -= dt;
    if (a.timer <= 0) {
      const r = Math.random();
      if (r < 0.55) { a.set('walk', 28 + Math.random() * 14); if (Math.random() < 0.4) a.dir = -a.dir; a.timer = 3 + Math.random() * 4; }
      else if (r < 0.75) { a.set('sit', 0); a.timer = 2 + Math.random() * 3; }
      else if (r < 0.9) { a.set('groom', 0); a.timer = 2 + Math.random() * 2; }
      else { a.set('sleep', 0); a.timer = 3 + Math.random() * 3; }
    }
    a.update(dt, true);
  }

  function setStatus(s) { status.textContent = s; }

  function startChase() {
    // ginger chases calico for 4 s, then they swap roles for another 4 s
    let [lead, follow] = [calico, ginger];
    lead.dir = lead.x < BAR_W / 2 ? 1 : -1;
    follow.dir = lead.dir;
    scene = { t: 0, lead, follow, swapped: false };
    mode = 'chase';
    setStatus('Gonitwa…');
  }
  function chaseStep(dt) {
    const s = scene;
    s.t += dt;
    if (s.t > 4 && !s.swapped) {
      [s.lead, s.follow] = [s.follow, s.lead];
      s.swapped = true;
      s.lead.dir = s.follow.dir = -s.lead.dir;
    }
    if (s.t > 8) { mode = 'wander'; actors.forEach(a => { a.timer = 0.5; a.set('walk', 30); }); setStatus(''); return; }
    s.lead.set('run', 150);
    // follower keeps a gap behind the leader
    const gap = (s.lead.x - s.follow.x) * s.lead.dir;   // > 0 when follower is behind
    s.follow.set('run', gap > 26 ? 165 : 135);
    s.lead.update(dt, false); s.follow.update(dt, false);
    // turn both at the strip ends
    const max = BAR_W - s.lead.cat.w;
    if ((s.lead.x <= 0 && s.lead.dir < 0) || (s.lead.x >= max && s.lead.dir > 0)) { s.lead.dir *= -1; }
    const fmax = BAR_W - s.follow.cat.w;
    if ((s.follow.x <= 0 && s.follow.dir < 0) || (s.follow.x >= fmax && s.follow.dir > 0)) { s.follow.dir *= -1; }
    s.follow.dir = Math.sign(s.lead.x - s.follow.x) || s.follow.dir;
  }

  function startSleep() {
    const cx = 380 + Math.random() * 300;
    scene = { t: 0, phase: 'walk', targets: [cx, cx + ginger.cat.w + 2] };
    mode = 'sleep';
    setStatus('Idą spać…');
  }
  function sleepStep(dt) {
    const s = scene;
    s.t += dt;
    if (s.phase === 'walk') {
      let done = 0;
      actors.forEach((a, i) => {
        const d = s.targets[i] - a.x;
        if (Math.abs(d) < 2) { a.x = s.targets[i]; a.dir = 1; a.set('sit', 0); done++; }
        else { a.dir = Math.sign(d); a.set('walk', 40); a.update(dt, false); }
      });
      if (done === 2) { s.phase = 'sleep'; s.t = 0; actors.forEach(a => a.set('sleep', 0)); setStatus('Śpią razem'); }
    } else if (s.t > 8) {
      mode = 'wander';
      actors.forEach(a => { a.timer = 0.5; a.set('walk', 30); });
      setStatus('');
    } else {
      actors.forEach(a => a.update(dt, false));
    }
  }


  // ---- fight: run together -> cloud with particles -> burst apart ----
  const cloud = effects.fightCloud;
  let particles = [];
  function spawn(kind, x, y, vx, vy, life) { if (particles.length < 60) particles.push({ kind, x, y, vx, vy, life, max: life }); }
  function rnd(a, b) { return a + Math.random() * (b - a); }
  function startFight() {
    const [l, r] = ginger.x <= calico.x ? [ginger, calico] : [calico, ginger];
    l.dir = 1; r.dir = -1;
    actors.forEach(a => { a.hidden = false; a.set('run', 130); });
    particles = [];
    scene = { phase: 'approach', t: 0, acc: { dust: 0, star: 0, fur: 0 } };
    mode = 'fight';
    setStatus('Bójka…');
  }
  function endCloud(s) {
    const [l, r] = ginger.x <= calico.x ? [ginger, calico] : [calico, ginger];
    for (let i = 0; i < 15; i++) spawn('dust', s.cx + rnd(-14, 14), rnd(2, 14), rnd(-60, 60), rnd(10, 40), rnd(0.3, 0.7));
    l.x = s.cx - l.cat.w - 2; l.dir = -1;
    r.x = s.cx + 2; r.dir = 1;
    l.x = Math.max(0, Math.min(BAR_W - l.cat.w, l.x));
    r.x = Math.max(0, Math.min(BAR_W - r.cat.w, r.x));
    actors.forEach(a => { a.hidden = false; a.set('run', 110); });
    s.phase = 'burst'; s.t = 0;
  }
  function fightStep(dt) {
    const s = scene;
    s.t += dt;
    if (s.phase === 'approach') {
      actors.forEach(a => a.update(dt, false));
      const [l, r] = ginger.x <= calico.x ? [ginger, calico] : [calico, ginger];
      const overlap = Math.min(l.x + l.cat.w, r.x + r.cat.w) - Math.max(l.x, r.x);
      if (overlap >= 4 || s.t > 8) {
        const mid = (l.x + l.cat.w / 2 + r.x + r.cat.w / 2) / 2;
        s.cx0 = Math.max(cloud.w / 2, Math.min(BAR_W - cloud.w / 2, mid));
        s.cx = s.cx0; s.phase = 'cloud'; s.t = 0; s.dur = 2.5;
        actors.forEach(a => { a.hidden = true; a.speed = 0; });
      }
    } else if (s.phase === 'cloud') {
      s.cx = Math.max(cloud.w / 2, Math.min(BAR_W - cloud.w / 2, s.cx0 + 6 * Math.sin(s.t * 3)));
      s.bounce = Math.abs(Math.sin(s.t * 12)) * 3;
      const em = (k, rate, f) => { s.acc[k] += rate * dt; while (s.acc[k] >= 1) { s.acc[k] -= 1; f(); } };
      em('dust', 20, () => { const sd = Math.random() < .5 ? -1 : 1; spawn('dust', s.cx + sd * cloud.w / 2 * rnd(.6, 1), rnd(2, 20), sd * rnd(20, 60), rnd(10, 40), rnd(0.3, 0.7)); });
      em('star', 3, () => spawn('star', s.cx + rnd(-16, 16), 24 + rnd(0, 3), rnd(-10, 10), rnd(20, 40), rnd(0.5, 0.8)));
      em('fur', 6, () => spawn(Math.random() < .5 ? 'furG' : 'furW', s.cx + rnd(-14, 14), rnd(8, 20), rnd(-40, 40), rnd(10, 40), rnd(0.6, 1.0)));
      if (s.t >= s.dur) endCloud(s);
    } else {
      actors.forEach(a => a.update(dt, false));
      if (s.t > 0.8) { mode = 'wander'; actors.forEach(a => { a.timer = 0.3; a.set('sit', 0); }); setStatus(''); }
    }
  }
  function stepParticles(dt) {
    for (const p of particles) { p.x += p.vx * dt; p.y += p.vy * dt; p.vy -= 80 * dt; p.life -= dt; }
    particles = particles.filter(p => p.life > 0 && p.y >= 0 && p.x > -10 && p.x < BAR_W + 10);
  }
  const PCOL = { dust: ['#D9D2C5', '#B8AE9E'], furG: '#E58A2E', furW: '#F6E7D2', star: '#FFD84A' };
  function drawFight(ctx) {
    const s = scene;
    if (mode === 'fight' && s.phase === 'cloud') {
      const a = cloud.anims.loop;
      const f = a.frames[frameIndex(s.t, a)];
      const top = 30 - cloud.h - Math.min(s.bounce, 30 - cloud.h);
      ctx.save();
      if (Math.floor(s.t / 0.25) % 2) { ctx.translate(Math.round(s.cx) + cloud.w / 2, top); ctx.scale(-1, 1); ctx.drawImage(f, 0, 0); }
      else ctx.drawImage(f, Math.round(s.cx - cloud.w / 2), top);
      ctx.restore();
    }
    for (const p of particles) {
      const x = Math.round(p.x), y = Math.round(BAR_H - p.y);
      if (p.kind === 'star') {
        ctx.fillStyle = PCOL.star; ctx.fillRect(x - 1, y, 3, 1); ctx.fillRect(x, y - 1, 1, 3);
        ctx.fillStyle = '#FFFFFF'; ctx.fillRect(x, y, 1, 1);
      } else if (p.kind === 'dust') {
        ctx.fillStyle = PCOL.dust[(Math.floor(p.max * 100) % 2)]; const z = p.life > p.max / 2 ? 2 : 1; ctx.fillRect(x, y, z, z);
      } else { ctx.fillStyle = PCOL[p.kind]; ctx.fillRect(x, y, 1, 1); }
    }
  }
  document.getElementById('fight').onclick = startFight;
  document.getElementById('chase').onclick = startChase;
  document.getElementById('sleep').onclick = startSleep;

  return function tick(dt) {
    if (mode === 'wander') actors.forEach(a => wander(a, dt));
    else if (mode === 'chase') chaseStep(dt);
    else if (mode === 'fight') fightStep(dt);
    else sleepStep(dt);
    stepParticles(dt);
    ctx.clearRect(0, 0, BAR_W, BAR_H);
    actors.forEach(a => a.draw(ctx));
    drawFight(ctx);
  };
}

async function main() {
  const res = await fetch('../Sprites/cats.json');
  if (!res.ok) throw new Error('cats.json: HTTP ' + res.status);
  const json = await res.json();
  const cats = loadCats(json);
  const effects = loadEffects(json);
  const gallery = buildGallery(cats, effects);
  const barTick = startBar(cats, effects, document.getElementById('status'));
  let last = performance.now();
  function frame(now) {
    const dt = Math.max(0, Math.min(0.1, (now - last) / 1000));
    last = now;
    for (const e of gallery) {
      const f = e.a.frames[frameIndex(now / 1000, e.a)];
      e.ctx.clearRect(0, 0, e.w, e.h);
      e.ctx.drawImage(f, 0, 0);
    }
    barTick(dt);
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
}

main().catch(e => { document.getElementById('error').textContent = String(e); console.error(e); });
