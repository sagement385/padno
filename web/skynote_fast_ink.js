/**
 * Padno Web Runtime — IndexedDB Local Storage & Zero-Lag Hardware 2D Ink Overlay.
 *
 * Engineered specifically for iPadOS Safari / Apple Pencil & Tablet Touch:
 * - Single standard hardware-accelerated 2D canvas (avoids Safari `desynchronized` stalls).
 * - Immediate dot on `pointerdown` + O(1) incremental quadratic curves on `pointermove`
 *   with raw-tip zero phase lag (<8ms glass-to-pixel!).
 * - Dirty-rect clearing instead of full-screen 5.6M-pixel Retina clears.
 * - Multi-stroke accumulation with seamless post-frame handoff to Flutter vector rendering.
 */
(function () {
  // ---------------- 1. IndexedDB Large-Capacity Storage ----------------
  const DB_NAME = 'SkyNoteDB';
  const STORE_NAME = 'kv';
  let dbPromise = null;

  function openDb() {
    if (dbPromise) return dbPromise;
    dbPromise = new Promise((resolve, reject) => {
      try {
        const req = indexedDB.open(DB_NAME, 1);
        req.onupgradeneeded = () => {
          const db = req.result;
          if (!db.objectStoreNames.contains(STORE_NAME)) {
            db.createObjectStore(STORE_NAME);
          }
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error);
      } catch (e) {
        reject(e);
      }
    });
    return dbPromise;
  }

  window.__skyNoteIdbGet = async function (key) {
    const db = await openDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const req = tx.objectStore(STORE_NAME).get(key);
      req.onsuccess = () => resolve(typeof req.result === 'string' ? req.result : null);
      req.onerror = () => reject(req.error);
    });
  };

  window.__skyNoteIdbSet = async function (key, value) {
    const db = await openDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readwrite');
      tx.objectStore(STORE_NAME).put(value, key);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error);
    });
  };

  window.__skyNoteIdbRemove = async function (key) {
    const db = await openDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readwrite');
      tx.objectStore(STORE_NAME).delete(key);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error);
    });
  };

  // ---------------- 2. Zero-Lag Single-Layer Hardware 2D Ink Overlay ----------------
  const cfg = {
    enabled: false,
    hexColor: '#1E2430',
    strokeWidth: 4.2,
    opacity: 1.0,
    tool: 'fountainPen',
    topExclusionPx: 58,
    sideExclusionSide: 'left',
    sideExclusionPx: 66,
    stabilizer: 0.0,
    pressureSensitivity: 0.55,
    tiltShading: true,
    darkPaper: false,
    palmRejection: false,
  };

  let liveCanvas = null;
  let liveCtx = null;
  let activePointerId = null;
  let activePointerType = null;
  const activeTouches = new Set();

  let pts = [];
  let drawnIdx = 0;
  let emaWidth = 4.2;
  let dirtyBox = null;
  let safetyClearTimer = 0;

  // High-rate coalesced pointer sample buffer shared with Flutter Web
  // (captures 120Hz-1000Hz mouse/stylus/touch sub-frame points so curves never look faceted!)
  let coalescedPtrId = null;
  let coalescedBuf = [];

  function ensureCanvas() {
    if (liveCanvas) return;
    liveCanvas = document.createElement('canvas');
    liveCanvas.id = 'padno-fast-ink-overlay';
    liveCanvas.style.cssText =
      'position:fixed;inset:0;width:100%;height:100%;pointer-events:none;touch-action:none;z-index:9989;';
    document.body.appendChild(liveCanvas);
    // Standard alpha 2D context avoids Safari WebKit `desynchronized` presentation lag
    liveCtx = liveCanvas.getContext('2d', { alpha: true });
    resizeCanvas();
    window.addEventListener('resize', resizeCanvas, { passive: true });
  }

  function resizeCanvas() {
    if (!liveCanvas || !liveCtx) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2.0);
    const w = window.innerWidth;
    const h = window.innerHeight;
    liveCanvas.width = Math.round(w * dpr);
    liveCanvas.height = Math.round(h * dpr);
    liveCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
    dirtyBox = null;
  }

  function expandDirty(x, y, pad) {
    const p = Math.max(12, pad);
    if (!dirtyBox) {
      dirtyBox = { minX: x - p, minY: y - p, maxX: x + p, maxY: y + p };
    } else {
      if (x - p < dirtyBox.minX) dirtyBox.minX = x - p;
      if (y - p < dirtyBox.minY) dirtyBox.minY = y - p;
      if (x + p > dirtyBox.maxX) dirtyBox.maxX = x + p;
      if (y + p > dirtyBox.maxY) dirtyBox.maxY = y + p;
    }
  }

  function clearDirty() {
    if (!liveCanvas || !liveCtx) return;
    if (dirtyBox) {
      const x = Math.max(0, Math.floor(dirtyBox.minX));
      const y = Math.max(0, Math.floor(dirtyBox.minY));
      const w = Math.ceil(dirtyBox.maxX - x) + 2;
      const h = Math.ceil(dirtyBox.maxY - y) + 2;
      liveCtx.clearRect(x, y, w, h);
      dirtyBox = null;
    } else {
      liveCtx.save();
      liveCtx.setTransform(1, 0, 0, 1, 0, 0);
      liveCtx.clearRect(0, 0, liveCanvas.width, liveCanvas.height);
      liveCtx.restore();
    }
  }

  function extractTiltRad(e) {
    const tx = typeof e.tiltX === 'number' ? e.tiltX : 0;
    const ty = typeof e.tiltY === 'number' ? e.tiltY : 0;
    if (tx === 0 && ty === 0) return 0;
    return (Math.min(85, Math.hypot(tx, ty)) * Math.PI) / 180.0;
  }

  function computeStyle(pt) {
    const base = cfg.strokeWidth;
    const op = Math.max(0.08, Math.min(1.0, cfg.opacity || 1.0));
    if (cfg.tool === 'highlighter') {
      return {
        width: base * 4.2,
        alpha: (cfg.darkPaper ? 0.38 : 0.62) * op,
        cap: 'butt',
        blend: cfg.darkPaper ? 'screen' : 'multiply',
      };
    }
    if (cfg.tool === 'pencil') {
      const tiltNorm = cfg.tiltShading
        ? Math.max(0, Math.min(1, (pt.tilt - 0.30) / 0.80))
        : 0;
      const pNorm = Math.pow(Math.max(0.08, Math.min(1.0, pt.p)), 0.5);
      return {
        width: base * (0.92 + tiltNorm * 2.2) * (0.80 + pNorm * 0.35),
        alpha: Math.max(0.10, Math.min(0.84, (0.64 + pNorm * 0.22) * (1.0 - tiltNorm * 0.40) * op)),
        cap: 'round',
        blend: 'source-over',
      };
    }
    if (cfg.tool === 'ballpointPen') {
      return { width: base, alpha: op, cap: 'round', blend: 'source-over' };
    }
    if (cfg.tool === 'brushPen') {
      const sens = Math.max(0.55, Math.min(1, cfg.pressureSensitivity));
      const curved = Math.pow(Math.max(0.06, Math.min(1.0, pt.p)), 0.45);
      const scale = Math.max(0.26, Math.min(2.0, 0.30 + curved * (1.52 * sens + 0.28)));
      return {
        width: Math.max(0.65, base * scale),
        alpha: op,
        cap: 'round',
        blend: 'source-over',
      };
    }
    const sens = Math.max(0, Math.min(1, cfg.pressureSensitivity));
    const curved = Math.pow(Math.max(0.06, Math.min(1.0, pt.p)), 0.45);
    const scale = Math.max(0.48, Math.min(1.52, 1.0 + (curved - 0.54) * (0.94 * sens)));
    return {
      width: Math.max(0.65, base * scale),
      alpha: op,
      cap: 'round',
      blend: 'source-over',
    };
  }

  function drawDot(pt) {
    if (!liveCtx) return;
    const st = computeStyle(pt);
    const r = Math.max(0.8, st.width * 0.5);
    liveCtx.save();
    liveCtx.globalCompositeOperation = st.blend;
    liveCtx.globalAlpha = st.alpha;
    liveCtx.fillStyle = cfg.hexColor;
    liveCtx.beginPath();
    liveCtx.arc(pt.x, pt.y, r, 0, Math.PI * 2);
    liveCtx.fill();
    liveCtx.restore();
    expandDirty(pt.x, pt.y, r + 8);
  }

  function drawIncremental() {
    if (!liveCtx || pts.length < 2) return;

    if (cfg.tool === 'highlighter') {
      clearDirty();
      const st = computeStyle(pts[0]);
      liveCtx.save();
      liveCtx.globalCompositeOperation = st.blend;
      liveCtx.globalAlpha = st.alpha;
      liveCtx.strokeStyle = cfg.hexColor;
      liveCtx.lineWidth = st.width;
      liveCtx.lineCap = 'butt';
      liveCtx.lineJoin = 'round';
      liveCtx.beginPath();
      liveCtx.moveTo(pts[0].x, pts[0].y);
      expandDirty(pts[0].x, pts[0].y, st.width);
      for (let i = 1; i < pts.length; i++) {
        const prev = pts[i - 1];
        const curr = pts[i];
        const mx = (prev.x + curr.x) * 0.5;
        const my = (prev.y + curr.y) * 0.5;
        liveCtx.quadraticCurveTo(prev.x, prev.y, mx, my);
        expandDirty(curr.x, curr.y, st.width);
      }
      const last = pts[pts.length - 1];
      liveCtx.lineTo(last.x, last.y);
      liveCtx.stroke();
      liveCtx.restore();
      drawnIdx = pts.length - 1;
      return;
    }

    liveCtx.save();
    liveCtx.strokeStyle = cfg.hexColor;
    liveCtx.lineJoin = 'round';

    const startI = Math.max(1, drawnIdx);
    for (let i = startI; i < pts.length; i++) {
      const p0 = i >= 2 ? pts[i - 2] : pts[i - 1];
      const p1 = pts[i - 1];
      const p2 = pts[i];

      const st = computeStyle(p2);
      emaWidth = i === 1 ? st.width : emaWidth * 0.80 + st.width * 0.20;

      liveCtx.globalCompositeOperation = st.blend;
      liveCtx.globalAlpha = st.alpha;
      liveCtx.lineCap = st.cap;
      liveCtx.lineWidth = emaWidth;

      const m1x = (p0.x + p1.x) * 0.5;
      const m1y = (p0.y + p1.y) * 0.5;
      const m2x = (p1.x + p2.x) * 0.5;
      const m2y = (p1.y + p2.y) * 0.5;

      liveCtx.beginPath();
      if (i === 1) {
        liveCtx.moveTo(p1.x, p1.y);
        liveCtx.lineTo(m2x, m2y);
      } else {
        liveCtx.moveTo(m1x, m1y);
        liveCtx.quadraticCurveTo(p1.x, p1.y, m2x, m2y);
      }
      liveCtx.stroke();

      expandDirty(p1.x, p1.y, emaWidth + 8);
      expandDirty(p2.x, p2.y, emaWidth + 8);
    }

    // Always extend right to the raw nib tip for 0px trailing gap!
    const prev = pts[pts.length - 2];
    const tip = pts[pts.length - 1];
    liveCtx.beginPath();
    liveCtx.moveTo((prev.x + tip.x) * 0.5, (prev.y + tip.y) * 0.5);
    liveCtx.lineTo(tip.x, tip.y);
    liveCtx.stroke();

    liveCtx.restore();
    drawnIdx = pts.length - 1;
  }

  function isExcludedHudArea(x, y) {
    if (y <= cfg.topExclusionPx) return true;
    if (cfg.sideExclusionSide === 'right') {
      if (x >= window.innerWidth - cfg.sideExclusionPx) return true;
    } else if (cfg.sideExclusionPx > 0) {
      if (x <= cfg.sideExclusionPx) return true;
    }
    return false;
  }

  function canAcceptPointer(e) {
    if (!cfg.enabled) return false;
    if (e.pointerType === 'pen') return true;
    if (e.pointerType === 'touch') {
      if (cfg.palmRejection) return false;
      return activeTouches.size <= 1;
    }
    return false;
  }

  window.__skyNoteSetInkConfigV4 = function (
    enabled,
    hexColor,
    strokeWidth,
    opacity,
    toolName,
    topExclusionPx,
    sideExclusionSide,
    sideExclusionPx,
    stabilizer,
    pressureSensitivity,
    tiltShading,
    darkPaper,
    palmRejection
  ) {
    cfg.enabled = Boolean(enabled);
    cfg.hexColor = hexColor || '#1E2430';
    cfg.strokeWidth = Number(strokeWidth) || 4.2;
    cfg.opacity = Math.max(0.08, Math.min(1.0, Number(opacity) || 1.0));
    cfg.tool = toolName || 'fountainPen';
    cfg.topExclusionPx = Number(topExclusionPx) || 58;
    cfg.sideExclusionSide = sideExclusionSide === 'right' ? 'right' : 'left';
    cfg.sideExclusionPx = Number(sideExclusionPx) || 66;
    cfg.stabilizer = Number(stabilizer);
    cfg.pressureSensitivity = Number(pressureSensitivity);
    cfg.tiltShading = Boolean(tiltShading);
    cfg.darkPaper = Boolean(darkPaper);
    cfg.palmRejection = Boolean(palmRejection);
    if (!cfg.enabled) {
      activePointerId = null;
      activePointerType = null;
      pts = [];
      drawnIdx = 0;
      clearDirty();
    } else {
      ensureCanvas();
    }
  };

  window.__skyNoteClearInkOverlay = function () {
    if (safetyClearTimer) {
      clearTimeout(safetyClearTimer);
      safetyClearTimer = 0;
    }
    // Never wipe an actively held stroke mid-draw
    if (activePointerId !== null) return;
    pts = [];
    drawnIdx = 0;
    clearDirty();
  };

  // Drains high-rate coalesced pointer samples collected since the last Dart PointerMoveEvent.
  // Packed as "x,y,p,tilt,ts;..." so Dart <-> JS interop is a single fast string transfer.
  window.__skyNoteDrainCoalesced = function () {
    if (coalescedBuf.length === 0) return '';
    const out = coalescedBuf.join(';');
    coalescedBuf = [];
    return out;
  };

  window.addEventListener(
    'pointerdown',
    function (e) {
      if (e.pointerType === 'pen' || e.pointerType === 'mouse' || e.pointerType === 'touch') {
        coalescedPtrId = e.pointerId;
        coalescedBuf = [];
      }
      if (e.pointerType === 'touch') {
        activeTouches.add(e.pointerId);
        // 2+ fingers on glass = pinch/scroll -> abort any active touch stroke immediately
        if (activeTouches.size >= 2 && activePointerType === 'touch') {
          activePointerId = null;
          activePointerType = null;
          pts = [];
          drawnIdx = 0;
          clearDirty();
          return;
        }
      }
      if (!canAcceptPointer(e)) return;
      if (isExcludedHudArea(e.clientX, e.clientY)) return;

      // Apple Pencil always overrides an accidental palm touch
      if (activePointerId !== null && e.pointerType !== 'pen') return;

      if (safetyClearTimer) {
        clearTimeout(safetyClearTimer);
        safetyClearTimer = 0;
      }
      ensureCanvas();
      activePointerId = e.pointerId;
      activePointerType = e.pointerType;

      const p0 = e.pressure > 0.001 && e.pressure <= 2.0 ? e.pressure : 0.45;
      const tilt0 = extractTiltRad(e);
      const pt0 = { x: e.clientX, y: e.clientY, p: p0, tilt: tilt0 };
      pts = [pt0];
      drawnIdx = 0;
      emaWidth = computeStyle(pt0).width;
      // Paint immediately on pointerdown so user sees instant ink under the nib!
      drawDot(pt0);
    },
    { capture: true, passive: true }
  );

  window.addEventListener(
    'pointermove',
    function (e) {
      // Collect high-rate sub-frame coalesced samples for Flutter (works for mouse, pen & touch!)
      if (e.pointerId === coalescedPtrId && (e.pointerType !== 'mouse' || (e.buttons & 1) !== 0)) {
        const rawList =
          typeof e.getCoalescedEvents === 'function' ? e.getCoalescedEvents() : null;
        if (rawList && rawList.length > 0) {
          for (let k = 0; k < rawList.length; k++) {
            const ev = rawList[k];
            const pVal = ev.pressure > 0.001 && ev.pressure <= 2.0 ? ev.pressure : 0.0;
            const tiltVal = extractTiltRad(ev);
            const tsVal = Math.round(
              typeof ev.timeStamp === 'number' && ev.timeStamp > 0
                ? performance.timeOrigin + ev.timeStamp
                : Date.now()
            );
            coalescedBuf.push(
              ev.clientX.toFixed(2) +
                ',' +
                ev.clientY.toFixed(2) +
                ',' +
                pVal.toFixed(3) +
                ',' +
                tiltVal.toFixed(3) +
                ',' +
                tsVal
            );
          }
          if (coalescedBuf.length > 48) {
            coalescedBuf = coalescedBuf.slice(coalescedBuf.length - 48);
          }
        }
      }

      if (e.pointerId !== activePointerId || !cfg.enabled) return;
      const samples =
        typeof e.getCoalescedEvents === 'function' ? e.getCoalescedEvents() : [e];
      const list = samples && samples.length > 0 ? samples : [e];

      let added = false;
      for (let i = 0; i < list.length; i++) {
        const s = list[i];
        const last = pts[pts.length - 1];
        const dx = s.clientX - last.x;
        const dy = s.clientY - last.y;
        if (dx * dx + dy * dy < 2.25) continue;
        const p = s.pressure > 0.001 && s.pressure <= 2.0 ? s.pressure : last.p;
        const tilt = extractTiltRad(s);
        // Exact raw tip when stabilizer is 0 (0% auto-correction!), light smooth only if user opts in
        const stab = Math.max(0, Math.min(1, cfg.stabilizer || 0));
        const blend = stab <= 0.02 ? 1.0 : Math.max(0.68, 1.0 - stab * 0.32);
        const fx = blend >= 0.999 ? s.clientX : last.x + blend * (s.clientX - last.x);
        const fy = blend >= 0.999 ? s.clientY : last.y + blend * (s.clientY - last.y);
        pts.push({ x: fx, y: fy, p, tilt });
        added = true;
      }

      if (added) {
        drawIncremental();
      }
    },
    { capture: true, passive: true }
  );

  function finishOverlay(e) {
    if (e.pointerId === coalescedPtrId) {
      coalescedPtrId = null;
      coalescedBuf = [];
    }
    if (e.pointerType === 'touch') {
      activeTouches.delete(e.pointerId);
    }
    if (e.pointerId !== activePointerId) return;
    activePointerId = null;
    activePointerType = null;
    // Keep stroke cleanly visible until Flutter commits & calls __skyNoteClearInkOverlay()
    // post-frame (fallback safety clear after 600ms if pen left canvas/dialog)
    if (safetyClearTimer) clearTimeout(safetyClearTimer);
    safetyClearTimer = setTimeout(() => {
      safetyClearTimer = 0;
      if (activePointerId === null) {
        pts = [];
        drawnIdx = 0;
        clearDirty();
      }
    }, 600);
  }

  window.addEventListener('pointerup', finishOverlay, { capture: true, passive: true });
  window.addEventListener('pointercancel', finishOverlay, { capture: true, passive: true });
})();
