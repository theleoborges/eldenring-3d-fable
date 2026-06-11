// Keyboard + mouse state. Pointer lock is managed by main.js.
export class Input {
  constructor() {
    this.keys = new Set();        // held key codes
    this.just = new Set();        // pressed this frame
    this.btn = [false, false, false];
    this.justBtn = new Set();
    this.dx = 0;
    this.dy = 0;
    this.enabled = true;
  }

  attach(canvas) {
    window.addEventListener('keydown', (e) => {
      if (e.code === 'Tab' || e.code === 'F5') return;
      if (!e.repeat) this.just.add(e.code);
      this.keys.add(e.code);
      if (['Space', 'KeyW', 'KeyA', 'KeyS', 'KeyD'].includes(e.code)) e.preventDefault();
    });
    window.addEventListener('keyup', (e) => this.keys.delete(e.code));
    window.addEventListener('blur', () => { this.keys.clear(); this.btn = [false, false, false]; });

    canvas.addEventListener('mousedown', (e) => {
      this.btn[e.button] = true;
      this.justBtn.add(e.button);
    });
    window.addEventListener('mouseup', (e) => { this.btn[e.button] = false; });
    window.addEventListener('contextmenu', (e) => e.preventDefault());

    window.addEventListener('mousemove', (e) => {
      if (document.pointerLockElement) {
        this.dx += e.movementX;
        this.dy += e.movementY;
      }
    });
  }

  held(code) { return this.enabled && this.keys.has(code); }
  pressed(code) { return this.enabled && this.just.has(code); }
  btnHeld(i) { return this.enabled && this.btn[i]; }
  btnPressed(i) { return this.enabled && this.justBtn.has(i); }

  // direction in input space: x = strafe right, y = forward
  moveVec() {
    let x = 0, y = 0;
    if (this.held('KeyW')) y += 1;
    if (this.held('KeyS')) y -= 1;
    if (this.held('KeyA')) x -= 1;
    if (this.held('KeyD')) x += 1;
    const l = Math.hypot(x, y);
    return l > 0 ? { x: x / l, y: y / l } : { x: 0, y: 0 };
  }

  endFrame() {
    this.just.clear();
    this.justBtn.clear();
    this.dx = 0;
    this.dy = 0;
  }
}
