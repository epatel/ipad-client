const main = document.querySelector("main");
const header = document.querySelector("header");
const view = document.body.dataset.view;
const shownMain = main.innerHTML;
const GAP = 24;
const BEZELS = 16;

/* Everything on screen at once, because a capture holds only what is visible. */
function fit() {
  for (const row of document.querySelectorAll(".row")) {
    const figures = [...row.children];
    const size = (figure, side) => Number(figure.style.getPropertyValue(side));
    const sum = figures.reduce((total, figure) => total + size(figure, "--w"), 0);
    const width = row.clientWidth - GAP * (figures.length - 1) - BEZELS * figures.length;
    const tallest = Math.max(...figures.map((figure) => size(figure, "--h")));
    const room = view === "all" ? 420 : innerHeight - header.offsetHeight - 100;
    const scale = Math.max(0.3, Math.min(1, width / sum, room / tallest));
    row.style.setProperty("--scale", scale.toFixed(3));
  }
}

/* A link inside a screen leads to the view of the other screen, so the address always names what is visible. */
function follow(frame) {
  const at = frame.contentWindow.location;
  if (at.protocol === "about:") return;
  const path = decodeURIComponent(at.pathname);
  if (path === `/_files/${frame.dataset.file}`) return prepareInk(frame);
  const address = path.replace(/^\/_files\//, "/").replace(/\.(html|mmd)$/, "");
  const theme = document.documentElement.dataset.theme === "dark" ? "?theme=dark" : "";
  location.href = encodeURI(address) + theme;
}

function reload(frame) {
  const top = frame.contentWindow.scrollY;
  frame.addEventListener("load", () => frame.contentWindow.scrollTo(0, top), { once: true });
  frame.contentWindow.location.reload();
}

/* Only the screens that changed load again, unless the board itself is different now. */
async function update(changed) {
  const answer = await fetch(location.href);
  const page = new DOMParser().parseFromString(await answer.text(), "text/html");
  const old = document.createElement("main");
  old.innerHTML = shownMain;
  if (page.querySelector("main").innerHTML !== old.innerHTML) return location.reload();
  header.querySelector(".bar").innerHTML = page.querySelector(".bar").innerHTML;
  const isShared = changed.some((file) => !/\.(html|mmd)$/.test(file) || /(^|\/)_/.test(file));
  for (const frame of document.querySelectorAll("iframe")) {
    if (isShared || changed.includes(frame.dataset.file)) reload(frame);
  }
}

for (const frame of document.querySelectorAll("iframe")) {
  frame.addEventListener("load", () => follow(frame));
}
addEventListener("resize", fit);
fit();
new EventSource(`/_board/changes?since=${document.body.dataset.state}`).onmessage = (event) =>
  update(JSON.parse(event.data));
