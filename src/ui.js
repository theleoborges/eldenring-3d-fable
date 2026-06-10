// DOM HUD layer. All game UI is HTML/CSS over the canvas.
const $ = (id) => document.getElementById(id);

class UI {
  constructor() {
    this.hud = $('hud');
    this.hpFill = document.querySelector('.bar.hp .fill');
    this.hpChip = document.querySelector('.bar.hp .chip');
    this.stFill = document.querySelector('.bar.st .fill');
    this.flasksEl = $('flasks');
    this.runesEl = $('runes');
    this.runeCount = $('rune-count');
    this.bossbar = $('bossbar');
    this.bossName = document.querySelector('#bossbar .boss-name');
    this.bossFill = document.querySelector('.bar.boss .fill');
    this.bossChip = document.querySelector('.bar.boss .chip');
    this.promptEl = $('prompt');
    this.centerEl = $('center-text');
    this.tutorialEl = $('tutorial');
    this.tutorialText = $('tutorial-text');
    this.vignette = $('vignette');
    this.fader = $('fader');
    this.enemyBarsEl = $('enemy-bars');
    this.lockdot = $('lockdot');
    this.titleScreen = $('title-screen');
    this.endScreen = $('end-screen');
    this.endStats = $('end-stats');
    this.pausedEl = $('paused');

    this._ebars = new Map();
    this._centerTimer = null;
    this._vinTimer = null;
    this._lastFlasks = -1;
    this._lastRunes = -1;
  }

  showHud(v) { this.hud.classList.toggle('hidden', !v); }

  setHP(frac, chipFrac) {
    this.hpFill.style.transform = `scaleX(${Math.max(0, frac)})`;
    this.hpChip.style.transform = `scaleX(${Math.max(0, chipFrac)})`;
  }
  setStamina(frac) { this.stFill.style.transform = `scaleX(${Math.max(0, frac)})`; }

  setFlasks(n, max) {
    if (n === this._lastFlasks) return;
    this._lastFlasks = n;
    this.flasksEl.innerHTML = '';
    for (let i = 0; i < max; i++) {
      const d = document.createElement('div');
      d.className = 'flask' + (i < n ? '' : ' empty');
      this.flasksEl.appendChild(d);
    }
  }

  setRunes(n) {
    if (n === this._lastRunes) return;
    this._lastRunes = n;
    this.runeCount.textContent = n;
    this.runesEl.classList.remove('pop');
    void this.runesEl.offsetWidth;
    this.runesEl.classList.add('pop');
  }

  showBoss(name) {
    this.bossName.textContent = name;
    this.bossbar.classList.remove('hidden');
  }
  setBoss(frac, chipFrac) {
    this.bossFill.style.transform = `scaleX(${Math.max(0, frac)})`;
    this.bossChip.style.transform = `scaleX(${Math.max(0, chipFrac)})`;
  }
  hideBoss() { this.bossbar.classList.add('hidden'); }

  prompt(html) {
    if (!html) { this.promptEl.classList.add('hidden'); return; }
    this.promptEl.innerHTML = html;
    this.promptEl.classList.remove('hidden');
  }

  // cls: died | felled | area | notice
  center(text, cls, hold = 2.4) {
    clearTimeout(this._centerTimer);
    const el = this.centerEl;
    el.className = cls;
    el.textContent = text;
    el.classList.remove('hidden');
    void el.offsetWidth;
    el.classList.add('show');
    this._centerTimer = setTimeout(() => {
      el.classList.remove('show');
      this._centerTimer = setTimeout(() => el.classList.add('hidden'), 800);
    }, hold * 1000);
  }

  tutorial(html) {
    if (!html) { this.tutorialEl.classList.add('hidden'); return; }
    this.tutorialText.innerHTML = html;
    this.tutorialEl.classList.remove('hidden');
  }
  tutorialOpen() { return !this.tutorialEl.classList.contains('hidden'); }

  damageFlash() {
    clearTimeout(this._vinTimer);
    this.vignette.style.opacity = '1';
    this._vinTimer = setTimeout(() => { this.vignette.style.opacity = '0'; }, 180);
  }

  fade(toBlack, durMs = 600) {
    this.fader.style.transition = `opacity ${durMs}ms ease`;
    this.fader.style.opacity = toBlack ? '1' : '0';
    return new Promise((res) => setTimeout(res, durMs + 30));
  }

  // ---- small enemy hp bars, projected each frame ----
  enemyBar(id, x, y, frac, visible) {
    let d = this._ebars.get(id);
    if (!visible) {
      if (d) d.style.display = 'none';
      return;
    }
    if (!d) {
      d = document.createElement('div');
      d.className = 'ebar';
      d.innerHTML = '<div class="efill"></div>';
      this.enemyBarsEl.appendChild(d);
      this._ebars.set(id, d);
    }
    d.style.display = 'block';
    d.style.left = x + 'px';
    d.style.top = y + 'px';
    d.firstChild.style.transform = `scaleX(${Math.max(0, frac)})`;
  }
  removeEnemyBar(id) {
    const d = this._ebars.get(id);
    if (d) { d.remove(); this._ebars.delete(id); }
  }
  clearEnemyBars() {
    this._ebars.forEach((d) => d.remove());
    this._ebars.clear();
  }

  setLockDot(x, y, visible) {
    this.lockdot.classList.toggle('hidden', !visible);
    if (visible) {
      this.lockdot.style.left = x + 'px';
      this.lockdot.style.top = y + 'px';
    }
  }

  showPaused(v) { this.pausedEl.classList.toggle('hidden', !v); }

  showEnd(stats) {
    this.endStats.innerHTML = stats;
    this.endScreen.classList.remove('hidden');
    requestAnimationFrame(() => this.endScreen.classList.add('dim'));
  }
}

export const ui = new UI();
