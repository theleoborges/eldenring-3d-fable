import * as THREE from 'three';

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------
export function distXZ(a, b) {
  const dx = a.x - b.x, dz = a.z - b.z;
  return Math.hypot(dx, dz);
}
export function dirYaw(from, to) {
  return Math.atan2(to.x - from.x, to.z - from.z);
}
export function angleLerp(a, b, k) {
  let d = (b - a) % (Math.PI * 2);
  if (d > Math.PI) d -= Math.PI * 2;
  if (d < -Math.PI) d += Math.PI * 2;
  return a + d * Math.min(1, k);
}
export function angleDiff(a, b) {
  let d = (b - a) % (Math.PI * 2);
  if (d > Math.PI) d -= Math.PI * 2;
  if (d < -Math.PI) d += Math.PI * 2;
  return Math.abs(d);
}
// keyframe sequence: keys = [[t, value], ...], smoothstep between
export function seq(t, keys) {
  if (t <= keys[0][0]) return keys[0][1];
  for (let i = 1; i < keys.length; i++) {
    if (t <= keys[i][0]) {
      const [t0, v0] = keys[i - 1], [t1, v1] = keys[i];
      let k = (t - t0) / (t1 - t0);
      k = k * k * (3 - 2 * k);
      return v0 + (v1 - v0) * k;
    }
  }
  return keys[keys.length - 1][1];
}

const STD = (color, rough = 0.85, metal = 0.08) =>
  new THREE.MeshStandardMaterial({ color, roughness: rough, metalness: metal });

// ---------------------------------------------------------------------------
// rig factory — low-poly humanoid with weapon/shield attachments
// ---------------------------------------------------------------------------
export function makeRig(o = {}) {
  const mats = {
    skin: STD(o.skin ?? 0xb09a7d, 1, 0),
    armor: STD(o.armor ?? 0x49505c, 0.5, 0.5),
    cloth: STD(o.cloth ?? 0x3a3128, 0.95, 0),
    trim: STD(o.trim ?? 0x8a7448, 0.4, 0.65),
    metal: STD(0x9aa0a8, 0.35, 0.75),
    blade: STD(o.blade ?? 0xb7bcc4, 0.3, 0.85),
    dark: STD(0x232120, 0.9, 0.1),
  };
  const flashables = Object.values(mats);

  const group = new THREE.Group();
  const spin = new THREE.Group(); // pivot for rolls / falling over
  group.add(spin);

  const mesh = (geo, mat) => new THREE.Mesh(geo, mat);
  const box = (w, h, d) => new THREE.BoxGeometry(w, h, d);

  const torso = mesh(box(0.52, 0.6, 0.3), mats.armor);
  torso.position.y = 1.22;
  spin.add(torso);
  const pelvis = mesh(box(0.44, 0.26, 0.28), mats.cloth);
  pelvis.position.y = 0.85;
  spin.add(pelvis);

  // head
  const headG = new THREE.Group();
  headG.position.y = 1.64;
  spin.add(headG);
  const head = mesh(new THREE.SphereGeometry(0.17, 10, 8), mats.skin);
  head.position.y = 0.06;
  headG.add(head);
  if (o.helmet === 'knight') {
    const helm = mesh(new THREE.SphereGeometry(0.2, 10, 8), mats.metal);
    helm.position.y = 0.08;
    helm.scale.set(1, 1.05, 1);
    headG.add(helm);
    const visor = mesh(box(0.3, 0.05, 0.1), mats.dark);
    visor.position.set(0, 0.06, 0.16);
    headG.add(visor);
    const crest = mesh(box(0.05, 0.16, 0.34), STD(o.crest ?? 0x7a2a22, 0.9, 0));
    crest.position.y = 0.3;
    headG.add(crest);
  } else if (o.helmet === 'soldier') {
    const helm = mesh(new THREE.CylinderGeometry(0.16, 0.2, 0.18, 10), mats.metal);
    helm.position.y = 0.16;
    headG.add(helm);
    const brim = mesh(new THREE.CylinderGeometry(0.25, 0.27, 0.035, 10), mats.metal);
    brim.position.y = 0.08;
    headG.add(brim);
  } else {
    // undead — gaunt, glowing eyes
    for (const sx of [-1, 1]) {
      const eye = new THREE.Mesh(
        new THREE.SphereGeometry(0.025, 6, 6),
        new THREE.MeshBasicMaterial({ color: 0xc23a18 })
      );
      eye.position.set(sx * 0.065, 0.07, 0.15);
      headG.add(eye);
    }
  }

  // arms (pivot at shoulder, geometry hangs down -Y)
  const makeArm = (side) => {
    const g = new THREE.Group();
    g.position.set(side * 0.345, 1.45, 0);
    const armGeo = box(0.15, 0.6, 0.15);
    armGeo.translate(0, -0.3, 0);
    const arm = mesh(armGeo, side > 0 ? mats.armor : mats.cloth);
    g.add(arm);
    const hand = mesh(new THREE.SphereGeometry(0.07, 6, 6), mats.skin);
    hand.position.y = -0.62;
    g.add(hand);
    spin.add(g);
    return g;
  };
  const armR = makeArm(1);
  const armL = makeArm(-1);

  // legs
  const makeLeg = (side) => {
    const g = new THREE.Group();
    g.position.set(side * 0.15, 0.86, 0);
    const legGeo = box(0.18, 0.82, 0.2);
    legGeo.translate(0, -0.41, 0);
    g.add(mesh(legGeo, mats.cloth));
    const boot = mesh(box(0.2, 0.12, 0.3), mats.dark);
    boot.position.set(0, -0.8, 0.04);
    g.add(boot);
    spin.add(g);
    return g;
  };
  const legL = makeLeg(-1);
  const legR = makeLeg(1);

  // cape
  let cape = null;
  if (o.cape) {
    cape = mesh(new THREE.PlaneGeometry(0.52, 0.78), STD(o.cape, 1, 0));
    cape.material.side = THREE.DoubleSide;
    cape.position.set(0, 1.12, -0.19);
    cape.rotation.x = 0.12;
    spin.add(cape);
  }

  // weapon (built along +Y, held in right hand)
  const weapon = new THREE.Group();
  weapon.position.set(0, -0.6, 0.02);
  weapon.rotation.x = 2.25; // resting: blade points down-forward
  armR.add(weapon);
  const weaponTip = new THREE.Object3D();
  let bladeLen = 0;
  if (o.weapon === 'halberd') {
    const pole = mesh(new THREE.CylinderGeometry(0.03, 0.035, 2.1, 6), mats.dark);
    pole.position.y = 0.45;
    weapon.add(pole);
    const axe = mesh(box(0.32, 0.3, 0.035), mats.blade);
    axe.position.set(0.13, 1.12, 0);
    weapon.add(axe);
    const spike = mesh(new THREE.ConeGeometry(0.04, 0.3, 6), mats.blade);
    spike.position.y = 1.55;
    weapon.add(spike);
    bladeLen = 1.6;
  } else {
    const len = o.weapon === 'rusty' ? 0.74 : 0.98;
    const bladeMat = o.weapon === 'rusty' ? STD(0x6e5b40, 0.7, 0.45) : mats.blade;
    const blade = mesh(box(0.075, len, 0.024), bladeMat);
    blade.position.y = len / 2 + 0.1;
    weapon.add(blade);
    const guard = mesh(box(0.26, 0.05, 0.06), mats.trim);
    guard.position.y = 0.08;
    weapon.add(guard);
    const grip = mesh(new THREE.CylinderGeometry(0.028, 0.028, 0.16, 6), mats.dark);
    grip.position.y = -0.02;
    weapon.add(grip);
    bladeLen = len + 0.12;
  }
  weaponTip.position.y = bladeLen;
  weapon.add(weaponTip);

  // shield (held on left arm)
  let shield = null;
  if (o.shield) {
    const sh = new THREE.Shape();
    sh.moveTo(-0.24, 0.3); sh.lineTo(0.24, 0.3); sh.lineTo(0.24, 0.02);
    sh.quadraticCurveTo(0.24, -0.26, 0, -0.4);
    sh.quadraticCurveTo(-0.24, -0.26, -0.24, 0.02);
    sh.closePath();
    const geo = new THREE.ExtrudeGeometry(sh, { depth: 0.045, bevelEnabled: false });
    shield = mesh(geo, STD(o.shieldColor ?? 0x5a4a30, 0.55, 0.4));
    if (o.shield === 'kite') shield.scale.set(1.05, 1.45, 1);
    shield.position.set(0, -0.38, 0.1);
    armL.add(shield);
    const boss = mesh(new THREE.SphereGeometry(0.07, 8, 6), mats.trim);
    boss.position.set(0, -0.34, 0.16);
    armL.add(boss);
  }

  // soft blob shadow
  const blob = new THREE.Mesh(
    new THREE.CircleGeometry(0.5, 14),
    new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.4, depthWrite: false })
  );
  blob.rotation.x = -Math.PI / 2;
  blob.position.y = 0.02;
  group.add(blob);

  if (o.scale && o.scale !== 1) {
    spin.scale.setScalar(o.scale);
    blob.scale.setScalar(o.scale);
  }

  return { group, spin, torso, pelvis, headG, armR, armL, legL, legR, weapon, weaponTip, shield, cape, blob, mats, flashables };
}

