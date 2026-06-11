// All audio is synthesized with WebAudio — no asset files.
export class Sfx {
  constructor() {
    this.ctx = null;
    this.master = null;
    this._noiseBuf = null;
    this._bossNodes = null;
    this._bossTimer = null;
    this._ambNodes = null;
    this._dripTimer = null;
  }

  ensure() {
    if (!this.ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      this.ctx = new AC();
      this.master = this.ctx.createGain();
      this.master.gain.value = 0.45;
      this.master.connect(this.ctx.destination);
    }
    if (this.ctx.state === 'suspended') this.ctx.resume();
  }

  get t() { return this.ctx ? this.ctx.currentTime : 0; }

  noise() {
    if (!this._noiseBuf) {
      const len = this.ctx.sampleRate * 2;
      this._noiseBuf = this.ctx.createBuffer(1, len, this.ctx.sampleRate);
      const d = this._noiseBuf.getChannelData(0);
      for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
    }
    const src = this.ctx.createBufferSource();
    src.buffer = this._noiseBuf;
    src.loop = true;
    return src;
  }

  // helper: gain node with attack/decay envelope, auto-connected to master
  env(peak, attack, decay, when = 0) {
    const g = this.ctx.createGain();
    const t0 = this.t + when;
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.linearRampToValueAtTime(peak, t0 + attack);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + attack + decay);
    g.connect(this.master);
    return { g, t0 };
  }

  tone(type, f0, f1, peak, attack, decay, when = 0) {
    if (!this.ctx) return;
    const o = this.ctx.createOscillator();
    o.type = type;
    const { g, t0 } = this.env(peak, attack, decay, when);
    o.frequency.setValueAtTime(f0, t0);
    o.frequency.exponentialRampToValueAtTime(Math.max(1, f1), t0 + attack + decay);
    o.connect(g);
    o.start(t0);
    o.stop(t0 + attack + decay + 0.05);
  }

  noiseBurst(fc0, fc1, q, peak, attack, decay, when = 0) {
    if (!this.ctx) return;
    const src = this.noise();
    const f = this.ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.Q.value = q;
    const { g, t0 } = this.env(peak, attack, decay, when);
    f.frequency.setValueAtTime(fc0, t0);
    f.frequency.exponentialRampToValueAtTime(Math.max(20, fc1), t0 + attack + decay);
    src.connect(f).connect(g);
    src.start(t0);
    src.stop(t0 + attack + decay + 0.05);
  }

  // ---- one-shots ----
  swing()      { this.noiseBurst(900, 260, 1.6, 0.20, 0.03, 0.16); }
  swingBig()   { this.noiseBurst(600, 150, 1.4, 0.28, 0.05, 0.24); }
  roll()       { this.noiseBurst(420, 150, 1.0, 0.14, 0.04, 0.22); }
  footstep()   { this.noiseBurst(300, 120, 1.2, 0.05, 0.005, 0.07); }

  hitFlesh() {
    this.noiseBurst(700, 180, 1.0, 0.35, 0.005, 0.13);
    this.tone('sine', 160, 55, 0.3, 0.005, 0.14);
  }
  hitBlock() {
    this.tone('square', 1900, 900, 0.10, 0.002, 0.07);
    this.tone('square', 2600, 1400, 0.06, 0.002, 0.05);
    this.noiseBurst(3000, 1400, 2.5, 0.16, 0.002, 0.09);
  }
  guardBreak() {
    this.hitBlock();
    this.tone('sawtooth', 300, 70, 0.22, 0.01, 0.4);
  }
  playerHurt() {
    this.hitFlesh();
    this.tone('sine', 90, 40, 0.3, 0.01, 0.3);
  }
  flaskDrink() {
    this.tone('sine', 300, 600, 0.07, 0.05, 0.35);
    this.noiseBurst(500, 900, 2, 0.04, 0.1, 0.4);
  }
  heal() { this.tone('sine', 520, 880, 0.08, 0.2, 0.7); }

  enemyAlert() { this.tone('sawtooth', 180, 90, 0.10, 0.02, 0.35); }
  enemyDie()   { this.tone('sawtooth', 140, 38, 0.16, 0.02, 0.6); this.noiseBurst(400, 100, 1, 0.18, 0.01, 0.4); }

  grace() {
    [523, 659, 784, 1047].forEach((f, i) => this.tone('sine', f, f, 0.07, 0.02, 1.6, i * 0.13));
  }
  runePickup() {
    [880, 1175, 1568].forEach((f, i) => this.tone('sine', f, f, 0.05, 0.01, 0.5, i * 0.06));
  }
  message() { this.tone('sine', 740, 740, 0.05, 0.01, 0.4); }

  died() {
    this.tone('sine', 110, 36, 0.35, 0.02, 2.8);
    this.tone('sine', 165, 55, 0.18, 0.02, 2.4);
    this.noiseBurst(200, 60, 1, 0.12, 0.05, 1.5);
  }
  felled() {
    [392, 494, 587, 784].forEach((f, i) => this.tone('sine', f, f, 0.09, 0.03, 2.0, i * 0.18));
    this.tone('sine', 98, 98, 0.16, 0.05, 2.6);
  }
  bossRoar() {
    this.tone('sawtooth', 220, 60, 0.25, 0.08, 1.2);
    this.tone('sawtooth', 165, 45, 0.2, 0.08, 1.4);
    this.noiseBurst(500, 120, 1, 0.2, 0.1, 1.2);
  }
  thud() {
    this.tone('sine', 80, 30, 0.4, 0.005, 0.35);
    this.noiseBurst(250, 70, 1, 0.25, 0.005, 0.25);
  }
  liftRumble() {
    this.noiseBurst(120, 80, 0.8, 0.18, 1.5, 5.0);
    this.tone('sine', 55, 48, 0.2, 1.0, 5.5);
  }
  doorCreak() {
    this.tone('sawtooth', 70, 130, 0.07, 0.8, 1.8);
    this.noiseBurst(400, 900, 3, 0.05, 0.9, 1.6);
    this.tone('sine', 50, 40, 0.22, 0.1, 2.2, 0.2);
  }
  lever() { this.tone('square', 220, 110, 0.08, 0.005, 0.2); this.thud(); }

  // ---- ambient loop (cave wind + drips) ----
  startAmbient() {
    if (!this.ctx || this._ambNodes) return;
    const src = this.noise();
    const f = this.ctx.createBiquadFilter();
    f.type = 'lowpass';
    f.frequency.value = 160;
    const g = this.ctx.createGain();
    g.gain.value = 0.035;
    src.connect(f).connect(g).connect(this.master);
    src.start();
    this._ambNodes = [src, g];
    const drip = () => {
      if (!this._ambNodes) return;
      const fr = 900 + Math.random() * 1400;
      this.tone('sine', fr, fr * 0.8, 0.025, 0.002, 0.4);
      this.tone('sine', fr, fr * 0.8, 0.012, 0.002, 0.5, 0.22);
      this._dripTimer = setTimeout(drip, 2500 + Math.random() * 6000);
    };
    this._dripTimer = setTimeout(drip, 2000);
  }

  stopAmbient() {
    if (this._ambNodes) { try { this._ambNodes[0].stop(); } catch (e) {} this._ambNodes = null; }
    clearTimeout(this._dripTimer);
  }

  // ---- boss music: low drone + slow war drums ----
  startBossMusic() {
    if (!this.ctx || this._bossNodes) return;
    const g = this.ctx.createGain();
    g.gain.value = 0.0;
    g.gain.linearRampToValueAtTime(0.5, this.t + 2.5);
    g.connect(this.master);
    const drones = [55, 82.5, 110].map((f, i) => {
      const o = this.ctx.createOscillator();
      o.type = 'sawtooth';
      o.frequency.value = f;
      const lp = this.ctx.createBiquadFilter();
      lp.type = 'lowpass';
      lp.frequency.value = 220;
      const og = this.ctx.createGain();
      og.gain.value = i === 0 ? 0.06 : 0.03;
      o.connect(lp).connect(og).connect(g);
      o.start();
      return o;
    });
    this._bossNodes = { g, drones };

    const bpm = 96;
    const beat = 60 / bpm;
    let bar = 0;
    const playBar = () => {
      if (!this._bossNodes) return;
      const drum = (when, f, peak) => {
        const o = this.ctx.createOscillator();
        o.type = 'sine';
        const dg = this.ctx.createGain();
        const t0 = this.t + when;
        o.frequency.setValueAtTime(f, t0);
        o.frequency.exponentialRampToValueAtTime(f * 0.4, t0 + 0.3);
        dg.gain.setValueAtTime(peak, t0);
        dg.gain.exponentialRampToValueAtTime(0.001, t0 + 0.4);
        o.connect(dg).connect(g);
        o.start(t0);
        o.stop(t0 + 0.5);
      };
      drum(0, 70, 0.5);
      drum(beat * 1.5, 58, 0.35);
      drum(beat * 2, 70, 0.4);
      if (bar % 2 === 1) drum(beat * 3.5, 95, 0.3);
      if (bar % 4 === 3) { drum(beat * 3, 58, 0.3); drum(beat * 3.25, 58, 0.25); }
      bar++;
      this._bossTimer = setTimeout(playBar, beat * 4 * 1000);
    };
    playBar();
  }

  stopBossMusic() {
    if (!this._bossNodes) return;
    const { g, drones } = this._bossNodes;
    this._bossNodes = null;
    clearTimeout(this._bossTimer);
    g.gain.linearRampToValueAtTime(0.0001, this.t + 1.5);
    setTimeout(() => { drones.forEach((o) => { try { o.stop(); } catch (e) {} }); g.disconnect(); }, 1700);
  }
}
