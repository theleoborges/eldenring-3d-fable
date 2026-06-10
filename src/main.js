import * as THREE from 'three';
import { World, radialTexture } from './world.js';
import { Player, Enemy, distXZ, dirYaw, angleLerp, angleDiff } from './characters.js';
import { Input } from './input.js';
import { Sfx } from './audio.js';
import { ui } from './ui.js';

// surface runtime errors on screen (and for headless smoke tests)
window.addEventListener('error', (e) => {
  document.getElementById('errlog').textContent += `[err] ${e.message} (${e.filename}:${e.lineno})\n`;
});
window.addEventListener('unhandledrejection', (e) => {
  document.getElementById('errlog').textContent += `[rej] ${e.reason}\n`;
});

const PARAMS = new URLSearchParams(location.search);

const MOB_SPAWNS = [
  { type: 'undead', x: -2.5, z: -28, yaw: 2.6 },
  { type: 'undead', x: 3.0, z: -32.5, yaw: -2.8 },
  { type: 'undead', x: 0.6, z: -47, yaw: 0.2, dormant: true },
  { type: 'storm_sword', x: -3.2, z: -58, yaw: 2.9 },
  { type: 'storm_halberd', x: 3.4, z: -62.5, yaw: -2.9 },
  { type: 'undead', x: -0.5, z: -66.5, yaw: 3.1 },
];

const MESSAGES = [
  { x: 0.4, z: -2.8, text: 'To move, press <b>W A S D</b>. Hold <b>Shift</b> to sprint. Move the <b>mouse</b> to look about thee.' },
  { x: -0.5, z: -13, text: 'In peril, press <b>Space</b> to dodge roll. A well-timed roll passes through harm unscathed.' },
  { x: 0.6, z: -22.5, text: '<b>Left click</b> to attack with thine armament. Press <b>Q</b> to lock onto a foe. Strike again as a blow lands to chain a combo.' },
  { x: -2.2, z: -31, text: 'Hold <b>right click</b> to guard with thy shield. Guarding drains stamina &mdash; let it not reach naught, lest thy guard be broken.' },
  { x: 0.5, z: -44.5, text: 'Press <b>F</b> to drink of the <b>Flask of Crimson Tears</b> and restore HP. Rest at a site of grace to replenish thy flasks.' },
  { x: -0.6, z: -69.5, text: 'Ahead waits a fearsome foe, a soldier in Godrick&rsquo;s service. Traverse the white mist when thou art ready. Shouldst thou fall, thy runes will await thee where thou fell.' },
];

const nullInput = {
  held: () => false, pressed: () => false,
  btnHeld: () => false, btnPressed: () => false,
  moveVec: () => ({ x: 0, y: 0 }),
};

class Game {
  constructor() {
    this.canvas = document.getElementById('game');
    this.renderer = new THREE.WebGLRenderer({ canvas: this.canvas, antialias: true });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.15;

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x05060a);
    this.camera = new THREE.PerspectiveCamera(58, window.innerWidth / window.innerHeight, 0.1, 3200);

    this.input = new Input();
    this.input.attach(this.canvas);
    this.sfx = new Sfx();

    this.world = new World(this.scene);
    this.player = new Player(this.scene);

    this.mobs = [];
    this.uid = 1;
    this.boss = new Enemy(this.scene, 'boss', 0, -99, 0);
    this.boss.id = 'boss';
    this.spawnMobs();

    // camera state
    this.camYaw = Math.PI;
    this.camPitch = 0.24;
    this.camDist = 4.3;
    this.shakeT = 0;
    this.hitstopT = 0;

    // run state
    this.state = 'title'; // title | playing | dead | end
    this.paused = false;
    this.controlsLocked = false;
    this.checkpoint = { x: 0, z: 1.5, yaw: Math.PI };
    this.deaths = 0;
    this.runesEarned = 0;
    this.playT = 0;
    this.bossActive = false;
    this.bossDefeated = false;
    this.bossBarVisible = false;
    this.limgraveShown = false;
    this.graveyardShown = false;
    this.ended = false;
    this.bloodstain = null;
    this.hpChip = { v: 1, delay: 0 };
    this.bossChip = { v: 1, delay: 0 };