// reset all animated joints before posing
function resetPose(r) {
  r.spin.rotation.set(0, 0, 0);
  r.spin.position.set(0, 0, 0);
  r.torso.rotation.set(0, 0, 0);
  r.headG.rotation.set(0, 0, 0);
  r.armR.rotation.set(0, 0, 0);
  r.armL.rotation.set(0, 0, 0);
  r.legL.rotation.set(0, 0, 0);
  r.legR.rotation.set(0, 0, 0);
  r.weapon.rotation.set(2.25, 0, 0);
}

function poseWalk(r, phase, amp, armAmp = 0.45) {
  const s = Math.sin(phase);
  r.legL.rotation.x = s * 0.62 * amp;
  r.legR.rotation.x = -s * 0.62 * amp;
  r.armR.rotation.x = -0.25 - s * armAmp * amp * 0.5;
  r.armL.rotation.x = -0.35 + s * armAmp * amp;
  r.spin.position.y = Math.abs(Math.cos(phase)) * 0.05 * amp;
  r.torso.rotation.y = s * 0.07 * amp;
}

// shared attack animations, k = normalized time 0..1
function poseAttack(r, id, k) {
  switch (id) {
    case 'light1': // diagonal overhead slash
      r.armR.rotation.x = seq(k, [[0, -0.4], [0.28, -2.9], [0.5, 0.55], [0.75, 0.6], [1, -0.25]]);
      r.armR.rotation.z = seq(k, [[0, 0], [0.28, 0.5], [0.5, -0.35], [1, 0]]);
      r.torso.rotation.y = seq(k, [[0, 0.3], [0.28, 0.55], [0.55, -0.6], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.28, 2.9], [0.5, 1.55], [1, 2.25]]);
      break;
    case 'light2': // horizontal sweep
      r.armR.rotation.x = seq(k, [[0, -0.3], [0.25, -1.5], [0.5, -1.2], [1, -0.25]]);
      r.armR.rotation.y = seq(k, [[0, 0], [0.25, -1.0], [0.52, 1.1], [1, 0]]);
      r.torso.rotation.y = seq(k, [[0, -0.4], [0.25, -0.7], [0.55, 0.7], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.25, 1.5], [0.6, 1.5], [1, 2.25]]);
      break;
    case 'overhead': // slow heavy chop (undead)
      r.armR.rotation.x = seq(k, [[0, -0.3], [0.45, -3.0], [0.62, 0.5], [0.8, 0.55], [1, -0.25]]);
      r.torso.rotation.x = seq(k, [[0, 0], [0.45, -0.25], [0.62, 0.45], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.45, 3.0], [0.62, 1.5], [1, 2.25]]);
      break;
    case 'slash':
      r.armR.rotation.x = seq(k, [[0, -0.35], [0.4, -2.6], [0.58, 0.4], [1, -0.25]]);
      r.armR.rotation.z = seq(k, [[0, 0], [0.4, 0.45], [0.58, -0.3], [1, 0]]);
      r.torso.rotation.y = seq(k, [[0, 0.25], [0.4, 0.5], [0.62, -0.55], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.4, 2.9], [0.58, 1.5], [1, 2.25]]);
      break;
    case 'thrust':
      r.armR.rotation.x = seq(k, [[0, -0.3], [0.45, -0.9], [0.6, -1.65], [0.78, -1.5], [1, -0.25]]);
      r.torso.rotation.y = seq(k, [[0, 0], [0.45, 0.55], [0.6, -0.35], [1, 0]]);
      r.torso.rotation.x = seq(k, [[0, 0], [0.6, 0.3], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.45, 1.45], [0.6, 1.5], [1, 2.25]]);
      break;
    case 'bash': // shield bash
      r.armL.rotation.x = seq(k, [[0, -0.4], [0.3, -0.8], [0.5, -1.7], [0.75, -1.3], [1, -0.35]]);
      r.torso.rotation.y = seq(k, [[0, 0], [0.3, -0.4], [0.5, 0.3], [1, 0]]);
      break;
    case 'leap': // jump slam
      r.armR.rotation.x = seq(k, [[0, -0.4], [0.35, -3.0], [0.72, -3.0], [0.85, 0.55], [1, -0.25]]);
      r.legL.rotation.x = seq(k, [[0, 0], [0.4, -0.9], [0.85, 0], [1, 0]]);
      r.legR.rotation.x = seq(k, [[0, 0], [0.4, -0.5], [0.85, 0], [1, 0]]);
      r.weapon.rotation.x = seq(k, [[0, 2.25], [0.35, 3.0], [0.85, 1.5], [1, 2.25]]);
      break;
  }
}

