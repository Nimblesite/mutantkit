"use strict";

const one = selector => document.querySelector(selector);
const all = selector => [...document.querySelectorAll(selector)];
const root = document.documentElement;
const theme = one("#theme");

function choices(selector, select) {
  const buttons = all(selector + " button");
  buttons.forEach((button, index) => {
    button.onclick = () => {
      buttons.forEach(option => option.setAttribute("aria-pressed", option === button));
      select(button, index);
    };
  });
  buttons[0].click();
}

choices(".modes", (_, index) => {
  one(".lockup span").hidden = index === 0;
  one("#symbol").alt = index === 0 ? one('.options [aria-pressed="true"]').dataset.alt : "";
});
choices(".options", (button, index) => {
  const image = button.querySelector("img");
  one("#name").textContent = button.textContent.trim();
  one("#symbol").src = image.src;
  one(".brand img").src = image.src;
  one("#symbol").alt = one(".lockup span").hidden ? button.dataset.alt : "";
  one("#description").textContent = button.dataset.copy;
  one("#index").textContent = "0" + (index + 1) + " / 0" + all(".options button").length;
  one("#download").href = image.src;
  if (location.protocol !== "file:") one("#download").download = "mutantkit-" + image.src.split("/").pop();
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
  const colour = getComputedStyle(root).getPropertyValue("--mk-" + token).trim().toUpperCase();
  button.innerHTML = '<span class="chip"></span><span class="split"><b></b><code class="mk-mono"></code></span>';
  button.querySelector(".chip").style.background = colour;
  button.querySelector("b").textContent = token.charAt(0).toUpperCase() + token.slice(1);
  button.querySelector("code").textContent = colour;
  button.title = "Copy --mk-" + token;
  button.onclick = () => copy(colour, colour + " copied");
  return button;
}

function setTheme(dark) {
  root.dataset.theme = dark ? "dark" : "light";
  theme.setAttribute("aria-label", dark ? "Use light theme" : "Use dark theme");
  theme.querySelector("span").textContent = dark ? "Light" : "Dark";
  theme.querySelector("path").setAttribute("d", dark ?
    "M12 1v3m0 16v3M1 12h3m16 0h3M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0" :
    "M20.8 14A9 9 0 0 1 10 3.2 9 9 0 1 0 20.8 14Z");
  const tokens = ["canvas", "surface", "text", "action", "positive", "negative", "warning", "error"];
  one("#tokens").replaceChildren(...tokens.map(swatch));
}
theme.onclick = () => setTheme(root.dataset.theme !== "dark");
setTheme(matchMedia("(prefers-color-scheme: dark)").matches);
one("#palette").append(...["ink", "cobalt", "paper"].map(swatch));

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
filter.onchange = () => {
  for (const row of rows) {
    row.hidden = filter.value !== "" && row.querySelector(".mk-badge").dataset.status !== filter.value;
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
    const label = link.querySelector("span") || link;
    label.textContent = label.textContent.replace("Download", "Open");
  }
}
