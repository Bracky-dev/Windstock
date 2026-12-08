/* Shared header and footer. EDIT the menus here; every page picks them up. */
const DISCORD = "https://discord.gg/KbUsvQysM9";
const SITE = {
  name: "Project Windstock",
  nav: [
    { label: "Game", items: [["Downloads", "/downloads"], ["Status", "/status"], ["Map", "/map"]] },
    { label: "Community", items: [["Events", "/events"], ["Leaderboard", "/leaderboard"], ["Join", "/invite"]] },
    { label: "FAQ", href: "/#faq" },
  ],
  account: ["Sign in", "/account"],
  cta: ["Get the game", "/downloads"],
  footer: [
    ["Play", [["Downloads", "/downloads"], ["Status", "/status"], ["Map", "/map"]]],
    ["Community", [["Events", "/events"], ["Leaderboard", "/leaderboard"], ["Join", "/invite"]]],
    ["Help", [["FAQ", "/#faq"], ["Terms", "/terms"], ["Privacy", "/privacy"]]],
  ],
};

const a = ([t, h]) => `<a href="${h}">${t}</a>`;
const logo = `<a class="logo" href="/"><img class="mark" src="/assets/windstock-cone.png" alt="">${SITE.name}</a>`;

document.getElementById("site-header").innerHTML = `
  <div class="bar">
    ${logo}
    <button class="burger" aria-label="Menu" aria-expanded="false">☰</button>
    <nav>${SITE.nav.map(n => n.items
      ? `<div class="drop"><button>${n.label}</button><div class="menu">${n.items.map(a).join("")}</div></div>`
      : a([n.label, n.href])).join("")}
    </nav>
    <div class="actions">
      <a class="icon" href="${SITE.account[1]}" title="${SITE.account[0]}">☺</a>
      <a class="btn primary" href="${SITE.cta[1]}">↗ ${SITE.cta[0]}</a>
    </div>
  </div>`;

document.getElementById("site-footer").innerHTML = `
  <div class="wrap cols">
    ${logo}
    ${SITE.footer.map(([h, l]) => `<div><h4>${h}</h4>${l.map(a).join("")}</div>`).join("")}
  </div>
  <div class="wrap legal"><span>Fan project · Not affiliated with Niantic or Nintendo.</span></div>`;

const header = document.getElementById("site-header");
const burger = header.querySelector(".burger");
burger.onclick = () => burger.setAttribute("aria-expanded", header.classList.toggle("open"));
/* Only one dropdown open at a time: .show is the single source of truth. */
const drops = [...header.querySelectorAll(".drop")];
const openDrop = d => drops.forEach(x => x.classList.toggle("show", x === d));
const hovers = matchMedia("(hover: hover) and (min-width: 881px)");
drops.forEach(d => {
  d.onmouseenter = () => hovers.matches && openDrop(d);
  d.onmouseleave = () => hovers.matches && openDrop(null);
  d.querySelector("button").onclick = () => openDrop(!hovers.matches && d.classList.contains("show") ? null : d);
  d.addEventListener("focusout", e => { if (e.relatedTarget && !d.contains(e.relatedTarget)) d.classList.remove("show"); });
});
addEventListener("click", e => { if (!e.target.closest(".drop")) openDrop(null); });
addEventListener("keydown", e => { if (e.key === "Escape") openDrop(null); });

/* Hide the bar scrolling down, show it scrolling up. */
let last = 0;
addEventListener("scroll", () => {
  header.classList.toggle("hidden", scrollY > last && scrollY > 200 && !header.classList.contains("open"));
  last = scrollY;
}, { passive: true });

/* Logo strip: duplicate once so the loop is seamless. */
document.querySelectorAll(".marquee .track").forEach(t => { t.innerHTML += t.innerHTML; });

const title = new URLSearchParams(location.search).get("title");
const h = document.getElementById("page-title");
if (h && title) { h.textContent = title; document.title = title + " · " + SITE.name; }

/* "Ready when you are" heading: flick through trainer names, then type "Trainer." back in (from the old site). */
const nameCycle = document.querySelector(".name-cycle");
if (nameCycle && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
  const finalName = nameCycle.textContent;
  /* EDIT: top ten all-time leaderboard trainers on the old site, shuffled each visit. */
  const names = ["Ou71and3r", "Be20101982", "Vladcik", "tesdd", "Bracky", "Meviox", "toro", "Kenor331", "pokedogo", "Miantonio1"];
  for (let i = names.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [names[i], names[j]] = [names[j], names[i]];
  }
  const typeFinal = n => {
    if (n === 0) nameCycle.textContent = "";
    const letter = document.createElement("span");
    letter.className = "name-letter";
    letter.textContent = finalName.charAt(n);
    nameCycle.appendChild(letter);
    const width = letter.getBoundingClientRect().width;
    letter.style.width = "0px";
    void letter.offsetWidth;
    letter.style.width = width + "px";
    letter.classList.add("is-in");
    setTimeout(() => { letter.style.width = ""; }, 1100);
    if (n + 1 < finalName.length) setTimeout(() => typeFinal(n + 1), 150 + n * 55);
  };
  const flick = step => {
    if (step >= names.length * 2) {
      nameCycle.textContent = "\u00a0";
      setTimeout(() => typeFinal(0), 380);
      return;
    }
    nameCycle.textContent = names[step % names.length] + ".";
    setTimeout(() => flick(step + 1), 110);
  };
  const seen = new IntersectionObserver(entries => {
    if (!entries.some(e => e.isIntersecting)) return;
    seen.disconnect();
    setTimeout(() => flick(0), 700);
  }, { threshold: 0.6 });
  seen.observe(nameCycle);
}
