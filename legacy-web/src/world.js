import * as THREE from 'three';

// ---------------------------------------------------------------------------
// Deterministic noise helpers (vista terrain)
// ---------------------------------------------------------------------------
function hash2(x, z) {
  const s = Math.sin(x * 127.1 + z * 311.7) * 43758.5453;
  return s - Math.floor(s);
}
function vnoise(x, z) {
  const xi = Math.floor(x), zi = Math.floor(z);
  const xf = x - xi, zf = z - zi;
  const u = xf * xf * (3 - 2 * xf), v = zf * zf * (3 - 2 * zf);
  const a = hash2(xi, zi), b = hash2(xi + 1, zi), c = hash2(xi, zi + 1), d = hash2(xi + 1, zi + 1);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}
function fbm(x, z) {
  let v = 0, amp = 0.5, f = 1;
  for (let i = 0; i < 4; i++) { v += amp * vnoise(x * f, z * f); amp *= 0.5; f *= 2.1; }
  return v;
}

function canvasTexture(size, draw) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const g = c.getContext('2d');
  draw(g, size);
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  return tex;
}

export function radialTexture(inner, outer, size = 128) {
  return canvasTexture(size, (g, s) => {
    const gr = g.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
    gr.addColorStop(0, inner);
    gr.addColorStop(1, outer);
    g.fillStyle = gr;
    g.fillRect(0, 0, s, s);
  });
}

// ---------------------------------------------------------------------------
// World
// ---------------------------------------------------------------------------
export class World {
  constructor(scene) {
    this.scene = scene;
    this.interactables = [];   // {pos, radius, label, action, enabled}
    this.blockers = [];        // {minX,maxX,minZ,maxZ, id}
    this.torches = [];
    this.graces = [];
    this.t = 0;
    this.liftY = 0;
    this.liftState = 'down';   // down | rising | up
    this.doorState = 'closed'; // closed | opening | open
    this._doorT = 0;

    // Walkable zones: union of rects/circles, each with a floor height.
    const R = (minX, maxX, minZ, maxZ, y = 0) => ({ kind: 'r', minX, maxX, minZ, maxZ, y });
    const C = (x, z, r, y = 0) => ({ kind: 'c', x, z, r, y });
    this.zones = [
      C(0, 0, 6),                       // start chamber
      R(-1.6, 1.6, -25, -4.5),          // corridor A
      R(-7, 7, -37, -24),               // room B (undead)
      R(-2, 2, -53.5, -36),             // corridor B
      C(0, -60.5, 8),                   // room C (Stormveil soldiers)
      R(-1.8, 1.8, -83.5, -66),         // corridor C (grace + fog gate)
      C(0, -96, 13),                    // boss arena
      R(-1.6, 1.6, -112, -106),         // gate passage
      R(-3, 3, -118.5, -108),           // lift chamber
      R(-3, 3, -132, -116.6, 14),       // upper hall
      R(-8.5, 8.5, -147, -130.5, 14),   // vista platform
    ];
    this.liftZone = R(-2.2, 2.2, -117.4, -112.6, 0); // floor height is dynamic

    this._build();
  }

  // ---- walkability -------------------------------------------------------
  zoneContains(z, x, zz, margin) {
    if (z.kind === 'r') {
      return x > z.minX + margin && x < z.maxX - margin && zz > z.minZ + margin && zz < z.maxZ - margin;
    }
    const dx = x - z.x, dz = zz - z.z;
    return dx * dx + dz * dz < (z.r - margin) * (z.r - margin);
  }

  // returns floor height at (x,z) near refY, or null if not walkable
  floorAt(x, z, refY, margin = 0.35, ignoreBlockers = false) {
    if (!ignoreBlockers) {
      for (const b of this.blockers) {
        if (x > b.minX && x < b.maxX && z > b.minZ && z < b.maxZ) return null;
      }
    }
    if (this.zoneContains(this.liftZone, x, z, margin)) {
      if (Math.abs(this.liftY - refY) < 2.5) return this.liftY;
    }
    for (const zo of this.zones) {
      if (Math.abs(zo.y - refY) > 2.5) continue;
      if (this.zoneContains(zo, x, z, margin)) return zo.y;
    }
    return null;
  }

  // axis-separated slide movement; mutates pos {x,z}, returns floor y
  tryMove(pos, dx, dz, refY, margin = 0.35) {
    let fy = this.floorAt(pos.x + dx, pos.z, refY, margin);
    if (fy !== null) pos.x += dx;
    const fy2 = this.floorAt(pos.x, pos.z + dz, refY, margin);
    if (fy2 !== null) { pos.z += dz; fy = fy2; }
    if (fy === null) fy = this.floorAt(pos.x, pos.z, refY, margin) ?? refY;
    return fy;
  }