// ---------------------------------------------------------------------------
// base character
// ---------------------------------------------------------------------------
class Character {
  constructor(rig, x, z, yaw) {
    this.rig = rig;
    this.pos = new THREE.Vector3(x, 0, z);
    this.yaw = yaw;
    this.visYaw = yaw;
    this.radius = 0.42;
    this.hp = 100;
    this.maxHp = 100;
    this.flashT = 0;
    this.walkPhase = 0;
    this.alive = true;
  }

  flash() {
    this.flashT = 0.13;
    for (const m of this.rig.flashables) m.emissive.setHex(0x7a1408);
  }

  updateFlash(dt) {
    if (this.flashT > 0) {
      this.flashT -= dt;
      if (this.flashT <= 0) for (const m of this.rig.flashables) m.emissive.setHex(0x000000);
    }
  }

  syncMesh() {
    this.rig.group.position.copy(this.pos);
    this.rig.group.rotation.y = this.visYaw;
  }
}

// ---------------------------------------------------------------------------
// PLAYER — the Vagabond
// ---------------------------------------------------------------------------
export class Player extends Character {
  constructor(scene) {
    const rig = makeRig({
      armor: 0x3e4450, cloth: 0x352c24, trim: 0x77623c, helmet: 'knight',
      weapon: 'longsword', shield: 'heater', shieldColor: 0x4a3826, cape: 0x4d2e26,
    });
    super(rig, 0, 1.5, Math.PI);
    scene.add(rig.group);

    this.maxHp = 120; this.hp = 120;
    this.maxStamina = 100; this.stamina = 100;
    this.maxFlasks = 3; this.flasks = 3;
    this.runes = 0;

    this.state = 'move';      // move | roll | attack | drink | stagger | dead
    this.stateT = 0;
    this.attackId = 'light1';
    this.attackDur = 0;
    this.hitDone = new Set();
    this.comboQueued = false;
    this.rollYaw = 0;
    this.iframes = 0;
    this.blocking = false;
    this.staminaDelay = 0;
    this.lockTarget = null;
    this.moveSpeed = 0;
    this.stepDist = 0;

    // torchlight that follows the player so the cave is always readable
    this.lamp = new THREE.PointLight(0xffc78a, 5.5, 12, 2);
    this.lamp.position.y = 2.2;
    rig.group.add(this.lamp);
  }

  get hpFrac() { return this.hp / this.maxHp; }
  busy() { return this.state !== 'move'; }

  spendStamina(n) {
    this.stamina = Math.max(0, this.stamina - n);
    this.staminaDelay = 0.7;
  }

