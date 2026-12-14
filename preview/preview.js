'use strict';
// Preview of Sprites/cats.json: gallery of all animations + simulated Touch Bar with both pairs.
const BAR_W = 1085, BAR_H = 30;
const GALLERY_SCALE = 8;

const PAIRS = {
  cats: {
    ids: ['ginger', 'calico'],
    cloud: 'fightCloud',
    furColors: ['#E58A2E', '#F6E7D2'],
    sounds: { ginger: 'miau', calico: 'miau' },
  },
  hacziKoralinka: {
    ids: ['haczi', 'koralinka'],
    cloud: 'fightCloudHaczi',
    furColors: ['#4C566A', '#E0842D'],
    sounds: { haczi: 'hau', koralinka: 'miau' },
  },
};

function renderFrame(rows, palette) {
  const h = rows.length, w = rows[0].length;
  let topPad = 0;
  for (let y = 0; y < h; y++) {
    if ([...rows[y]].some(ch => ch !== '.')) break;
    topPad++;
  }
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  c.topPad = topPad;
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

function loadPets(json) {
  const pets = {};
  const merged = Object.assign({}, json.cats || {}, json.dogs || {}, json.pets || {});
  for (const [name, pet] of Object.entries(merged)) {
    const anims = {};
    let w = 0, h = 0;
    for (const [an, a] of Object.entries(pet.animations)) {
      const frames = a.frames.map(f => renderFrame(f, pet.palette));
      w = frames[0].width; h = frames[0].height;
      anims[an] = { fps: a.fps, frames };
    }
    pets[name] = { anims, w, h };
  }
  return pets;
}

function buildGallery(pets, effects) {
  const root = document.getElementById('gallery');
  const entries = [];
  const all = Object.entries(pets).concat(Object.entries(effects).map(([n, e]) => ['effect ' + n, e]));
  for (const [name, pet] of all) {
    for (const [an, a] of Object.entries(pet.anims)) {
      const box = document.createElement('div');
      box.className = 'anim';
      const label = document.createElement('div');
      label.className = 'label';
      label.textContent = `${name} / ${an}: ${a.frames.length} kl., ${a.fps} fps (${pet.w}×${pet.h})`;
      const c = document.createElement('canvas');
      c.width = pet.w; c.height = pet.h;
      c.style.width = pet.w * GALLERY_SCALE + 'px';
      c.style.height = pet.h * GALLERY_SCALE + 'px';
      box.append(label, c);
      root.append(box);
      entries.push({ ctx: c.getContext('2d'), a, w: pet.w, h: pet.h });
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
  constructor(id, pet, x, sound) {
    this.id = id;
    this.cat = pet;
    this.x = x;
    this.dir = 1;
    this.sound = sound;
    this.anim = 'walk';
    this.animT = 0;
    this.speed = 0;          // px/s along dir
    this.hidden = false;
    this.timer = 2 + Math.random() * 3;
    this.jumpTimer = 0;
    this.jumpHeight = 0;
    this.bubbleRemaining = 0;
  }
  set(anim, speed) {
    if (this.anim !== anim) { this.anim = anim; this.animT = 0; }
    this.speed = speed;
  }
  tap() {
    if (this.jumpTimer <= 0) this.jumpTimer = 0.5;
    this.bubbleRemaining = 1.5;
    if (this.anim === 'sleep') { this.set('sit', 0); this.timer = 3; }
  }
  update(dt, bounce) {
    this.animT += dt;
    this.bubbleRemaining = Math.max(0, this.bubbleRemaining - dt);
    if (this.jumpTimer > 0) {
      this.jumpTimer = Math.max(0, this.jumpTimer - dt);
      const s = 1 - this.jumpTimer / 0.5;
      this.jumpHeight = this.jumpTimer > 0 ? 8 * 4 * s * (1 - s) : 0;
    } else {
      this.jumpHeight = 0;
    }
    this.x += this.dir * this.speed * dt;
    const max = BAR_W - this.cat.w;
    if (this.x < 0) { this.x = 0; if (bounce) this.dir = 1; }
    if (this.x > max) { this.x = max; if (bounce) this.dir = -1; }
  }
  draw(ctx) {
    if (this.hidden) return;
    const a = this.cat.anims[this.anim];
    const f = a.frames[frameIndex(this.animT, a)];
    const maxJump = Math.max(0, BAR_H - (this.cat.h - (f.topPad || 0)));
    const j = Math.round(Math.min(this.jumpHeight, maxJump));
    const y = BAR_H - this.cat.h - j;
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
  drawBubble(ctx) {
    if (this.hidden || this.bubbleRemaining <= 0) return;
    ctx.save();
    ctx.font = '500 9px -apple-system, Helvetica, Arial, sans-serif';
    const tw = Math.ceil(ctx.measureText(this.sound).width);
    const bw = tw + 8, bh = 13;
    let bx = this.dir > 0 ? this.x + this.cat.w + 1 : this.x - bw - 1;
    if (bx < 0 || bx + bw > BAR_W) bx = this.dir > 0 ? this.x - bw - 1 : this.x + this.cat.w + 1;
    bx = Math.round(Math.max(0, Math.min(BAR_W - bw, bx)));
    const by = 1;
    ctx.fillStyle = '#fff';
    ctx.strokeStyle = '#000';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.roundRect(bx, by, bw, bh, 4);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#000';
    ctx.textBaseline = 'top';
    ctx.fillText(this.sound, bx + 4, by + 2);
    ctx.restore();
  }
}

function startBar(pets, effects, status) {
  const canvas = document.getElementById('bar');
  const ctx = canvas.getContext('2d');
  ctx.imageSmoothingEnabled = false;

  let currentPairKey = 'cats';
  let pairCfg = PAIRS.cats;
  let actors = [];
  let mode = 'wander';
  let scene = null;
  let particles = [];

  function setStatus(s) { status.textContent = s; }

  function activeCloud() {
    return effects[pairCfg.cloud] || effects.fightCloud;
  }

  function loadPair(key) {
    const cfg = PAIRS[key];
    if (!cfg || !pets[cfg.ids[0]] || !pets[cfg.ids[1]]) return;
    currentPairKey = key;
    pairCfg = cfg;
    const p0 = new Actor(cfg.ids[0], pets[cfg.ids[0]], 220, cfg.sounds[cfg.ids[0]]);
    const p1 = new Actor(cfg.ids[1], pets[cfg.ids[1]], 700, cfg.sounds[cfg.ids[1]]);
    p1.dir = -1;
    actors = [p0, p1];
    mode = 'wander';
    scene = null;
    particles = [];
    setStatus('');
    document.getElementById('pair-cats').classList.toggle('active', key === 'cats');
    document.getElementById('pair-hk').classList.toggle('active', key === 'hacziKoralinka');
  }

  function resetVisibility() {
    actors.forEach(a => { a.hidden = false; });
  }

  function wander(a, dt) {
    a.timer -= dt;
    if (a.timer <= 0) {
      const r = Math.random();
      if (r < 0.55) { a.set('walk', 25 + Math.random() * 10); if (Math.random() < 0.4) a.dir = -a.dir; a.timer = 3 + Math.random() * 4; }
      else if (r < 0.75) { a.set('sit', 0); a.timer = 2 + Math.random() * 3; }
      else if (r < 0.9) { a.set('groom', 0); a.timer = 2 + Math.random() * 2; }
      else { a.set('sleep', 0); a.timer = 3 + Math.random() * 3; }
    }
    a.update(dt, true);
  }

  function startChase() {
    resetVisibility();
    const [lead, follow] = [actors[1], actors[0]];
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
    if (s.t > 8) { mode = 'wander'; actors.forEach(a => { a.timer = 0.5; a.set('walk', 25); }); setStatus(''); return; }
    s.lead.set('run', 110);
    const gap = (s.lead.x - s.follow.x) * s.lead.dir;
    s.follow.set('run', gap > 30 ? 125 : 100);
    s.lead.update(dt, false); s.follow.update(dt, false);
    const max = BAR_W - s.lead.cat.w;
    if ((s.lead.x <= 0 && s.lead.dir < 0) || (s.lead.x >= max && s.lead.dir > 0)) { s.lead.dir *= -1; }
    const fmax = BAR_W - s.follow.cat.w;
    if ((s.follow.x <= 0 && s.follow.dir < 0) || (s.follow.x >= fmax && s.follow.dir > 0)) { s.follow.dir *= -1; }
    s.follow.dir = Math.sign(s.lead.x - s.follow.x) || s.follow.dir;
  }

  function startSleep() {
    resetVisibility();
    const cx = 360 + Math.random() * 300;
    const [l, r] = actors[0].x <= actors[1].x ? [actors[0], actors[1]] : [actors[1], actors[0]];
    const targets = actors[0] === l ? [cx, cx + l.cat.w + 2] : [cx + r.cat.w + 2, cx];
    scene = { t: 0, phase: 'walk', targets };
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
        if (Math.abs(d) < 2) { a.x = s.targets[i]; a.dir = 1; a.set('sit', 0); a.update(dt, false); done++; }
        else { a.dir = Math.sign(d); a.set('walk', 40); a.update(dt, false); }
      });
      if (done === 2) { s.phase = 'sleep'; s.t = 0; actors.forEach(a => a.set('sleep', 0)); setStatus('Śpią razem'); }
    } else if (s.t > 8) {
      mode = 'wander';
      actors.forEach(a => { a.timer = 0.5; a.set('walk', 25); });
      setStatus('');
    } else {
      actors.forEach(a => a.update(dt, false));
    }
  }

  // ---- fight: run together -> cloud with particles -> burst apart ----
  function spawn(kind, x, y, vx, vy, life) { if (particles.length < 60) particles.push({ kind, x, y, vx, vy, life, max: life }); }
  function rnd(a, b) { return a + Math.random() * (b - a); }
  function startFight() {
    resetVisibility();
    const [l, r] = actors[0].x <= actors[1].x ? [actors[0], actors[1]] : [actors[1], actors[0]];
    l.dir = 1; r.dir = -1;
    actors.forEach(a => { a.set('run', 120); });
    particles = [];
    scene = { phase: 'approach', t: 0, acc: { dust: 0, star: 0, fur: 0 } };
    mode = 'fight';
    setStatus('Bójka…');
  }
  function endCloud(s) {
    const [l, r] = actors[0].x <= actors[1].x ? [actors[0], actors[1]] : [actors[1], actors[0]];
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
    const cloud = activeCloud();
    s.t += dt;
    if (s.phase === 'approach') {
      actors.forEach(a => a.update(dt, false));
      const [l, r] = actors[0].x <= actors[1].x ? [actors[0], actors[1]] : [actors[1], actors[0]];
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
      em('fur', 6, () => spawn(Math.random() < .5 ? 'fur0' : 'fur1', s.cx + rnd(-14, 14), rnd(8, 20), rnd(-40, 40), rnd(10, 40), rnd(0.6, 1.0)));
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
  const DUST_COLS = ['#D9D2C5', '#B8AE9E'];
  function drawFight(ctx) {
    const s = scene;
    const cloud = activeCloud();
    if (mode === 'fight' && s && s.phase === 'cloud' && cloud) {
      const a = cloud.anims.loop;
      const f = a.frames[frameIndex(s.t, a)];
      const top = Math.round(BAR_H - cloud.h - Math.min(s.bounce || 0, BAR_H - cloud.h));
      ctx.save();
      if (Math.floor(s.t / 0.25) % 2) { ctx.translate(Math.round(s.cx + cloud.w / 2), top); ctx.scale(-1, 1); ctx.drawImage(f, 0, 0); }
      else ctx.drawImage(f, Math.round(s.cx - cloud.w / 2), top);
      ctx.restore();
    }
    for (const p of particles) {
      const x = Math.round(p.x);
      if (p.kind === 'star') {
        const y = Math.round(BAR_H - p.y);
        ctx.fillStyle = '#FFD84A'; ctx.fillRect(x - 1, y, 3, 1); ctx.fillRect(x, y - 1, 1, 3);
        ctx.fillStyle = '#FFFFFF'; ctx.fillRect(x, y, 1, 1);
      } else if (p.kind === 'dust') {
        const z = p.life > p.max / 2 ? 2 : 1;
        const y = Math.round(BAR_H - p.y - z);
        ctx.fillStyle = DUST_COLS[(Math.floor(p.max * 100) % 2)]; ctx.fillRect(x, y, z, z);
      } else {
        const y = Math.round(BAR_H - p.y - 1);
        ctx.fillStyle = p.kind === 'fur0' ? pairCfg.furColors[0] : pairCfg.furColors[1];
        ctx.fillRect(x, y, 1, 1);
      }
    }
  }

  canvas.addEventListener('click', (ev) => {
    const rect = canvas.getBoundingClientRect();
    const x = (ev.clientX - rect.left) * (BAR_W / rect.width);
    const cloud = activeCloud();
    if (mode === 'fight' && scene && scene.phase === 'cloud' && cloud) {
      if (Math.abs(x - scene.cx) <= cloud.w / 2 + 6) endCloud(scene);
      return;
    }
    for (let i = actors.length - 1; i >= 0; i--) {
      const a = actors[i];
      if (!a.hidden && x >= a.x - 6 && x <= a.x + a.cat.w + 6) {
        a.tap();
        return;
      }
    }
  });

  document.getElementById('pair-cats').onclick = () => loadPair('cats');
  document.getElementById('pair-hk').onclick = () => loadPair('hacziKoralinka');
  document.getElementById('fight').onclick = startFight;
  document.getElementById('chase').onclick = startChase;
  document.getElementById('sleep').onclick = startSleep;

  loadPair(currentPairKey);

  return function tick(dt) {
    if (mode === 'wander') actors.forEach(a => wander(a, dt));
    else if (mode === 'chase') chaseStep(dt);
    else if (mode === 'fight') fightStep(dt);
    else sleepStep(dt);
    stepParticles(dt);
    ctx.clearRect(0, 0, BAR_W, BAR_H);
    actors.forEach(a => a.draw(ctx));
    actors.forEach(a => a.drawBubble(ctx));
    drawFight(ctx);
  };
}

async function main() {
  const res = await fetch('../Sprites/cats.json');
  if (!res.ok) throw new Error('cats.json: HTTP ' + res.status);
  const json = await res.json();
  const pets = loadPets(json);
  const effects = loadEffects(json);
  const gallery = buildGallery(pets, effects);
  const barTick = startBar(pets, effects, document.getElementById('status'));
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