    this.buildInteractables();
    this.bindUI();

    window.addEventListener('resize', () => {
      this.camera.aspect = window.innerWidth / window.innerHeight;
      this.camera.updateProjectionMatrix();
      this.renderer.setSize(window.innerWidth, window.innerHeight);
    });

    document.addEventListener('pointerlockchange', () => {
      if (!document.pointerLockElement && this.state === 'playing' && !PARAMS.has('autostart')) {
        this.paused = true;
        ui.showPaused(true);
      }
    });
    ui.pausedEl.addEventListener('click', () => {
      this.paused = false;
      ui.showPaused(false);
      this.canvas.requestPointerLock();
    });

    this.applyDebugParams();

    this.clock = new THREE.Clock();
    this.t = 0;
    this.renderer.setAnimationLoop(() => this.frame());
    window.__game = this;
  }

  // ------------------------------------------------------------------
  spawnMobs() {
    for (const m of this.mobs) {
      this.scene.remove(m.rig.group);
      ui.removeEnemyBar(m.id);
    }
    this.mobs = MOB_SPAWNS.map((s) => {
      const e = new Enemy(this.scene, s.type, s.x, s.z, s.yaw, { dormant: s.dormant });
      e.id = this.uid++;
      return e;
    });
  }

  allEnemies() {
    return this.boss.alive || this.boss.deathT < 6 ? [...this.mobs, this.boss] : this.mobs;
  }

  buildInteractables() {
    const w = this.world;

    // graces
    this.grace1 = w.makeGrace(0, 2.2, 'Cave of Knowledge');
    this.grace2 = w.makeGrace(1.2, -71, 'Stranded Graveyard');
    for (const g of [this.grace1, this.grace2]) {
      g.discovered = false;
      w.addInteractable({
        pos: g.pos, radius: 2.2, label: 'Rest at site of grace',
        action: () => this.restAtGrace(g),
      });
    }

    // tutorial messages
    for (const m of MESSAGES) {
      w.makeMessage(m.x, m.z);
      w.addInteractable({
        pos: new THREE.Vector3(m.x, 0, m.z), radius: 1.7, label: 'Read message',
        action: () => { this.sfx.message(); ui.tutorial(m.text); },
      });
    }

    // fog gate
    this.fogInteract = w.addInteractable({
      pos: new THREE.Vector3(0, 0, -79.2), radius: 2.4, label: 'Traverse the white mist',
      action: () => this.traverseMist(),
    });

    // lift lever
    this.liftInteract = w.addInteractable({
      pos: new THREE.Vector3(0, 0, -115), radius: 2.4, label: 'Activate lift',
      enabled: false,
      action: () => {
        this.sfx.lever();
        this.sfx.liftRumble();
        w.startLift();
      },
    });

    // the great doors
    this.doorInteract = w.addInteractable({
      pos: new THREE.Vector3(0, 14, -130.2), radius: 2.8, label: 'Open the great doors',
      enabled: false,
      action: () => {
        this.sfx.doorCreak();
        w.openDoors();
      },
    });
  }

  bindUI() {
    document.getElementById('start-btn').addEventListener('click', () => this.start());
    document.getElementById('again-btn').addEventListener('click', () => location.reload());
    ui.setFlasks(3, 3);
    ui.setRunes(0);
  }

  applyDebugParams() {
    if (PARAMS.has('open')) {
      this.bossDefeated = true;
      this.boss.alive = false;
      this.boss.state = 'dead';
      this.boss.deathT = 99;
      this.boss.rig.group.visible = false;
      this.world.dissolveFog();
      this.world.openPortcullis();
      this.world.portcullis.position.y = 4.6;
      this.world.liftY = 14;
      this.world.lift.position.y = 14;
      this.world.liftState = 'up';
      this.world.doorState = 'opening';
      this.world._doorT = 0.999;
    }
    if (PARAMS.has('pos')) {
      const [x, z, y] = PARAMS.get('pos').split(',').map(Number);
      this.player.pos.set(x, y || 0, z);
    }
    if (PARAMS.has('autostart')) this.start(true);
  }

  start(auto = false) {
    if (this.state !== 'title') return;
    this.sfx.ensure();
    this.sfx.startAmbient();
    ui.titleScreen.classList.add('hidden');
    ui.showHud(true);
    this.state = 'playing';
    this.playT = 0;
    if (!auto) {
      this.canvas.requestPointerLock();
      ui.fader.style.transition = 'none';
      ui.fader.style.opacity = '1';
      void ui.fader.offsetWidth;
      ui.fade(false, 1400);
      setTimeout(() => ui.center('Cave of Knowledge', 'area', 3.4), 600);
    }
    if (PARAMS.has('boss')) this.traverseMist();
  }

  // ------------------------------------------------------------------
  restAtGrace(g) {
    const p = this.player;
    p.hp = p.maxHp;
    p.stamina = p.maxStamina;
    p.flasks = p.maxFlasks;
    this.checkpoint = { x: g.pos.x, z: g.pos.z + 1.2, yaw: Math.PI };
    this.spawnMobs();
    this.sfx.grace();
    if (!g.discovered) {
      g.discovered = true;
      ui.center('LOST GRACE DISCOVERED', 'felled', 2.6);
      setTimeout(() => ui.center(g.name, 'area', 2.4), 2800);
    } else {
      ui.center('HP and flasks restored', 'notice', 1.8);
    }
  }

  async traverseMist() {
    if (this.bossActive || this.bossDefeated) return;
    this.controlsLocked = true;
    this.fogInteract.enabled = false;
    await ui.fade(true, 380);
    this.player.pos.set(0, 0, -85.2);
    this.player.yaw = this.player.visYaw = Math.PI;
    this.bossActive = true;
    await ui.fade(false, 380);
    this.controlsLocked = false;
    this.sfx.bossRoar();
    ui.showBoss(this.boss.name);
    this.bossBarVisible = true;
    this.bossChip = { v: 1, delay: 0 };
    this.sfx.startBossMusic();
    setTimeout(() => {
      if (this.bossActive && this.boss.state === 'waiting') {
        this.boss.state = 'chase';
        this.boss.stateT = 0;
      }
    }, 750);
  }

  resetBossFight() {
    this.bossActive = false;
    this.bossBarVisible = false;
    ui.hideBoss();
    this.sfx.stopBossMusic();
    this.world.restoreFog();
    this.fogInteract.enabled = true;
    const b = this.boss;
    b.hp = b.maxHp;
    b.phase = 1;
    b.alive = true;
    b.state = 'waiting';
    b.stateT = 0;
    b.cool = 1;
    b.pos.set(b.home.x, 0, b.home.z);
    b.yaw = b.visYaw = b.home.yaw;
  }

  onEnemyDeath(e) {
    if (e.isBoss) {
      this.bossActive = false;
      this.bossDefeated = true;
      this.sfx.stopBossMusic();
      setTimeout(() => {
        this.sfx.felled();
        ui.center('GREAT ENEMY FELLED', 'felled', 3.6);
      }, 600);
      setTimeout(() => {
        this.bossBarVisible = false;
        ui.hideBoss();
        this.world.dissolveFog();
        this.world.openPortcullis();
        this.liftInteract.enabled = true;
        this.sfx.thud();
      }, 2400);
    }
    setTimeout(() => {
      this.player.runes += e.cfg.runes;
      this.runesEarned += e.cfg.runes;
      this.sfx.runePickup();
    }, 500);
  }

  onPlayerDeath() {
    this.deaths++;
    if (this.player.runes > 0) this.dropBloodstain();
    if (this.bossActive) this.resetBossFight();
    this.state = 'dead';
    this.sfx.died();
    setTimeout(() => ui.center('YOU DIED', 'died', 2.8), 500);
    setTimeout(async () => {
      await ui.fade(true, 800);
      this.player.respawn(this.checkpoint.x, this.checkpoint.z, this.checkpoint.yaw);
      this.spawnMobs();
      ui.clearEnemyBars();
      ui.setLockDot(0, 0, false);
      this.camYaw = this.checkpoint.yaw;
      this.camPitch = 0.24;
      this.state = 'playing';
      await ui.fade(false, 800);
    }, 3400);
  }

  dropBloodstain() {
    if (!this.bloodstain) {
      const spr = new THREE.Sprite(new THREE.SpriteMaterial({
        map: radialTexture('rgba(190,255,190,0.95)', 'rgba(60,140,70,0)'),
        blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
      }));
      spr.scale.set(1.0, 1.0, 1);
      this.scene.add(spr);
      this.bloodstain = { spr, value: 0, active: false };
    }
    const b = this.bloodstain;
    b.spr.visible = true;
    b.spr.position.set(this.player.pos.x, this.player.pos.y + 0.45, this.player.pos.z);
    b.value = this.player.runes;
    b.active = true;
    this.player.runes = 0;
  }

  // ------------------------------------------------------------------
  shake(n) { this.shakeT = Math.max(this.shakeT, n); }
  hitstop(n) { this.hitstopT = Math.max(this.hitstopT, n); }

  updateLockOn() {
    const p = this.player;
    const enemies = this.allEnemies();
    if (this.input.pressed('KeyQ')) {
      const candidates = enemies.filter((e) =>
        e.alive && Math.abs(e.pos.y - p.pos.y) < 2.5 && distXZ(e.pos, p.pos) < 22 && e.state !== 'dormant' && e.state !== 'waiting'
      );
      if (!candidates.length) {
        p.lockTarget = null;
      } else if (!p.lockTarget) {
        candidates.sort((a, b) => distXZ(a.pos, p.pos) - distXZ(b.pos, p.pos));
        p.lockTarget = candidates[0];
      } else {
        const i = candidates.indexOf(p.lockTarget);
        p.lockTarget = i === -1 ? candidates[0] : (candidates.length > 1 ? candidates[(i + 1) % candidates.length] : null);
      }
    }
    const t = p.lockTarget;
    if (t && (!t.alive || distXZ(t.pos, p.pos) > 26)) {
      if (!t.alive) {
        const near = this.allEnemies().filter((e) => e.alive && distXZ(e.pos, p.pos) < 12 && Math.abs(e.pos.y - p.pos.y) < 2.5);
        p.lockTarget = near.length ? near[0] : null;
      } else {
        p.lockTarget = null;
      }
    }
  }

  updateCamera(dt) {
    const p = this.player;
    if (!this.paused && document.pointerLockElement) {
      this.camYaw -= this.input.dx * 0.0022;
      this.camPitch = Math.max(-0.3, Math.min(1.15, this.camPitch + this.input.dy * 0.0022));
    }
    if (p.lockTarget) {
      const want = dirYaw(p.pos, p.lockTarget.pos);
      this.camYaw = angleLerp(this.camYaw, want, dt * 4.5);
      this.camPitch += (0.3 - this.camPitch) * Math.min(1, dt * 3);
    }

    const target = new THREE.Vector3(p.pos.x, p.pos.y + 1.65, p.pos.z);
    const f = new THREE.Vector3(Math.sin(this.camYaw), 0, Math.cos(this.camYaw));
    const desired = new THREE.Vector3()
      .copy(target)
      .addScaledVector(f, -this.camDist * Math.cos(this.camPitch));
    desired.y += this.camDist * Math.sin(this.camPitch);

    // pull the camera in if the line of sight leaves walkable space
    const steps = 14;
    let k = 1;
    for (let i = 3; i <= steps; i++) {
      const q = i / steps;
      const sx = target.x + (desired.x - target.x) * q;
      const sz = target.z + (desired.z - target.z) * q;
      if (this.world.floorAt(sx, sz, p.pos.y, 0.18, true) === null) { k = (i - 1) / steps; break; }
    }
    const cam = new THREE.Vector3().lerpVectors(target, desired, Math.max(0.18, k));
    const floorHere = this.world.floorAt(cam.x, cam.z, p.pos.y, 0.1, true);
    if (floorHere !== null) {
      cam.y = Math.min(cam.y, floorHere + 5.4);
      cam.y = Math.max(cam.y, floorHere + 0.4);
    }
    if (this.shakeT > 0) {
      this.shakeT = Math.max(0, this.shakeT - dt * 1.6);
      cam.x += (Math.random() - 0.5) * this.shakeT * 0.3;
      cam.y += (Math.random() - 0.5) * this.shakeT * 0.3;
      cam.z += (Math.random() - 0.5) * this.shakeT * 0.3;
    }
    this.camera.position.copy(cam);
    this.camera.lookAt(target);
  }

  updateInteractions() {
    if (this.state !== 'playing' || this.controlsLocked) { ui.prompt(null); return; }
    const p = this.player;

    if (ui.tutorialOpen()) {
      ui.prompt(null);
      if (this.input.pressed('KeyE') || this.input.pressed('Escape')) ui.tutorial(null);
      return;
    }

    this.liftInteract.enabled = this.bossDefeated && this.world.liftState === 'down';
    this.liftInteract.pos.y = this.world.liftY;
    this.doorInteract.enabled = this.world.doorState === 'closed' && this.bossDefeated;
    this.fogInteract.enabled = !this.bossActive && !this.bossDefeated;

    let best = null, bestD = 1e9;
    for (const it of this.world.interactables) {
      if (!it.enabled) continue;
      const d = distXZ(it.pos, p.pos);
      if (d < it.radius && Math.abs(it.pos.y - p.pos.y) < 2.5 && d < bestD) { best = it; bestD = d; }
    }
    if (best && p.alive && !p.busy()) {
      ui.prompt(`<b>E</b> &mdash; ${best.label}`);
      if (this.input.pressed('KeyE')) best.action();
    } else {
      ui.prompt(null);
    }
  }

  separation() {
    const chars = [this.player, ...this.allEnemies()].filter((c) => c.alive && c.state !== 'dormant');
    for (let i = 0; i < chars.length; i++) {
      for (let j = i + 1; j < chars.length; j++) {
        const a = chars[i], b = chars[j];
        if (Math.abs(a.pos.y - b.pos.y) > 2) continue;
        const dx = b.pos.x - a.pos.x, dz = b.pos.z - a.pos.z;
        const d = Math.hypot(dx, dz);
        const min = a.radius + b.radius;
        if (d > 0.0001 && d < min) {
          const push = (min - d) / 2;
          const nx = dx / d, nz = dz / d;
          this.world.tryMove(a.pos, -nx * push, -nz * push, a.pos.y);
          this.world.tryMove(b.pos, nx * push, nz * push, b.pos.y);
        }
      }
    }
  }

  project(v3) {
    const v = v3.clone().project(this.camera);
    return {
      x: (v.x * 0.5 + 0.5) * window.innerWidth,
      y: (-v.y * 0.5 + 0.5) * window.innerHeight,
      behind: v.z > 1,
    };
  }

  updateHud(dt) {
    const p = this.player;
    const chip = (c, frac) => {
      if (frac < c.v - 0.001) {
        c.delay -= dt;
        if (c.delay <= 0) c.v = Math.max(frac, c.v - dt * 0.5);
      } else {
        c.v = frac;
        c.delay = 0.55;
      }
      return c.v;
    };
    ui.setHP(p.hpFrac, chip(this.hpChip, p.hpFrac));
    ui.setStamina(p.stamina / p.maxStamina);
    ui.setFlasks(p.flasks, p.maxFlasks);
    ui.setRunes(p.runes);

    if (this.bossBarVisible) {
      const bf = Math.max(0, this.boss.hp / this.boss.maxHp);
      ui.setBoss(bf, chip(this.bossChip, bf));
    }

    // small hp bars over recently-damaged mobs
    const now = performance.now() / 1000;
    for (const e of this.mobs) {
      const show = e.alive && now - e.lastDamaged < 5;
      if (!show) { ui.enemyBar(e.id, 0, 0, 0, false); continue; }
      const head = new THREE.Vector3(e.pos.x, e.pos.y + 2.1 * e.cfg.scale, e.pos.z);
      const s = this.project(head);
      ui.enemyBar(e.id, s.x, s.y, e.hp / e.maxHp, !s.behind);
    }

    // lock-on reticle
    const t = p.lockTarget;
    if (t && t.alive) {
      const s = this.project(new THREE.Vector3(t.pos.x, t.pos.y + 1.35 * t.cfg.scale, t.pos.z));
      ui.setLockDot(s.x, s.y, !s.behind);
    } else {
      ui.setLockDot(0, 0, false);
    }
  }

  updateTriggers() {
    const p = this.player;

    // bloodstain pickup
    const b = this.bloodstain;
    if (b && b.active && p.alive && distXZ(b.spr.position, p.pos) < 1.2 && Math.abs(b.spr.position.y - p.pos.y) < 2) {
      b.active = false;
      b.spr.visible = false;
      p.runes += b.value;
      this.sfx.runePickup();
      ui.center('Runes recovered', 'notice', 1.5);
    }

    // lift arrival
    if (this.world.liftState === 'up' && !this.graveyardShown && p.pos.y > 12) {
      this.graveyardShown = true;
      ui.center('Stranded Graveyard', 'area', 3.0);
    }

    // stepping out into Limgrave
    if (this.world.doorState === 'open' && !this.limgraveShown && p.pos.z < -133 && p.pos.y > 12) {
      this.limgraveShown = true;
      this.sfx.felled();
      ui.center('LIMGRAVE', 'area', 4.5);
    }
    if (this.limgraveShown && !this.ended && p.pos.z < -141.5) this.endGame();
  }

  endGame() {
    this.ended = true;
    this.state = 'end';
    document.exitPointerLock?.();
    ui.prompt(null);
    const mins = Math.floor(this.playT / 60);
    const secs = Math.floor(this.playT % 60).toString().padStart(2, '0');
    setTimeout(() => {
      ui.showEnd(
        `Soldier of Godrick felled &mdash; the tutorial is complete.<br/>` +
        `Time: ${mins}:${secs} &nbsp;&middot;&nbsp; Deaths: ${this.deaths} &nbsp;&middot;&nbsp; Runes earned: ${this.runesEarned}`
      );
    }, 1500);
  }

  // ------------------------------------------------------------------
  frame() {
    let dt = Math.min(0.05, this.clock.getDelta());
    if (this.paused) dt = 0;
    this.tick(dt);
    this.renderer.render(this.scene, this.camera);
    this.input.endFrame();
  }

  tick(dt) {
    if (this.hitstopT > 0) {
      this.hitstopT -= dt;
      dt *= 0.12;
    }
    this.t += dt;
    if (this.state === 'playing') this.playT += dt;

    this.world.update(dt, this.t);

    if (this.state !== 'title') {
      const playing = this.state === 'playing' && !this.paused;
      const pInput = playing && !this.controlsLocked && !ui.tutorialOpen() ? this.input : nullInput;

      const ctx = {
        input: pInput,
        camYaw: this.camYaw,
        world: this.world,
        enemies: this.allEnemies(),
        player: this.player,
        sfx: this.sfx,
        ui,
        game: this,
      };

      this.updateLockOn();
      this.player.update(dt, ctx);
      for (const e of this.allEnemies()) e.update(dt, ctx);
      this.separation();
      this.updateInteractions();
      this.updateTriggers();
      this.updateHud(dt);
    }

    this.updateCamera(dt);
  }
}