  startAttack(id, dur) {
    this.state = 'attack';
    this.stateT = 0;
    this.attackId = id;
    this.attackDur = dur;
    this.hitDone.clear();
    this.comboQueued = false;
    this.spendStamina(16);
  }

  takeDamage(dmg, fromPos, ctx, opts = {}) {
    if (!this.alive || this.iframes > 0) return;
    const { sfx, ui, game } = ctx;
    const fromYaw = dirYaw(this.pos, fromPos);
    const facing = angleDiff(this.yaw, fromYaw) < 1.35;

    if (this.blocking && facing && !opts.unblockable) {
      const cost = dmg * 1.35 * (opts.guardCrush ? 2.2 : 1);
      sfx.hitBlock();
      game.shake(0.12);
      if (this.stamina <= cost) {
        this.stamina = 0;
        this.staminaDelay = 1.2;
        this.state = 'stagger';
        this.stateT = 0;
        this.staggerDur = 1.1;
        this.blocking = false;
        this.hp = Math.max(1, this.hp - dmg * 0.4);
        sfx.guardBreak();
        ui.damageFlash();
      } else {
        this.spendStamina(cost);
      }
      return;
    }

    this.hp -= dmg;
    this.iframes = 0.35;
    sfx.playerHurt();
    ui.damageFlash();
    game.shake(0.25);
    if (this.hp <= 0) {
      this.hp = 0;
      this.die(ctx);
    } else if (this.state === 'move' || this.state === 'drink') {
      this.state = 'stagger';
      this.stateT = 0;
      this.staggerDur = 0.42;
    }
  }

  die(ctx) {
    if (!this.alive) return;
    this.alive = false;
    this.state = 'dead';
    this.stateT = 0;
    ctx.game.onPlayerDeath();
  }

  respawn(x, z, yaw) {
    this.pos.set(x, 0, z);
    this.yaw = this.visYaw = yaw;
    this.hp = this.maxHp;
    this.stamina = this.maxStamina;
    this.flasks = this.maxFlasks;
    this.alive = true;
    this.state = 'move';
    this.stateT = 0;
    this.iframes = 0;
    this.blocking = false;
    this.lockTarget = null;
  }

