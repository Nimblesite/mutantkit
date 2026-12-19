"use strict";

const one = selector => document.querySelector(selector);
const all = selector => [...document.querySelectorAll(selector)];
const root = document.documentElement;
const theme = one("#theme");

const modes = all(".modes button");
const symbol = one("#symbol");
const description = symbol.alt;
modes.forEach((button, index) => {
  button.onclick = () => {
    modes.forEach(option => option.setAttribute("aria-pressed", option === button));
    one(".lockup span").setAttribute("aria-hidden", index === 0);
    symbol.alt = index === 0 ? description : "";
  };
});

let timer;
async function copy(value, success) {
  const notice = one("#notice");
  try {
    await navigator.clipboard.writeText(value);
    notice.textContent = success;
  } catch {
    notice.textContent = "Copy manually — " + value;
  }
  clearTimeout(timer);
  timer = setTimeout(() => notice.textContent = "", 3500);
}
one("#copy").onclick = () => copy('<link rel="stylesheet" href="mutantkit.css">', "Stylesheet link copied");

function swatch(token) {
  const button = document.createElement("button");
  const code = document.createElement("code");
  button.innerHTML = '<span class="chip"></span><span class="split"><b></b></span>';
  button.querySelector(".chip").style.background = "var(--mk-" + token + ")";
  button.querySelector("b").textContent = token.charAt(0).toUpperCase() + token.slice(1);
  code.className = "mk-mono";
  code.dataset.token = token;
  button.querySelector(".split").append(code);
  button.title = "Copy --mk-" + token;
  button.onclick = () => copy(code.textContent, code.textContent + " copied");
  return button;
}

function setTheme(dark) {
  root.dataset.theme = dark ? "dark" : "light";
  theme.setAttribute("aria-label", dark ? "Use light theme" : "Use dark theme");
  theme.querySelector("span").textContent = dark ? "Light" : "Dark";
  theme.querySelector("path").setAttribute("d", dark ?
    "M12 1v3m0 16v3M1 12h3m16 0h3M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0" :
    "M20.8 14A9 9 0 0 1 10 3.2 9 9 0 1 0 20.8 14Z");
  const style = getComputedStyle(root);
  for (const code of all("code[data-token]")) {
    code.textContent = style.getPropertyValue("--mk-" + code.dataset.token).trim().toUpperCase();
  }
}
theme.onclick = () => setTheme(root.dataset.theme !== "dark");
one("#palette").append(...["ink", "cobalt", "paper"].map(swatch));
one("#tokens").append(...["canvas", "surface", "text", "action", "positive", "negative", "warning", "error"].map(swatch));
setTheme(matchMedia("(prefers-color-scheme: dark)").matches);

for (const step of [1, 2, 3, 4, 6, 8, 12, 16]) {
  const item = document.createElement("span");
  item.style.setProperty("--size", "var(--mk-" + step + ")");
  item.textContent = getComputedStyle(root).getPropertyValue("--mk-" + step);
  item.title = "--mk-" + step;
  one("#spacing").append(item);
}

const target = one("#target");
target.oninput = () => {
  target.setAttribute("aria-invalid", !target.validity.valid);
  const score = one(".mk-meter").value;
  const verdict = target.valueAsNumber > score ? "Below threshold" : "Threshold met";
  one("#hint").textContent = target.validity.valid ?
    verdict + " at the sample score of " + score + "%." : "Enter a percentage from 0 to 100.";
};
target.oninput();

const filter = one("#filter");
const rows = all("tbody tr");
for (const badge of all("tbody .mk-badge")) {
  one("#verdicts").append(badge.cloneNode(true));
  filter.add(new Option(badge.textContent, badge.dataset.status));
}
for (const cell of all("tbody td[data-repeat]")) {
  cell.append(one(`#verdicts [data-status="${cell.dataset.repeat}"]`).cloneNode(true));
}
filter.onchange = event => {
  for (const row of rows) {
    row.hidden = filter.value !== "" && row.querySelector(".mk-badge").dataset.status !== filter.value;
  }
  if (event && matchMedia("(prefers-reduced-motion: no-preference)").matches) {
    one("tbody").animate([{ opacity: .65, translate: "0 3px" }, { opacity: 1, translate: "0" }], 140);
  }
  one("#count").textContent = rows.filter(row => !row.hidden).length + " of " + rows.length + " mutants";
};
filter.onchange();

const links = all("nav a");
function updateLocation() {
  const current = links.findLast(link => one(link.hash).getBoundingClientRect().top <= 130);
  for (const link of links) {
    if (link === (current || links[0])) link.setAttribute("aria-current", "location");
    else link.removeAttribute("aria-current");
  }
}
addEventListener("scroll", updateLocation, { passive: true });
updateLocation();

if (location.protocol === "file:") {
  for (const link of all("a[download]")) {
    link.removeAttribute("download");
    link.target = "_blank";
    link.rel = "noopener";
    link.textContent = link.textContent.replace("Download", "Open");
  }
}
