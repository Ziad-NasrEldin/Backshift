(() => {
  const L = window.LAYOUTS, root = document.documentElement;
  const $ = (s, el = document) => el.querySelector(s), $$ = (s, el = document) => [...el.querySelectorAll(s)];
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));

  // Which key makes each character on the English layout.
  const keyFor = {};
  for (const [code, [plain, shifted]] of Object.entries(L.en.keys)) {
    keyFor[plain] ??= [code, 0];
    keyFor[shifted] ??= [code, 1];
  }
  const slip = (text, id) => [...text].map((c) => {
    const k = keyFor[c === "’" ? "'" : c];
    return k ? L[id].keys[k[0]][k[1]] : c;
  }).join("");

  const languages = [["ar", "Arabic"], ["ru", "Russian"], ["he", "Hebrew"], ["el", "Greek"], ["uk", "Ukrainian"]];
  const spoken = navigator.languages?.map((l) => l.slice(0, 2)).find((l) => languages.some(([id]) => id === l));
  let other = spoken ?? "ar";

  /* The page, typed in the wrong layout ---------------------------------- */
  const words = [];
  for (const el of $$("[data-slip]")) {
    el.setAttribute("aria-label", el.textContent.replace(/\s+/g, " ").trim());
    if (el.matches("p, h1")) el.setAttribute("role", el.matches("h1") ? "heading" : "paragraph");
    if (el.matches("h1")) el.setAttribute("aria-level", "1");
    for (const node of [...(el.children.length ? $$(".line", el).flatMap((l) => [...l.childNodes]) : el.childNodes)]) {
      const parts = node.textContent.split(/(\s+)/).map((part) => {
        if (!part.trim()) return part;
        const w = document.createElement("span");
        w.className = "w";
        w.ariaHidden = "true";
        const inner = document.createElement("span");
        inner.textContent = part;
        w.append(inner);
        words.push({ w, inner, right: part });
        return w;
      });
      node.replaceWith(...parts);
    }
  }

  let fixed = false, busy = 0;
  const hero = $(".hero"), keys = $(".bigkeys"), bigs = $$(".bigkey");
  const show = (item) => { item.inner.textContent = fixed ? item.right : slip(item.right.toLowerCase(), other); };

  function flip(to, animate = !calm) {
    if (fixed === to) return;
    fixed = to;
    const run = ++busy;
    const h = hero.getBoundingClientRect(), k = bigs[1].getBoundingClientRect();
    const x = k.left + k.width / 2 - h.left, y = k.top + k.height / 2 - h.top;
    hero.style.setProperty("--x", x / h.width * 100 + "%");
    hero.style.setProperty("--y", y / h.height * 100 + "%");
    root.classList.toggle("fixed", to);
    $("meta[name=theme-color]").content = to ? "#1f3df5" : "#de2c1a";
    const far = Math.hypot(h.width, h.height);
    for (const item of words) {
      const r = item.w.getBoundingClientRect();
      const near = Math.hypot(r.left + r.width / 2 - h.left - x, r.top + r.height / 2 - h.top - y) / far;
      if (!animate) { show(item); continue; }
      setTimeout(() => {
        if (run !== busy) return;
        show(item);
        item.w.classList.remove("turn");
        void item.w.offsetWidth;
        item.w.classList.add("turn");
      }, 120 + near * 620);
    }
  }

  async function press(i) {
    bigs[i].classList.add("down");
    await wait(110);
    bigs[i].classList.remove("down");
  }
  async function demo() {
    if (fixed || touched) return;
    await press(0);
    await wait(90);
    if (touched) return;
    press(1);
    flip(true);
  }
  let touched = false;
  if (!calm) {
    words.forEach(show);
    setTimeout(demo, 5200);
    addEventListener("scroll", () => { if (scrollY > innerHeight * .12) { touched = true; flip(true); } }, { passive: true });
  } else {
    fixed = true;
    root.classList.add("fixed");
  }
  keys.addEventListener("click", async () => {
    touched = true;
    const to = !fixed;
    await press(0);
    await wait(60);
    press(1);
    flip(to);
  });

  /* The keyboard --------------------------------------------------------- */
  const rows = [
    ["Backquote", ..."1234567890".split("").map((d) => "Digit" + d), "Minus", "Equal", ["Backspace", "delete", 1.5]],
    [["Tab", "tab", 1.5], ..."QWERTYUIOP".split("").map((c) => "Key" + c), "BracketLeft", "BracketRight", "Backslash"],
    [["CapsLock", "caps lock", 1.8], ..."ASDFGHJKL".split("").map((c) => "Key" + c), "Semicolon", "Quote", ["Enter", "return", 1.8]],
    [["ShiftLeft", "shift", 2.35], ..."ZXCVBNM".split("").map((c) => "Key" + c), "Comma", "Period", "Slash", ["ShiftRight", "shift", 2.35]],
    [["Space", "space", 1]],
  ];
  const board = $(".board"), caps = {};
  rows.forEach((row, r) => {
    const line = document.createElement("div");
    line.className = "row" + (r === 0 ? " num" : "");
    row.forEach((k, c) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "key";
      b.tabIndex = -1;
      const code = Array.isArray(k) ? k[0] : k;
      if (Array.isArray(k)) {
        b.style.flexGrow = k[2];
        const shift = code.startsWith("Shift");
        b.className += " word" + (shift ? " mod" : "") + (code === "ShiftRight" ? " r" : "") + (code === "Space" ? " space" : "");
        b.innerHTML = (shift ? '<svg aria-hidden="true"><use href="#shift"/></svg>' : "") + `<em>${k[1]}</em>`;
      } else {
        b.innerHTML = '<span class="was"></span><span class="now"></span>';
        b.style.setProperty("--d", (Math.abs(c - 6) + r) * 24);
      }
      b.dataset.code = code;
      caps[code] = b;
      line.append(b);
    });
    board.append(line);
  });
  function letterKeys() {
    for (const [code, [plain]] of Object.entries(L.en.keys)) {
      if (!caps[code]) continue;
      const was = L[other].keys[code][0];
      $(".was", caps[code]).textContent = was;
      $(".now", caps[code]).textContent = plain.toUpperCase() === was ? "" : plain.toUpperCase();
    }
  }

  const typed = $(".typed"), typedText = $(".typed-text");
  // Each stroke is a key and a shift state, exactly as the app remembers them.
  let strokes = [], ok = false, fresh = true;
  const strokesOf = (text) => [...text].map((c) => (c === " " ? ["Space", 0] : keyFor[c])).filter(Boolean);
  const read = (id) => strokes.map(([code, s]) => (code === "Space" ? " " : L[id].keys[code][s])).join("");
  function draw() {
    typedText.textContent = read(ok ? "en" : other) || "";
    typed.dataset.script = ok ? "en" : other;
    typed.classList.toggle("ok", ok);
    board.classList.toggle("ok", ok);
    const limit = typed.clientWidth * .97;
    typed.style.fontSize = "";
    const size = parseFloat(getComputedStyle(typed).fontSize), wide = typedText.scrollWidth + size * .3;
    if (wide > limit) typed.style.fontSize = Math.max(18, size * limit / wide) + "px";
  }
  function type(code, shifted) {
    if (fresh) { strokes = []; ok = false; fresh = false; }
    if (code === "Backspace") strokes.pop();
    else if (code === "Space" || L.en.keys[code]) { if (strokes.length < 60) strokes.push([code, shifted ? 1 : 0]); }
    else return false;
    draw();
    return true;
  }
  function fixTyped() {
    if (!strokes.length) return;
    ok = !ok;
    draw();
    if (!calm) typedText.animate([{ transform: "translateY(.25em) scaleY(.4)", filter: "blur(6px)" }, { transform: "none", filter: "none" }], { duration: 420, easing: "cubic-bezier(.16,1,.3,1)" });
  }

  const picker = $(".picker");
  languages.forEach(([id, name]) => {
    const b = document.createElement("button");
    b.type = "button";
    b.setAttribute("role", "radio");
    b.textContent = name;
    b.addEventListener("click", () => choose(id));
    b.addEventListener("keydown", (e) => {
      const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!step) return;
      e.preventDefault();
      const i = (languages.findIndex(([l]) => l === other) + step + languages.length) % languages.length;
      choose(languages[i][0]);
      picker.children[i].focus();
    });
    b.dataset.id = id;
    picker.append(b);
  });
  function choose(id) {
    other = id;
    for (const b of picker.children) {
      b.setAttribute("aria-checked", b.dataset.id === id);
      b.tabIndex = b.dataset.id === id ? 0 : -1;
    }
    ok = false;
    fresh = true; // the next key starts over
    letterKeys();
    draw();
    if (!fixed) words.forEach(show);
  }
  strokes = strokesOf("hello world");
  choose(other);
  document.fonts?.ready.then(draw);
  addEventListener("resize", draw);

  let boardVisible = false;
  new IntersectionObserver(([e]) => { boardVisible = e.isIntersecting; }, { rootMargin: "-35% 0px -15% 0px" }).observe($(".try"));

  /* Double-tapping Shift, by the app's own rules --------------------------- */
  let downAt = 0, tapAt = 0;
  const now = () => performance.now();
  function shiftDown() { if (tapAt && now() - tapAt > 350) tapAt = 0; downAt = now(); }
  function shiftUp() {
    if (!downAt || now() - downAt > 280) { downAt = tapAt = 0; return; }
    if (tapAt && downAt - tapAt <= 350) {
      tapAt = downAt = 0;
      touched = true;
      if (boardVisible) fixTyped(); else flip(!fixed);
    } else { tapAt = now(); downAt = 0; }
  }

  let nextBig = 0;
  addEventListener("keydown", (e) => {
    if (e.key === "Shift") {
      if (e.repeat) return;
      touched = true;
      nextBig = tapAt && now() - tapAt <= 350 ? 1 : 0;
      bigs[nextBig].classList.add("down");
      caps[e.code]?.classList.add("down");
      shiftDown();
      return;
    }
    downAt = tapAt = 0;
    if (!boardVisible || e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.target.closest("a, button") && (e.code === "Space" || e.code === "Enter")) return;
    caps[e.code]?.classList.add("down");
    if (type(e.code, e.shiftKey)) e.preventDefault();
  });
  addEventListener("keyup", (e) => {
    caps[e.code]?.classList.remove("down");
    if (e.key === "Shift") { bigs.forEach((b) => b.classList.remove("down")); shiftUp(); }
  });
  addEventListener("blur", () => $$(".down").forEach((b) => b.classList.remove("down")));

  board.addEventListener("pointerdown", (e) => {
    const b = e.target.closest(".key");
    if (!b) return;
    e.preventDefault();
    b.classList.add("down");
    const up = () => { b.classList.remove("down"); removeEventListener("pointerup", up); removeEventListener("pointercancel", up); if (b.dataset.code.startsWith("Shift")) shiftUp(); };
    addEventListener("pointerup", up);
    addEventListener("pointercancel", up);
    if (b.dataset.code.startsWith("Shift")) shiftDown();
    else { downAt = tapAt = 0; type(b.dataset.code, e.shiftKey); }
  });

  /* Scrolling -------------------------------------------------------------- */
  if (!calm) {
    root.classList.add("ready");
    const seen = new IntersectionObserver((entries) => {
      for (const e of entries) if (e.isIntersecting) { e.target.classList.add("seen"); seen.unobserve(e.target); }
    }, { threshold: .45 });
    $$(".proofs li").forEach((li) => seen.observe(li));

    // The two arrows slide into register as the last section arrives.
    const mark = $(".register");
    const line = () => {
      const r = mark.getBoundingClientRect();
      const t = Math.min(1, Math.max(0, (innerHeight - r.top) / (innerHeight * .75)));
      mark.style.setProperty("--off", (1 - t) * 1.1 + .28);
    };
    addEventListener("scroll", line, { passive: true });
    line();
  }
})();