  update(dt, ctx) {
    const { input, camYaw, world, enemies, sfx, game } = ctx;
    this.updateFlash(dt);
    this.iframes = Math.max(0, this.iframes - dt);
    this.stateT += dt;

    // stamina regen
    if (this.staminaDelay > 0) this.staminaDelay -= dt;
    else if (this.stamina < this.maxStamina) {
      const rate = this.blocking ? 14 : 36;
      this.stamina = Math.min(this.maxStamina, this.stamina + rate * dt);
    }

    if (this.state === 'dead') {
      this.poseAndSync(dt, 0);
      return;
    }

    // camera-relative input direction
    const mv = input.moveVec();
    const sin = Math.sin(camYaw), cos = Math.cos(camYaw);
    const mx = sin * mv.y - cos * mv.x;
    const mz = cos * mv.y + sin * mv.x;
    const moving = (mv.x !== 0 || mv.y !== 0);

    let speed = 0;

    switch (this.state) {
      case 'move': {
        this.blocking = input.btnHeld(2) && this.stamina > 0;
        const sprinting = input.held('ShiftLeft') && moving && this.stamina > 0 && !this.blocking;
        speed = this.blocking ? 2.9 : sprinting ? 7.0 : 4.7;
        if (sprinting) this.spendStamina(13 * dt);

        if (moving) {
          const fy = world.tryMove(this.pos, mx * speed * dt, mz * speed * dt, this.pos.y);
          this.pos.y += (fy - this.pos.y) * Math.min(1, dt * 14);
          const moveYaw = Math.atan2(mx, mz);
          if (this.lockTarget && !sprinting) {
            this.yaw = angleLerp(this.yaw, dirYaw(this.pos, this.lockTarget.pos), dt * 10);
          } else {
            this.yaw = angleLerp(this.yaw, moveYaw, dt * 12);
          }
          this.walkPhase += dt * (sprinting ? 11.5 : 8);
          this.stepDist += speed * dt;
          if (this.stepDist > 2.1) { this.stepDist = 0; sfx.footstep(); }
        } else if (this.lockTarget) {
          this.yaw = angleLerp(this.yaw, dirYaw(this.pos, this.lockTarget.pos), dt * 10);
        }

        // actions
        if (input.pressed('Space') && this.stamina > 0) {
          this.state = 'roll';
          this.stateT = 0;
          this.rollYaw = moving ? Math.atan2(mx, mz) : this.yaw;
          this.yaw = this.rollYaw;
          this.iframes = 0.42;
          this.spendStamina(22);
          this.blocking = false;
          sfx.roll();
        } else if (input.btnPressed(0) && this.stamina > 0) {
          this.startAttack('light1', 0.62);
          this.blocking = false;
          sfx.swing();
        } else if (input.pressed('KeyF') && this.flasks > 0 && this.hp < this.maxHp) {
          this.state = 'drink';
          this.stateT = 0;
          this.flasks--;
          this.healed = false;
          this.blocking = false;
          sfx.flaskDrink();
        }
        break;
      }

      case 'roll': {
        const k = this.stateT / 0.55;
        if (k >= 1) { this.state = 'move'; this.stateT = 0; break; }
        const rollSpeed = seq(k, [[0, 8.6], [0.55, 7.2], [1, 2.2]]);
        const rx = Math.sin(this.rollYaw) * rollSpeed * dt;
        const rz = Math.cos(this.rollYaw) * rollSpeed * dt;
        const fy = world.tryMove(this.pos, rx, rz, this.pos.y);
        this.pos.y += (fy - this.pos.y) * Math.min(1, dt * 14);
        break;
      }

      case 'attack': {
        const k = this.stateT / this.attackDur;
        if (k >= 1) {
          if (this.comboQueued && this.stamina > 0) {
            this.startAttack(this.attackId === 'light1' ? 'light2' : 'light1', 0.58);
            sfx.swing();
          } else {
            this.state = 'move';
            this.stateT = 0;
          }
          break;
        }
        if (input.btnPressed(0) && k > 0.4) this.comboQueued = true;
        // small forward lunge during the swing
        if (k > 0.2 && k < 0.5) {
          const ls = 2.4;
          world.tryMove(this.pos, Math.sin(this.yaw) * ls * dt, Math.cos(this.yaw) * ls * dt, this.pos.y);
        }
        // track lock target during windup
        if (this.lockTarget && k < 0.25) {
          this.yaw = angleLerp(this.yaw, dirYaw(this.pos, this.lockTarget.pos), dt * 8);
        }
        // active frames
        const a0 = this.attackId === 'light1' ? 0.3 : 0.27;
        const a1 = this.attackId === 'light1' ? 0.55 : 0.52;
        if (k > a0 && k < a1) {
          this.visYaw = this.yaw;
          this.syncMesh();
          this.rig.group.updateMatrixWorld(true);
          const tip = new THREE.Vector3();
          this.rig.weaponTip.getWorldPosition(tip);
          const mid = tip.clone().lerp(new THREE.Vector3(this.pos.x, tip.y, this.pos.z), 0.5);
          for (const e of enemies) {
            if (!e.alive || this.hitDone.has(e)) continue;
            if (Math.abs(e.pos.y - this.pos.y) > 2.5) continue;
            const rr = e.radius + 0.55;
            if (distXZ(tip, e.pos) < rr || distXZ(mid, e.pos) < rr) {
              this.hitDone.add(e);
              e.takeDamage(22, ctx);
              game.hitstop(0.07);
              game.shake(0.12);
            }
          }
        }
        break;
      }

      case 'drink': {
        if (moving) {
          const fy = world.tryMove(this.pos, mx * 1.7 * dt, mz * 1.7 * dt, this.pos.y);
          this.pos.y += (fy - this.pos.y) * Math.min(1, dt * 14);
        }
        if (!this.healed && this.stateT > 0.55) {
          this.healed = true;
          this.hp = Math.min(this.maxHp, this.hp + 70);
          ctx.sfx.heal();
        }
        if (this.stateT > 1.1) { this.state = 'move'; this.stateT = 0; }
        break;
      }

      case 'stagger': {
        if (this.stateT > (this.staggerDur ?? 0.45)) { this.state = 'move'; this.stateT = 0; }
        break;
      }
    }

    // always track the floor (rides the lift, settles after rolls)
    const floorY = world.floorAt(this.pos.x, this.pos.z, this.pos.y);
    if (floorY !== null) this.pos.y += (floorY - this.pos.y) * Math.min(1, dt * 14);

    this.poseAndSync(dt, moving ? 1 : 0);
  }

  poseAndSync(dt, movingAmp) {
    const r = this.rig;
    resetPose(r);

    switch (this.state) {
      case 'move':
        if (movingAmp > 0) poseWalk(r, this.walkPhase, 1);
        else {
          r.armR.rotation.x = -0.22 + Math.sin(performance.now() * 0.0012) * 0.03;
          r.armL.rotation.x = -0.3;
        }
        if (this.blocking) {
          r.armL.rotation.set(-1.3, 0.35, 0.25);
        }
        break;
      case 'roll': {
        const k = Math.min(1, this.stateT / 0.55);
        r.spin.rotation.x = k * Math.PI * 2;
        r.spin.position.y = Math.sin(k * Math.PI) * 0.35;
        r.legL.rotation.x = -0.8;
        r.legR.rotation.x = -0.8;
        r.armR.rotation.x = -0.6;
        r.armL.rotation.x = -0.6;
        break;
      }
      case 'attack':
        poseAttack(r, this.attackId, Math.min(1, this.stateT / this.attackDur));
        r.armL.rotation.x = -0.45;
        break;
      case 'drink': {
        const k = this.stateT / 1.1;
        r.armL.rotation.x = seq(k, [[0, -0.3], [0.25, -2.3], [0.8, -2.3], [1, -0.3]]);
        r.headG.rotation.x = seq(k, [[0, 0], [0.3, -0.3], [0.8, -0.3], [1, 0]]);
        if (movingAmp > 0) poseWalkLegsOnly(r, this.walkPhase);
        break;
      }
      case 'stagger':
        r.torso.rotation.x = seq(this.stateT / (this.staggerDur ?? 0.45), [[0, -0.5], [0.6, -0.3], [1, 0]]);
        r.headG.rotation.x = -0.2;
        break;
      case 'dead': {
        const k = Math.min(1, this.stateT / 0.7);
        r.spin.rotation.x = -k * k * 1.5;
        r.spin.position.y = -k * 0.15;
        r.armR.rotation.x = -0.4 * k;
        r.armL.rotation.x = -0.5 * k;
        break;
      }
    }

    this.visYaw = angleLerp(this.visYaw, this.yaw, dt * 18);
    this.syncMesh();
  }
}