const game = new Game();

// headless smoke test: /?autostart=1&test=1 — steps the sim deterministically,
// results land in #errlog
if (PARAMS.has('test')) {
  const log = (s) => { document.getElementById('errlog').textContent += s + '\n'; };
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const g = game;
  g.renderer.setAnimationLoop(null);
  const step = (secs) => { for (let i = 0; i < Math.round(secs * 60); i++) g.tick(1 / 60); };

  (async () => {
    try {
      step(0.5);
      // T1: player melee connects
      const e = g.mobs[0];
      g.player.pos.set(e.pos.x, 0, e.pos.z + 1.3);
      g.player.yaw = g.player.visYaw = Math.PI;
      g.player.startAttack('light1', 0.62);
      step(0.8);
      log('T1 player-hits-enemy: ' + (e.hp < e.maxHp ? 'PASS' : 'FAIL') + ' hp=' + e.hp);
      // T2/T3: enemy aggros and lands a hit on a passive player
      step(5);
      log('T2 enemy-aggro: ' + (e.state !== 'idle' ? 'PASS' : 'FAIL') + ' state=' + e.state);
      log('T3 player-damaged: ' + (g.player.hp < g.player.maxHp ? 'PASS' : 'FAIL') + ' hp=' + Math.round(g.player.hp));
      // T4: boss fight starts after traversing the mist
      g.player.hp = g.player.maxHp;
      await g.traverseMist();
      await sleep(900);
      step(1.5);
      log('T4 boss-active: ' + (g.bossActive && g.boss.state !== 'waiting' ? 'PASS' : 'FAIL') + ' bstate=' + g.boss.state);
      // T5/T6: boss death opens the way and awards runes
      g.boss.takeDamage(9999, { sfx: g.sfx, game: g, player: g.player });
      await sleep(3000);
      step(3);
      const gateOpen = !g.world.blockers.find((b) => b.id === 'portcullis') && !g.world.blockers.find((b) => b.id === 'fog');
      log('T5 boss-death-unlocks: ' + (g.bossDefeated && gateOpen ? 'PASS' : 'FAIL'));
      log('T6 runes-awarded: ' + (g.player.runes >= 400 ? 'PASS' : 'FAIL') + ' runes=' + g.player.runes);
      // T7: lift carries the player up; T8: doors open and player reaches Limgrave
      g.player.pos.set(0, 0, -115);
      g.world.startLift();
      step(8);
      log('T7 lift-carries-player: ' + (g.world.liftY >= 14 && g.player.pos.y > 12 ? 'PASS' : 'FAIL') +
        ' lift=' + g.world.liftY.toFixed(1) + ' py=' + g.player.pos.y.toFixed(1));
      g.world.openDoors();
      step(3.5);
      g.player.pos.set(0, 14, -134);
      step(0.5);
      const doorsOpen = g.world.doorState === 'open' && !g.world.blockers.find((b) => b.id === 'doors');
      log('T8 doors-open+limgrave: ' + (doorsOpen && g.limgraveShown ? 'PASS' : 'FAIL') + ' door=' + g.world.doorState);
      // T9: player death → YOU DIED → respawn at checkpoint, bloodstain dropped
      g.player.pos.set(0, 0, -30);
      g.player.runes = 50;
      g.player.takeDamage(9999, new THREE.Vector3(0, 0, 0), {
        sfx: g.sfx, ui, game: g, world: g.world,
      });
      await sleep(5500);
      step(1);
      const respawned = g.player.alive && g.player.hp === g.player.maxHp && g.deaths === 1 &&
        Math.abs(g.player.pos.z - g.checkpoint.z) < 0.5 && g.bloodstain?.active;
      log('T9 death-respawn: ' + (respawned ? 'PASS' : 'FAIL') +
        ' alive=' + g.player.alive + ' deaths=' + g.deaths + ' stain=' + g.bloodstain?.active);
      log('TESTS DONE');
      g.renderer.render(g.scene, g.camera);
    } catch (err) {
      log('TEST CRASH: ' + (err && err.stack || err));
    }
  })();
}