  addBlocker(id, minX, maxX, minZ, maxZ) {
    this.blockers.push({ id, minX, maxX, minZ, maxZ });
  }
  removeBlocker(id) {
    this.blockers = this.blockers.filter((b) => b.id !== id);
  }

  addInteractable(opt) {
    const it = { enabled: true, radius: 2.0, once: false, ...opt };
    this.interactables.push(it);
    return it;
  }

  // ---- construction ------------------------------------------------------
  _build() {
    const scene = this.scene;

    // global lights
    scene.add(new THREE.AmbientLight(0x5a637e, 1.05));

    this._buildCaveShell();
    this._buildDressing();
    this._buildFogGate();
    this._buildPortcullis();
    this._buildLift();
    this._buildUpperHall();
    this._buildVista();
    this._buildDust();
  }

  _torch(x, y, z, intensity = 15) {
    const g = new THREE.Group();
    const stick = new THREE.Mesh(
      new THREE.CylinderGeometry(0.035, 0.05, 0.7, 6),
      new THREE.MeshStandardMaterial({ color: 0x3a2c1c, roughness: 1 })
    );
    stick.position.y = -0.3;
    g.add(stick);
    const flameMat = new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,210,120,1)', 'rgba(255,80,10,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
    });
    const flame = new THREE.Sprite(flameMat);
    flame.scale.set(0.7, 1.0, 1);
    flame.position.y = 0.25;
    g.add(flame);
    const light = new THREE.PointLight(0xff9540, intensity, 22, 2);
    light.position.y = 0.35;
    g.add(light);
    g.position.set(x, y, z);
    this.scene.add(g);
    this.torches.push({ light, flame, base: intensity, seed: Math.PI * 2 * hash2(x, z) });
  }

  _buildCaveShell() {
    const scene = this.scene;

    // rasterize ground-floor zones into a grid, walls = blocked cells touching walkable
    const X0 = -28, X1 = 28, Z0 = -124, Z1 = 8;
    const W = X1 - X0, D = Z1 - Z0;
    const walk = new Uint8Array(W * D);
    const at = (i, j) => walk[j * W + i];
    for (let j = 0; j < D; j++) {
      for (let i = 0; i < W; i++) {
        const x = X0 + i + 0.5, z = Z0 + j + 0.5;
        for (const zo of this.zones) {
          if (zo.y !== 0) continue;
          if (this.zoneContains(zo, x, z, -0.45)) { walk[j * W + i] = 1; break; }
        }
        if (this.zoneContains(this.liftZone, x, z, -0.45)) walk[j * W + i] = 1;
      }
    }
    const wallCells = [];
    for (let j = 0; j < D; j++) {
      for (let i = 0; i < W; i++) {
        if (at(i, j)) continue;
        const nb = (i > 0 && at(i - 1, j)) || (i < W - 1 && at(i + 1, j)) ||
                   (j > 0 && at(i, j - 1)) || (j < D - 1 && at(i, j + 1)) ||
                   (i > 0 && j > 0 && at(i - 1, j - 1)) || (i < W - 1 && j < D - 1 && at(i + 1, j + 1)) ||
                   (i > 0 && j < D - 1 && at(i - 1, j + 1)) || (i < W - 1 && j > 0 && at(i + 1, j - 1));
        if (nb) wallCells.push([X0 + i + 0.5, Z0 + j + 0.5]);
      }
    }

    const rockGeo = new THREE.BoxGeometry(1, 1, 1);
    const rockMat = new THREE.MeshStandardMaterial({ color: 0x595048, roughness: 1, metalness: 0 });
    const walls = new THREE.InstancedMesh(rockGeo, rockMat, wallCells.length);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), s = new THREE.Vector3(), p = new THREE.Vector3();
    const col = new THREE.Color();
    wallCells.forEach(([x, z], k) => {
      const h = 6.4 + hash2(x * 3, z * 7) * 1.6;
      const r = hash2(x * 13, z * 5);
      q.setFromEuler(new THREE.Euler(0, r * 0.5 - 0.25, 0));
      s.set(1.35 + r * 0.3, h, 1.35 + hash2(x, z * 3) * 0.3);
      p.set(x + (r - 0.5) * 0.3, h / 2 - 0.4, z + (hash2(x * 7, z) - 0.5) * 0.3);
      m.compose(p, q, s);
      walls.setMatrixAt(k, m);
      const tint = 0.75 + hash2(x * 31, z * 17) * 0.45;
      col.setRGB(0.36 * tint, 0.32 * tint, 0.285 * tint);
      walls.setColorAt(k, col);
    });
    walls.instanceMatrix.needsUpdate = true;
    if (walls.instanceColor) walls.instanceColor.needsUpdate = true;
    scene.add(walls);

    // floor
    const floorTex = canvasTexture(256, (g, sz) => {
      g.fillStyle = '#262320';
      g.fillRect(0, 0, sz, sz);
      for (let i = 0; i < 5200; i++) {
        const v = 26 + Math.random() * 26;
        g.fillStyle = `rgba(${v + 8},${v + 3},${v - 2},${0.25 + Math.random() * 0.4})`;
        g.fillRect(Math.random() * sz, Math.random() * sz, 1 + Math.random() * 2.4, 1 + Math.random() * 2.4);
      }
    });
    floorTex.repeat.set(20, 44);
    const floor = new THREE.Mesh(
      new THREE.PlaneGeometry(64, 140),
      new THREE.MeshStandardMaterial({ map: floorTex, color: 0xbcb4a8, roughness: 0.96 })
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.set(0, 0, -58);
    scene.add(floor);

    // ceiling with a hole above the lift shaft
    const shape = new THREE.Shape();
    shape.moveTo(-30, -126);
    shape.lineTo(30, -126);
    shape.lineTo(30, 10);
    shape.lineTo(-30, 10);
    shape.closePath();
    const hole = new THREE.Path();
    hole.moveTo(-2.7, -118);
    hole.lineTo(2.7, -118);
    hole.lineTo(2.7, -112);
    hole.lineTo(-2.7, -112);
    hole.closePath();
    shape.holes.push(hole);
    const ceilGeo = new THREE.ShapeGeometry(shape);
    ceilGeo.rotateX(Math.PI / 2); // faces become downward
    const ceil = new THREE.Mesh(ceilGeo, new THREE.MeshStandardMaterial({ color: 0x2e2a26, roughness: 1, side: THREE.DoubleSide }));
    // ShapeGeometry built in XY; after rotateX(+90deg) Y(shape)->-Z... place manually:
    ceil.position.y = 6.0;
    scene.add(ceil);

    // torches along the path
    this._torch(3.2, 2.6, 2.8);
    this._torch(-1.45, 2.4, -14);
    this._torch(1.45, 2.4, -22);
    this._torch(-6.4, 2.6, -28);
    this._torch(6.4, 2.6, -33);
    this._torch(1.85, 2.4, -45);
    this._torch(-7.2, 2.6, -58);
    this._torch(7.2, 2.6, -63);
    this._torch(-1.65, 2.4, -73);
    this._torch(9.5, 3.0, -88, 22);
    this._torch(-9.5, 3.0, -88, 22);
    this._torch(0, 3.2, -107.5, 22);
    this._torch(2.6, 2.6, -114);

    // light shaft in the start chamber (the hole you fell through)
    const shaft = new THREE.Mesh(
      new THREE.CylinderGeometry(1.4, 2.1, 6, 16, 1, true),
      new THREE.MeshBasicMaterial({
        color: 0xb8cce0, transparent: true, opacity: 0.10,
        blending: THREE.AdditiveBlending, side: THREE.DoubleSide, depthWrite: false,
      })
    );
    shaft.position.set(0, 3, 1.5);
    scene.add(shaft);
    const skyDisc = new THREE.Mesh(
      new THREE.CircleGeometry(1.4, 16),
      new THREE.MeshBasicMaterial({ color: 0xcfe2f2 })
    );
    skyDisc.rotation.x = Math.PI / 2;
    skyDisc.position.set(0, 5.95, 1.5);
    scene.add(skyDisc);
    const spot = new THREE.SpotLight(0xbdd4ec, 60, 30, 0.45, 0.7, 1.6);
    spot.position.set(0, 6, 1.5);
    spot.target.position.set(0, 0, 1.5);
    scene.add(spot, spot.target);
  }

  _buildDressing() {
    const scene = this.scene;
    const stoneMat = new THREE.MeshStandardMaterial({ color: 0x4e4a44, roughness: 1 });
    const oldWood = new THREE.MeshStandardMaterial({ color: 0x33271a, roughness: 1 });

    // scattered coffins / rubble
    const coffin = (x, z, ry, tilt = 0) => {
      const c = new THREE.Mesh(new THREE.BoxGeometry(0.7, 0.5, 2.0), oldWood);
      c.position.set(x, 0.22, z);
      c.rotation.set(tilt, ry, 0);
      scene.add(c);
    };
    coffin(-3.4, 2.4, 0.7, 0.12);
    coffin(4.0, -0.8, -0.4, 0);
    coffin(-5.2, -29.5, 1.2, 0.2);
    coffin(5.6, -26.5, 0.2, 0);
    coffin(-5.8, -62.5, 2.2, 0.15);

    const rubble = (x, z, s) => {
      const r = new THREE.Mesh(new THREE.DodecahedronGeometry(s, 0), stoneMat);
      r.position.set(x, s * 0.5, z);
      r.rotation.set(hash2(x, z) * 3, hash2(z, x) * 3, 0);
      scene.add(r);
    };
    rubble(2.8, -8, 0.4); rubble(-4.8, -25.5, 0.55); rubble(5.9, -31, 0.4);
    rubble(-1.5, -50, 0.32); rubble(6.4, -57.5, 0.5); rubble(-6.6, -64, 0.45);
    rubble(9.8, -92, 0.7); rubble(-9.4, -100, 0.8); rubble(7.5, -103.5, 0.6);

    // cool light falling over the arena from a crevice above
    const arenaSpot = new THREE.SpotLight(0xa8c0dc, 200, 34, 1.05, 0.55, 1.6);
    arenaSpot.position.set(0, 7.5, -96);
    arenaSpot.target.position.set(0, 0, -96);
    scene.add(arenaSpot, arenaSpot.target);

    // shallow water in the boss arena
    const water = new THREE.Mesh(
      new THREE.CircleGeometry(12.2, 40),
      new THREE.MeshStandardMaterial({ color: 0x0a1016, roughness: 0.25, metalness: 0.55 })
    );
    water.rotation.x = -Math.PI / 2;
    water.position.set(0, 0.03, -96);
    scene.add(water);

    // broken pillars ringing the arena
    for (let i = 0; i < 7; i++) {
      const a = (i / 7) * Math.PI * 2 + 0.3;
      const pr = 11.6;
      const h = 1.5 + hash2(i, 7) * 3.4;
      const pil = new THREE.Mesh(new THREE.CylinderGeometry(0.55, 0.65, h, 8), stoneMat);
      pil.position.set(Math.sin(a) * pr, h / 2, -96 + Math.cos(a) * pr);
      pil.rotation.z = (hash2(i, 3) - 0.5) * 0.14;
      scene.add(pil);
    }
  }

  makeGrace(x, z, name) {
    const g = new THREE.Group();
    const mat = new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,233,170,1)', 'rgba(214,160,60,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
    });
    const spr = new THREE.Sprite(mat);
    spr.scale.set(1.5, 1.5, 1);
    spr.position.y = 0.75;
    g.add(spr);
    const core = new THREE.Sprite(new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,255,235,1)', 'rgba(255,220,130,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
    }));
    core.scale.set(0.5, 0.5, 1);
    core.position.y = 0.75;
    g.add(core);
    const light = new THREE.PointLight(0xf2cd7a, 6, 11, 2);
    light.position.y = 1;
    g.add(light);
    g.position.set(x, 0, z);
    this.scene.add(g);
    const grace = { group: g, spr, core, name, pos: new THREE.Vector3(x, 0, z) };
    this.graces.push(grace);
    return grace;
  }

  makeMessage(x, z) {
    const g = new THREE.Group();
    const stone = new THREE.Mesh(
      new THREE.CylinderGeometry(0.34, 0.4, 0.07, 10),
      new THREE.MeshStandardMaterial({ color: 0x3b2a30, roughness: 0.9 })
    );
    stone.position.y = 0.035;
    g.add(stone);
    const glow = new THREE.Sprite(new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,120,60,0.9)', 'rgba(180,40,30,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
    }));
    glow.scale.set(0.85, 0.85, 1);
    glow.position.y = 0.22;
    g.add(glow);
    g.position.set(x, 0, z);
    this.scene.add(g);
    return g;
  }

  _buildFogGate() {
    const geo = new THREE.PlaneGeometry(3.8, 5.0);
    const mat = new THREE.MeshBasicMaterial({
      color: 0xd8c894, transparent: true, opacity: 0.32,
      side: THREE.DoubleSide, depthWrite: false,
    });
    this.fogGate = new THREE.Mesh(geo, mat);
    this.fogGate.position.set(0, 2.2, -80);
    this.scene.add(this.fogGate);

    const glow = new THREE.Mesh(geo.clone(), new THREE.MeshBasicMaterial({
      color: 0xf5e6b0, transparent: true, opacity: 0.12,
      side: THREE.DoubleSide, depthWrite: false, blending: THREE.AdditiveBlending,
    }));
    glow.position.set(0, 2.2, -80.04);
    this.fogGlow = glow;
    this.scene.add(glow);

    this.addBlocker('fog', -2.2, 2.2, -80.45, -79.55);
  }

  _buildPortcullis() {
    const g = new THREE.Group();
    const mat = new THREE.MeshStandardMaterial({ color: 0x2c2c30, roughness: 0.5, metalness: 0.7 });
    for (let i = -3; i <= 3; i++) {
      const bar = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.055, 5.2, 6), mat);
      bar.position.set(i * 0.48, 2.6, 0);
      g.add(bar);
    }
    for (const y of [0.9, 2.6, 4.3]) {
      const h = new THREE.Mesh(new THREE.BoxGeometry(3.4, 0.12, 0.12), mat);
      h.position.y = y;
      g.add(h);
    }
    g.position.set(0, 0, -109.4);
    this.scene.add(g);
    this.portcullis = g;
    this.portcullisOpen = false;
    this.addBlocker('portcullis', -2.2, 2.2, -109.9, -108.9);
  }

  _buildLift() {
    const mat = new THREE.MeshStandardMaterial({ color: 0x4a4540, roughness: 0.8, metalness: 0.3 });
    const trim = new THREE.MeshStandardMaterial({ color: 0x7a6a45, roughness: 0.5, metalness: 0.6 });
    this.lift = new THREE.Group();
    const plate = new THREE.Mesh(new THREE.BoxGeometry(4.4, 0.3, 4.8), mat);
    plate.position.y = -0.15;
    this.lift.add(plate);
    for (const [px, pz] of [[-2.0, -2.2], [2.0, -2.2], [-2.0, 2.2], [2.0, 2.2]]) {
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.08, 1.1, 6), trim);
      post.position.set(px, 0.55, pz);
      this.lift.add(post);
    }
    // center lever
    const lever = new THREE.Group();
    const base = new THREE.Mesh(new THREE.CylinderGeometry(0.18, 0.24, 0.5, 8), mat);
    base.position.y = 0.25;
    lever.add(base);
    const arm = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.8, 6), trim);
    arm.position.y = 0.8;
    arm.rotation.z = 0.4;
    lever.add(arm);
    lever.position.set(0, 0, -1.6);
    this.lift.add(lever);
    this.leverArm = arm;

    this.lift.position.set(0, 0, -115);
    this.scene.add(this.lift);

    // shaft walls (cave walls cover y<6; these cover the ride above)
    const shaftMat = new THREE.MeshStandardMaterial({ color: 0x3c3835, roughness: 1 });
    const wall = (x, y, z, w, h, d) => {
      const me = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), shaftMat);
      me.position.set(x, y, z);
      this.scene.add(me);
    };
    wall(-3.1, 9.75, -115, 1, 19.5, 6.4);    // left side
    wall(3.1, 9.75, -115, 1, 19.5, 6.4);     // right side
    wall(0, 12.75, -112.1, 5.4, 13.5, 1);    // chamber side: open y0-6 (entrance), sealed above
    wall(0, 7, -117.9, 5.4, 14, 1);          // hall side: sealed y0-14, open above (exit into hall)
  }

  _buildUpperHall() {
    const scene = this.scene;
    const stone = new THREE.MeshStandardMaterial({ color: 0x57524c, roughness: 0.95 });
    const dark = new THREE.MeshStandardMaterial({ color: 0x37332f, roughness: 1 });

    const box = (x, y, z, w, h, d, m = stone) => {
      const me = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), m);
      me.position.set(x, y, z);
      scene.add(me);
      return me;
    };

    // hall floor / walls / ceiling (floor at y=14)
    box(0, 13.7, -125, 8.2, 0.6, 15.2);           // floor slab z[-132.6,-117.4], ends at shaft edge
    box(-3.6, 16.75, -124.3, 1.2, 6.5, 16.6, dark);
    box(3.6, 16.75, -124.3, 1.2, 6.5, 16.6, dark);
    box(0, 20.3, -124.3, 8.4, 1.2, 16.6, dark);   // ceiling

    // door wall at z=-131 with a 5-wide, 5.5-high opening
    box(-4.05, 17, -131.2, 3.2, 7.2, 1.4, dark);  // x[-5.65,-2.45]
    box(4.05, 17, -131.2, 3.2, 7.2, 1.4, dark);
    box(0, 20.0, -131.2, 5.0, 1.4, 1.4, dark);    // lintel above opening (opening top 19.4)

    // ornate door frame
    const gold = new THREE.MeshStandardMaterial({ color: 0x8a7448, roughness: 0.4, metalness: 0.7 });
    box(-2.55, 16.7, -131.2, 0.25, 5.6, 1.5, gold);
    box(2.55, 16.7, -131.2, 0.25, 5.6, 1.5, gold);
    box(0, 19.45, -131.2, 5.3, 0.25, 1.5, gold);

    // the great doors — hinged panels
    const doorMat = new THREE.MeshStandardMaterial({ color: 0x4a3b28, roughness: 0.7, metalness: 0.25 });
    const mkDoor = (side) => {
      const pivot = new THREE.Group();
      pivot.position.set(side * 2.5, 14, -131);
      const panel = new THREE.Mesh(new THREE.BoxGeometry(2.5, 5.4, 0.22), doorMat);
      panel.position.set(-side * 1.25, 2.7, 0);
      pivot.add(panel);
      for (const yy of [1.2, 2.7, 4.2]) {
        const band = new THREE.Mesh(new THREE.BoxGeometry(2.4, 0.16, 0.26), gold);
        band.position.set(-side * 1.25, yy, 0);
        pivot.add(band);
      }
      scene.add(pivot);
      return pivot;
    };
    this.doorL = mkDoor(-1);
    this.doorR = mkDoor(1);
    this.addBlocker('doors', -3.2, 3.2, -131.7, -130.5);

    // torches in the hall
    this._torch(-2.9, 16.6, -121);
    this._torch(2.9, 16.6, -126);

    // ---- vista platform (outside the doors) ----
    box(0, 13.5, -139, 19, 1.1, 18, stone);              // platform slab, top y=14.05? top=14.05; close enough
    box(0, 5, -139.5, 17, 17, 15, dark);                  // cliff mass below
    // broken columns on the platform edges
    for (const [cx, cz, h] of [[-7.5, -132.5, 2.6], [7.5, -132.5, 3.4], [-7.6, -145, 1.8], [7.6, -145.5, 2.2]]) {
      const c = new THREE.Mesh(new THREE.CylinderGeometry(0.5, 0.6, h, 8), stone);
      c.position.set(cx, 14 + h / 2, cz);
      scene.add(c);
    }

    // warm "sunlight" spot that only covers the platform area
    const sun = new THREE.SpotLight(0xffe3b2, 4200, 110, 0.72, 0.55, 1.8);
    sun.position.set(12, 48, -112);
    sun.target.position.set(0, 14, -140);
    scene.add(sun, sun.target);
  }

  _buildVista() {
    const scene = this.scene;

    // sky dome
    const skyGeo = new THREE.SphereGeometry(1450, 24, 16);
    const pos = skyGeo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const top = new THREE.Color(0x3a5b94), mid = new THREE.Color(0x9db4d2), hor = new THREE.Color(0xddb877);
    const tmp = new THREE.Color();
    for (let i = 0; i < pos.count; i++) {
      const y = pos.getY(i) / 1450;
      if (y > 0.25) tmp.lerpColors(mid, top, Math.min(1, (y - 0.25) / 0.6));
      else tmp.lerpColors(hor, mid, Math.max(0, (y + 0.12) / 0.37));
      colors[i * 3] = tmp.r; colors[i * 3 + 1] = tmp.g; colors[i * 3 + 2] = tmp.b;
    }
    skyGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    const sky = new THREE.Mesh(skyGeo, new THREE.MeshBasicMaterial({
      vertexColors: true, side: THREE.BackSide, fog: false, depthWrite: false,
    }));
    sky.position.set(0, 0, -300);
    sky.renderOrder = -10;
    scene.add(sky);

    // sun glow
    const sunSpr = new THREE.Sprite(new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,250,225,1)', 'rgba(255,200,110,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, fog: false,
    }));
    sunSpr.scale.set(260, 260, 1);
    sunSpr.position.set(480, 260, -1150);
    scene.add(sunSpr);

    // height function shared by terrain + props
    const stormX = -230, stormZ = -480;
    const height = (x, z) => {
      let h = fbm(x * 0.012, z * 0.012) * 26 - 6;
      const sd = Math.hypot(x - stormX, z - stormZ);
      h += 46 * Math.exp(-(sd * sd) / (150 * 150));               // Stormveil hill
      const nearD = Math.max(0, -z - 165);                         // flatten near the cliff
      h *= Math.min(1, nearD / 130) * 0.85 + 0.15;
      if (z > -165) h = Math.min(h, 2);
      return h;
    };
    this._vistaHeight = height;

    // terrain (vertex-colored, fake-lit — unaffected by scene lights)
    const TW = 1700, TD = 1150, SX = 110, SZ = 80;
    const terrGeo = new THREE.PlaneGeometry(TW, TD, SX, SZ);
    terrGeo.rotateX(-Math.PI / 2);
    const tp = terrGeo.attributes.position;
    const tc = new Float32Array(tp.count * 3);
    const grass = new THREE.Color(0x70803d), gold = new THREE.Color(0xa6924c),
          rock = new THREE.Color(0x6e675c), dirt = new THREE.Color(0x57543a);
    const sunDir = new THREE.Vector3(0.5, 0.75, 0.45).normalize();
    const cv = new THREE.Color();
    for (let i = 0; i < tp.count; i++) {
      const x = tp.getX(i), z = tp.getZ(i) - 690; // recentre: plane z [-575,575] -> world z [-1265,-115]
      const h = height(x, z);
      tp.setY(i, h);
      tp.setZ(i, z);
      // fake normal for shading
      const e = 6;
      const hx = height(x + e, z) - height(x - e, z);
      const hz = height(x, z + e) - height(x, z - e);
      const n = new THREE.Vector3(-hx / (2 * e), 1, -hz / (2 * e)).normalize();
      const light = Math.max(0.25, n.dot(sunDir)) * 1.15;
      const slope = 1 - n.y;
      const mix = vnoise(x * 0.03, z * 0.03);
      cv.lerpColors(grass, gold, mix * 0.9);
      if (slope > 0.18) cv.lerp(rock, Math.min(1, (slope - 0.18) * 4));
      if (h < -2) cv.lerp(dirt, 0.5);
      cv.multiplyScalar(light);
      tc[i * 3] = cv.r; tc[i * 3 + 1] = cv.g; tc[i * 3 + 2] = cv.b;
    }
    terrGeo.computeVertexNormals();
    terrGeo.setAttribute('color', new THREE.BufferAttribute(tc, 3));
    const terrain = new THREE.Mesh(terrGeo, new THREE.MeshBasicMaterial({ vertexColors: true }));
    scene.add(terrain);

    // scattered trees (dark cones — distant woods)
    const treeGeo = new THREE.ConeGeometry(3.2, 9, 6);
    const treeMat = new THREE.MeshBasicMaterial({ color: 0x2e3b26 });
    const NT = 160;
    const trees = new THREE.InstancedMesh(treeGeo, treeMat, NT);
    const tm = new THREE.Matrix4();
    let placed = 0, attempts = 0;
    while (placed < NT && attempts < 1200) {
      attempts++;
      const x = (hash2(attempts, 7) - 0.5) * 1500;
      const z = -210 - hash2(attempts, 13) * 850;
      if (Math.hypot(x - stormX, z - stormZ) < 190) continue;
      if (Math.hypot(x - 190, z + 640) < 160) continue; // keep Erdtree base clear
      const h = height(x, z);
      const s = 0.8 + hash2(attempts, 3) * 1.6;
      tm.makeScale(s, s, s);
      tm.setPosition(x, h + 4.5 * s - 0.5, z);
      trees.setMatrixAt(placed++, tm);
    }
    trees.count = placed;
    trees.instanceMatrix.needsUpdate = true;
    scene.add(trees);

    // THE ERDTREE
    const erdX = 105, erdZ = -620;
    const erd = new THREE.Group();
    const trunkMat = new THREE.MeshBasicMaterial({ color: 0xcab183 });
    const trunk = new THREE.Mesh(new THREE.CylinderGeometry(9, 22, 210, 10), trunkMat);
    trunk.position.y = 105;
    erd.add(trunk);
    for (let i = 0; i < 5; i++) {
      const a = i * 1.7;
      const br = new THREE.Mesh(new THREE.CylinderGeometry(2.5, 5, 90, 6), trunkMat);
      br.position.set(Math.sin(a) * 38, 195, Math.cos(a) * 38);
      br.rotation.z = Math.sin(a) * 0.7;
      br.rotation.x = Math.cos(a) * 0.7;
      erd.add(br);
    }
    const canopyMat = new THREE.MeshBasicMaterial({ color: 0xf2cd78 });
    const blobs = [
      [0, 255, 0, 105], [-65, 225, 12, 66], [62, 230, -10, 62],
      [-30, 215, -52, 55], [35, 218, 52, 57], [0, 285, 0, 70], [-80, 200, -30, 44], [85, 205, 28, 46],
    ];
    for (const [bx, by, bz, br] of blobs) {
      const blob = new THREE.Mesh(new THREE.SphereGeometry(br, 10, 8), canopyMat);
      blob.position.set(bx, by, bz);
      blob.scale.y = 0.62;
      erd.add(blob);
    }
    const erdGlow = new THREE.Sprite(new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,225,140,0.4)', 'rgba(255,200,90,0)'),
      blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, fog: false,
    }));
    erdGlow.scale.set(380, 380, 1);
    erdGlow.position.y = 250;
    erd.add(erdGlow);
    erd.scale.setScalar(0.72); // keep the canopy inside the doorway framing
    erd.position.set(erdX, Math.max(0, height(erdX, erdZ)) - 4, erdZ);
    scene.add(erd);

    // Stormveil Castle silhouette on its hill
    const castle = new THREE.Group();
    const cMat = new THREE.MeshBasicMaterial({ color: 0x4b4a55 });
    const cDark = new THREE.MeshBasicMaterial({ color: 0x3c3b45 });
    const cb = (x, y, z, w, h, d, m = cMat) => {
      const me = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), m);
      me.position.set(x, y, z);
      castle.add(me);
    };
    cb(0, 22, 0, 80, 44, 60, cDark);          // keep
    cb(-50, 32, 10, 22, 64, 22);              // towers
    cb(48, 38, -8, 20, 76, 20);
    cb(10, 44, 18, 16, 56, 16);
    cb(-20, 50, -14, 13, 60, 13);
    for (const [tx, tz, tw] of [[-50, 10, 22], [48, -8, 20], [10, 18, 16], [-20, -14, 13]]) {
      const cone = new THREE.Mesh(new THREE.ConeGeometry(tw * 0.75, tw * 1.1, 4), cDark);
      cone.position.set(tx, tz === 10 ? 70 : 82, tz);
      castle.add(cone);
    }
    const ch = height(stormX, stormZ);
    castle.position.set(stormX, ch, stormZ);
    scene.add(castle);

    // a few clouds
    const cloudMat = new THREE.SpriteMaterial({
      map: radialTexture('rgba(255,248,235,0.55)', 'rgba(255,248,235,0)'),
      depthWrite: false, transparent: true, fog: false,
    });
    for (const [cx, cy, cz, cs] of [[-350, 260, -900, 420], [240, 300, -1000, 520], [-40, 230, -820, 300], [500, 260, -880, 380]]) {
      const cl = new THREE.Sprite(cloudMat.clone());
      cl.scale.set(cs, cs * 0.32, 1);
      cl.position.set(cx, cy, cz);
      scene.add(cl);
    }
  }

  _buildDust() {
    const N = 220;
    const g = new THREE.BufferGeometry();
    const pos = new Float32Array(N * 3);
    for (let i = 0; i < N; i++) {
      pos[i * 3] = (hash2(i, 1) - 0.5) * 24;
      pos[i * 3 + 1] = 0.3 + hash2(i, 2) * 4.5;
      pos[i * 3 + 2] = 6 - hash2(i, 3) * 126;
    }
    g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    const m = new THREE.PointsMaterial({
      color: 0xa08c60, size: 0.05, transparent: true, opacity: 0.5,
      blending: THREE.AdditiveBlending, depthWrite: false,
    });
    this.dust = new THREE.Points(g, m);
    this.scene.add(this.dust);
  }

  // ---- runtime -----------------------------------------------------------
  openPortcullis() {
    this.portcullisOpen = true;
    this.removeBlocker('portcullis');
  }

  dissolveFog() {
    this.removeBlocker('fog');
    this.fogGate.visible = false;
    this.fogGlow.visible = false;
  }
  restoreFog() {
    if (!this.blockers.find((b) => b.id === 'fog')) this.addBlocker('fog', -2.2, 2.2, -80.45, -79.55);
    this.fogGate.visible = true;
    this.fogGlow.visible = true;
  }

  startLift() {
    if (this.liftState !== 'down') return;
    this.liftState = 'rising';
    this.leverArm.rotation.z = -0.4;
  }

  openDoors() {
    if (this.doorState !== 'closed') return;
    this.doorState = 'opening';
  }

  update(dt, t) {
    this.t = t;
    // torch flicker
    for (const to of this.torches) {
      const f = Math.sin(t * 11 + to.seed) * 0.5 + Math.sin(t * 23 + to.seed * 2) * 0.3;
      to.light.intensity = to.base * (1 + f * 0.18);
      to.flame.scale.set(0.7 + f * 0.06, 1.0 + f * 0.12, 1);
    }
    // grace pulse
    for (const gr of this.graces) {
      const p = 1 + Math.sin(t * 2.2 + gr.pos.x) * 0.12;
      gr.spr.scale.set(1.5 * p, 1.5 * p, 1);
      gr.core.position.y = 0.75 + Math.sin(t * 1.4) * 0.06;
    }
    // fog shimmer
    if (this.fogGate.visible) {
      this.fogGate.material.opacity = 0.30 + Math.sin(t * 1.7) * 0.05;
      this.fogGlow.material.opacity = 0.10 + Math.sin(t * 2.3 + 1) * 0.04;
    }
    // portcullis slide
    if (this.portcullisOpen && this.portcullis.position.y < 4.6) {
      this.portcullis.position.y = Math.min(4.6, this.portcullis.position.y + dt * 1.4);
    }
    // lift
    if (this.liftState === 'rising') {
      this.liftY = Math.min(14, this.liftY + dt * 2.3);
      this.lift.position.y = this.liftY;
      if (this.liftY >= 14) this.liftState = 'up';
    }
    // doors
    if (this.doorState === 'opening') {
      this._doorT = Math.min(1, this._doorT + dt / 2.6);
      const k = this._doorT * this._doorT * (3 - 2 * this._doorT);
      this.doorL.rotation.y = -k * 1.9;
      this.doorR.rotation.y = k * 1.9;
      if (this._doorT >= 1) {
        this.doorState = 'open';
        this.removeBlocker('doors');
      }
    }
    // dust drift
    this.dust.position.y = Math.sin(t * 0.25) * 0.3;
  }
}