function poseWalkLegsOnly(r, phase) {
  const s = Math.sin(phase);
  r.legL.rotation.x = s * 0.4;
  r.legR.rotation.x = -s * 0.4;
}

// ---------------------------------------------------------------------------
// ENEMIES
// ---------------------------------------------------------------------------
const ATK = {
  overhead: { id: 'overhead', dur: 1.5, hits: [{ t: 0.62, dmg: 13, range: 2.0, arc: 1.2 }], lunge: { t0: 0.45, t1: 0.62, speed: 2.5 } },
  slash:    { id: 'slash', dur: 1.15, hits: [{ t: 0.58, dmg: 17, range: 2.1, arc: 1.3 }], lunge: { t0: 0.4, t1: 0.58, speed: 3.2 } },
  thrust:   { id: 'thrust', dur: 1.3, hits: [{ t: 0.6, dmg: 19, range: 2.9, arc: 0.7 }], lunge: { t0: 0.45, t1: 0.6, speed: 4.0 } },
  bossSlash:{ id: 'slash', dur: 1.05, hits: [{ t: 0.55, dmg: 21, range: 2.6, arc: 1.4 }], lunge: { t0: 0.38, t1: 0.55, speed: 4.5 } },
  bossCombo:{ id: 'combo', dur: 2.1, hits: [{ t: 0.27, dmg: 20, range: 2.6, arc: 1.4 }, { t: 0.62, dmg: 22, range: 2.6, arc: 1.4 }], lunge: { t0: 0.15, t1: 0.62, speed: 3.4 } },
  bossThrust:{ id: 'thrust', dur: 1.25, hits: [{ t: 0.58, dmg: 26, range: 3.2, arc: 0.7 }], lunge: { t0: 0.42, t1: 0.58, speed: 5.0 } },
  bossBash: { id: 'bash', dur: 0.95, hits: [{ t: 0.5, dmg: 15, range: 2.0, arc: 1.5, guardCrush: true }], lunge: { t0: 0.3, t1: 0.5, speed: 4.0 } },
  bossLeap: { id: 'leap', dur: 1.45, hits: [{ t: 0.78, dmg: 28, range: 2.6, arc: 3.2 }], leap: { t0: 0.35, t1: 0.72 } },
};

const ENEMY_TYPES = {
  undead: {
    name: 'Undead Soldier',
    hp: 40, speed: 2.3, runes: 32, aggro: 8.5, scale: 0.97, radius: 0.42,
    attacks: [ATK.overhead], staggerChance: 1, cool: [0.7, 1.6],
    rig: { skin: 0x9b8c72, cloth: 0x2e2620, armor: 0x4a4138, weapon: 'rusty', helmet: 'none' },
  },
  storm_sword: {
    name: 'Stormveil Soldier',
    hp: 85, speed: 3.3, runes: 78, aggro: 10, scale: 1.04, radius: 0.45,
    attacks: [ATK.slash, ATK.thrust], staggerChance: 0.5, cool: [0.5, 1.3], guardChance: 0.4,
    rig: { armor: 0x555a64, cloth: 0x3a3a30, trim: 0x8a7448, helmet: 'soldier', weapon: 'longsword', shield: 'kite', shieldColor: 0x57523e, cape: 0x6b5a35 },
  },
  storm_halberd: {
    name: 'Stormveil Soldier',
    hp: 85, speed: 3.1, runes: 78, aggro: 10, scale: 1.06, radius: 0.45,
    attacks: [ATK.thrust, ATK.slash], staggerChance: 0.5, cool: [0.6, 1.4],
    rig: { armor: 0x555a64, cloth: 0x3a3a30, trim: 0x8a7448, helmet: 'soldier', weapon: 'halberd', cape: 0x6b5a35 },
  },
  boss: {
    name: 'Soldier of Godrick',
    hp: 280, speed: 3.5, runes: 400, aggro: 30, scale: 1.24, radius: 0.55,
    attacks: [ATK.bossCombo, ATK.bossSlash, ATK.bossThrust, ATK.bossBash], staggerChance: 0, cool: [0.55, 1.3],
    rig: { armor: 0x4e5260, cloth: 0x3c352a, trim: 0xa08a50, helmet: 'knight', crest: 0xb89548, weapon: 'longsword', shield: 'kite', shieldColor: 0x6b5b33, cape: 0x8d7335 },
  },
};

export class Enemy extends Character {
  constructor(scene, type, x, z, yaw = 0, opts = {}) {
    const cfg = ENEMY_TYPES[type];
    const rig = makeRig({ ...cfg.rig, scale: cfg.scale });
    super(rig, x, z, yaw);
    scene.add(rig.group);

    this.type = type;
    this.cfg = cfg;
    this.name = cfg.name;
    this.hp = cfg.hp;
    this.maxHp = cfg.hp;
    this.radius = cfg.radius;
    this.isBoss = type === 'boss';
    this.home = { x, z, yaw };

    this.state = opts.dormant ? 'dormant' : (this.isBoss ? 'waiting' : 'idle');
    this.stateT = 0;
    this.cool = 1;
    this.attack = null;
    this.hitFired = [];
    this.strafeDir = hash(x * 7 + z) > 0.5 ? 1 : -1;
    this.guarding = false;
    this.lastDamaged = -99;
    this.deathT = 0;
    this.phase = 1;
    this.leapFrom = new THREE.Vector3();
    this.leapTo = new THREE.Vector3();
  }

