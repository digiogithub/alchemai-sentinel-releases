// Everything on the page works without this file, except the demo and the copy buttons.
const root = document.documentElement, $$ = (s, e = document) => [...e.querySelectorAll(s)];
root.classList.add("js");

const once = (els, margin) => {
  const io = new IntersectionObserver((es) => es.forEach((e) => {
    if (e.isIntersecting || e.boundingClientRect.top < 0) { e.target.classList.add("on"); io.unobserve(e.target); }
  }), { rootMargin: margin });
  els.forEach((e) => io.observe(e));
};
once($$(".reveal"), "0px 0px -8% 0px");

// The tagline lights up word by word, in reading order, once its line is well in view.
const words = $$("#tagline span");
if (words.length) {
  const io = new IntersectionObserver((es) => {
    if (!es.some((e) => e.isIntersecting || e.boundingClientRect.top < 0)) return;
    io.disconnect();
    words.forEach((w, i) => setTimeout(() => w.classList.add("on"), i * 110));
  }, { rootMargin: "0px 0px -35% 0px" });
  io.observe(words[0]);
}

const demo = document.getElementById("demo");
if (demo) $$("[data-to]", demo).forEach((b) => b.addEventListener("click", () => {
  demo.dataset.state = b.dataset.to;
  $$(".act button", demo).find((x) => x.offsetParent)?.focus({ preventScroll: true });
}));

$$("[data-copy]").forEach((b) => {
  const label = b.textContent;
  b.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText(b.previousElementSibling.textContent); b.textContent = b.dataset.done; }
    catch { b.textContent = b.dataset.fail; }
    setTimeout(() => { b.textContent = label; }, 2000);
  });
});

// Turns "heading, command, heading, command" into tabs.
$$(".tabs").forEach((box) => {
  const list = document.createElement("div"); list.setAttribute("role", "tablist");
  const panels = $$(".cmd", box);
  const tabs = $$("h4", box).map((h, i) => {
    const t = document.createElement("button");
    Object.assign(t, { type: "button", textContent: h.textContent, id: "tab" + i });
    t.setAttribute("role", "tab"); t.setAttribute("aria-controls", "panel" + i);
    Object.assign(panels[i], { id: "panel" + i }); panels[i].setAttribute("role", "tabpanel"); panels[i].setAttribute("aria-labelledby", t.id);
    h.remove(); list.append(t); return t;
  });
  const pick = (n) => tabs.forEach((t, i) => { t.setAttribute("aria-selected", i === n); t.tabIndex = i === n ? 0 : -1; panels[i].hidden = i !== n; });
  tabs.forEach((t, i) => {
    t.addEventListener("click", () => pick(i));
    t.addEventListener("keydown", (e) => {
      const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (!d) return;
      const n = (i + d + tabs.length) % tabs.length; pick(n); tabs[n].focus();
    });
  });
  box.prepend(list); pick(0);
});

const nav = document.getElementById("nav");
if (nav) {
  const button = nav.querySelector(".toggle");
  const set = (open) => { nav.classList.toggle("open", open); button.setAttribute("aria-expanded", open); };
  button.addEventListener("click", () => set(!nav.classList.contains("open")));
  $$(".links a", nav).forEach((a) => a.addEventListener("click", () => set(false)));
  addEventListener("keydown", (e) => { if (e.key === "Escape" && nav.classList.contains("open")) { set(false); button.focus(); } });
  const links = $$('.links a[href^="#"]', nav);
  const io = new IntersectionObserver((es) => es.forEach((e) => {
    const a = links.find((l) => l.hash === "#" + e.target.id);
    if (e.isIntersecting) a.setAttribute("aria-current", "true"); else a.removeAttribute("aria-current");
  }), { rootMargin: "-45% 0px -50% 0px" });
  links.forEach((l) => io.observe(document.querySelector(l.hash)));
}