  takeDamage(dmg, ctx) {
    if (!this.alive) return;
    const { sfx, game } = ctx;
    if (this.guarding && hash(this.stateT * 100) < 0.85) {
      sfx.hitBlock();
      this.hp -= dmg * 0.2;
    } else {
      sfx.hitFlesh();
      this.hp -= dmg;
      this.flash();
      const staggerChance = this.state === 'attack' ? this.cfg.staggerChance * 0.55 : this.cfg.staggerChance;
      if (!this.isBoss && Math.random() < staggerChance) {
        this.state = 'stagger';
        this.stateT = 0;
        this.attack = null;
      }
    }
    this.lastDamaged = performance.now() / 1000;
    if (this.state === 'dormant') { this.state = 'wake'; this.stateT = 0; }
    if (this.state === 'idle') { this.state = 'chase'; this.stateT = 0; sfx.enemyAlert(); }
    if (this.isBoss) {
      const newPhase = this.hp < this.maxHp * 0.5 ? 2 : 1;
      if (newPhase !== this.phase) { this.phase = 2; sfx.bossRoar(); game.shake(0.3); }
    }
    if (this.hp <= 0) this.die(ctx);
  }

  die(ctx) {
    this.alive = false;
    this.state = 'dead';
    this.stateT = 0;
    this.guarding = false;
    ctx.sfx.enemyDie();
    ctx.game.onEnemyDeath(this);
  }

  startAttack(atk) {
    this.state = 'attack';
    // clone so per-fight tweaks (phase-2 combo extension) never touch shared data
    this.attack = { ...atk, hits: atk.hits.map((h) => ({ ...h })) };
    this.stateT = 0;
    this.hitFired = atk.hits.map(() => false);
    this.guarding = false;
    if (atk.leap) this.leapFrom.copy(this.pos);
  }

  update(dt, ctx) {
    const { player, world, sfx } = ctx;
    this.updateFlash(dt);
    this.stateT += dt;

    if (!this.alive) {
      this.deathT += dt;
      this.pose(dt, 0);
      return;
    }

    const dist = distXZ(this.pos, player.pos);
    const sameFloor = Math.abs(player.pos.y - this.pos.y) < 2.5;
    const speedMul = this.isBoss && this.phase === 2 ? 1.18 : 1;
    const coolMul = this.isBoss && this.phase === 2 ? 0.6 : 1;
    let movingAmp = 0;

    switch (this.state) {
      case 'dormant':
        if (sameFloor && dist < 3.2 && player.alive) { this.state = 'wake'; this.stateT = 0; sfx.enemyAlert(); }
        break;

      case 'wake':
        if (this.stateT > 0.9) { this.state = 'chase'; this.stateT = 0; }
        break;

      case 'waiting': // boss before fight
        break;

      case 'idle':
        if (sameFloor && dist < this.cfg.aggro && player.alive) {
          this.state = 'chase';
          this.stateT = 0;
          sfx.enemyAlert();
        }
        break;

      case 'chase': {
        if (!player.alive) {
          this.guarding = false;
          break;
        }
        this.cool -= dt * coolMul;
        const toYaw = dirYaw(this.pos, player.pos);
        this.yaw = angleLerp(this.yaw, toYaw, dt * 6);

        // pick an attack
        if (this.cool <= 0 && sameFloor) {
          if (this.isBoss && dist > 3.6 && dist < 9.5 && Math.random() < 0.45) {
            this.startAttack(ATK.bossLeap);
            sfx.swingBig();
            break;
          }
          const avail = this.cfg.attacks.filter((a) => dist < a.hits[0].range + 0.7);
          if (avail.length) {
            this.startAttack(avail[Math.floor(Math.random() * avail.length)]);
            sfx.swing();
            break;
          }
        }

        const desired = this.cool > 0 && dist < 3 ? 'strafe' : 'approach';
        let vx = 0, vz = 0;
        if (desired === 'approach' && dist > 1.4) {
          vx = Math.sin(toYaw) * this.cfg.speed * speedMul;
          vz = Math.cos(toYaw) * this.cfg.speed * speedMul;
          movingAmp = 1;
        } else if (desired === 'strafe') {
          const sy = toYaw + Math.PI / 2 * this.strafeDir;
          vx = Math.sin(sy) * 1.3;
          vz = Math.cos(sy) * 1.3;
          movingAmp = 0.45;
          if (Math.random() < dt * 0.25) this.strafeDir *= -1;
        }
        if (vx || vz) {
          const fy = world.tryMove(this.pos, vx * dt, vz * dt, this.pos.y);
          this.pos.y += (fy - this.pos.y) * Math.min(1, dt * 12);
        }
        this.guarding = !!this.cfg.guardChance && this.cool > 0 && dist < 3.5 && hash(Math.floor(this.stateT * 0.7) + this.home.x) < this.cfg.guardChance;
        this.walkPhase += dt * 7 * movingAmp;
        break;
      }

      case 'attack': {
        const atk = this.attack;
        const k = this.stateT / atk.dur;
        if (k >= 1) {
          this.state = 'chase';
          this.stateT = 0;
          this.cool = this.cfg.cool[0] + Math.random() * (this.cfg.cool[1] - this.cfg.cool[0]);
          break;
        }
        // track the player during windup, commit once the strike starts
        if (this.stateT < atk.hits[0].t - 0.12) {
          this.yaw = angleLerp(this.yaw, dirYaw(this.pos, player.pos), dt * 3.5);
        }
        // leap movement
        if (atk.leap) {
          if (this.stateT < atk.leap.t0 * atk.dur) {
            this.leapTo.copy(player.pos);
          } else if (this.stateT < atk.leap.t1 * atk.dur) {
            const lk = (this.stateT - atk.leap.t0 * atk.dur) / ((atk.leap.t1 - atk.leap.t0) * atk.dur);
            const nx = this.leapFrom.x + (this.leapTo.x - this.leapFrom.x) * lk;
            const nz = this.leapFrom.z + (this.leapTo.z - this.leapFrom.z) * lk;
            if (world.floorAt(nx, nz, this.pos.y) !== null) { this.pos.x = nx; this.pos.z = nz; }
            this.yaw = dirYaw(this.leapFrom, this.leapTo) || this.yaw;
          }
        } else if (atk.lunge && this.stateT > atk.lunge.t0 && this.stateT < atk.lunge.t1 + 0.12) {
          const fy = world.tryMove(this.pos, Math.sin(this.yaw) * atk.lunge.speed * dt, Math.cos(this.yaw) * atk.lunge.speed * dt, this.pos.y);
          this.pos.y += (fy - this.pos.y) * Math.min(1, dt * 12);
        }
        // hits
        atk.hits.forEach((h, i) => {
          if (this.hitFired[i] || this.stateT < h.t) return;
          this.hitFired[i] = true;
          if (atk.leap) { sfx.thud(); ctx.game.shake(0.3); }
          if (!player.alive || !sameFloor) return;
          const d = distXZ(this.pos, player.pos);
          const within = atk.leap ? d < h.range : d < h.range && angleDiff(this.yaw, dirYaw(this.pos, player.pos)) < h.arc;
          if (within) {
            player.takeDamage(h.dmg, this.pos, ctx, { guardCrush: h.guardCrush });
          }
        });
        // boss phase 2: the two-hit combo gains a third strike
        if (this.isBoss && this.phase === 2 && atk.id === 'combo' && this.hitFired.length === 2 && this.hitFired[1]) {
          this.hitFired.push(false);
          atk.hits.push({ t: 1.25, dmg: 24, range: 2.7, arc: 1.5 });
          atk.dur = 2.4;
        }
        break;
      }

      case 'stagger':
        if (this.stateT > 0.48) { this.state = 'chase'; this.stateT = 0; this.cool = Math.max(this.cool, 0.35); }
        break;
    }

    this.pose(dt, movingAmp);
  }

  pose(dt, movingAmp) {
    const r = this.rig;
    resetPose(r);
    switch (this.state) {
      case 'dormant':
        r.spin.position.y = -0.52;
        r.legL.rotation.x = -1.45;
        r.legR.rotation.x = -1.3;
        r.torso.rotation.x = 0.25;
        r.headG.rotation.x = 0.45;
        r.armR.rotation.x = -0.15;
        r.armL.rotation.x = -0.15;
        break;
      case 'wake': {
        const k = Math.min(1, this.stateT / 0.9);
        const e = 1 - k;
        r.spin.position.y = -0.52 * e;
        r.legL.rotation.x = -1.45 * e;
        r.legR.rotation.x = -1.3 * e;
        r.torso.rotation.x = 0.25 * e;
        r.headG.rotation.x = 0.45 * e;
        break;
      }
      case 'idle':
      case 'waiting':
        r.armR.rotation.x = -0.2 + Math.sin(performance.now() * 0.001 + this.home.x) * 0.04;
        r.armL.rotation.x = -0.25;
        if (this.type === 'undead') { r.torso.rotation.x = 0.22; r.headG.rotation.x = 0.18; }
        break;
      case 'chase':
        poseWalk(r, this.walkPhase, Math.max(0.3, movingAmp));
        if (this.type === 'undead') r.torso.rotation.x = 0.18;
        if (this.guarding) r.armL.rotation.set(-1.25, 0.3, 0.2);
        break;
      case 'attack': {
        const atk = this.attack;
        let id = atk.id;
        let k = Math.min(1, this.stateT / atk.dur);
        if (id === 'combo') {
          // two/three chained slashes mapped onto sub-timelines
          if (this.stateT < 0.42) { id = 'slash'; k = this.stateT / 0.42 * 0.7; }
          else if (this.stateT < 0.85) { id = 'light2'; k = (this.stateT - 0.42) / 0.43; }
          else if (this.hitFired.length > 2) { id = 'slash'; k = Math.min(1, (this.stateT - 0.85) / 0.6); }
          else { id = 'slash'; k = 0.9 + Math.min(0.1, (this.stateT - 0.85) / 1.2); }
        }
        poseAttack(r, id, k);
        if (atk.leap) {
          const lk = Math.min(1, Math.max(0, (this.stateT / atk.dur - 0.35) / 0.37));
          r.spin.position.y = Math.sin(lk * Math.PI) * 1.7;
        }
        break;
      }
      case 'stagger':
        r.torso.rotation.x = seq(this.stateT / 0.48, [[0, -0.55], [0.6, -0.3], [1, 0]]);
        r.headG.rotation.x = -0.25;
        break;
      case 'dead': {
        const k = Math.min(1, this.deathT / 0.65);
        r.spin.rotation.x = -k * k * 1.55;
        r.spin.position.y = -k * 0.12;
        r.blob.material.opacity = 0.4 * (1 - k * 0.6);
        break;
      }
    }
    this.visYaw = angleLerp(this.visYaw, this.yaw, dt * 14);
    this.syncMesh();
  }
}

function hash(n) {
  const s = Math.sin(n * 127.1) * 43758.5453;
  return s - Math.floor(s);
}
