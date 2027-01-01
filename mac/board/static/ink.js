/* Draws on the live screens. A Pencil always draws. A finger or the mouse draws when Draw is on, but
   where there is a Pencil a finger only scrolls, and there is no Draw.
   Strokes are kept in the units of the screen they are on or next to, so they stay in place at any size.
   Those inside a screen scroll with it. */
const SVG = "http://www.w3.org/2000/svg";
const PEN_WIDTH = 3;
const MIN_STEP = 1.5;
const tools = document.querySelector(".tools");
const [drawButton, undoButton, clearButton] = tools.querySelectorAll("button");
const inks = new Map(); // frame: { content, strokes, layer }
let undos = []; // each a list of [frame, strokes before]
let current = null; // the stroke being drawn: { frame, stroke, path }
let wasInk = false; // the last press drew, so it is not also a click
let requests = Promise.resolve(); // one after the other, so an older state never wins

const isDrawOn = () => drawButton.getAttribute("aria-pressed") === "true";
const isOnTools = (event) => Boolean(event.target.closest?.("header"));
const isMainPress = (event) => event.isPrimary && event.button === 0 && !isOnTools(event);
const draws = (event) => isMainPress(event) && (event.pointerType === "pen" || isDrawOn());

/* A smooth line through the middles between the points. It is made of short straight pieces, because
   iPadOS 16 leaves gaps in a curve that happens to be straight. */
function outline(points) {
  if (points.length < 2) return `M${points[0]} l0.01 0`;
  const middle = ([x1, y1], [x2, y2]) => [(x1 + x2) / 2, (y1 + y2) / 2];
  const smooth = [points[0]];
  for (let i = 1; i < points.length - 1; i++) {
    const from = smooth.at(-1), bend = points[i], to = middle(bend, points[i + 1]);
    for (const t of [0.25, 0.5, 0.75, 1]) {
      smooth.push([0, 1].map((k) => (1 - t) ** 2 * from[k] + 2 * t * (1 - t) * bend[k] + t ** 2 * to[k]));
    }
  }
  const pieces = [...smooth, points.at(-1)].map(([x, y]) => `${x.toFixed(2)} ${y.toFixed(2)}`);
  return `M${pieces.join("L")}`;
}

function addPath(layer, stroke) {
  const path = document.createElementNS(SVG, "path");
  path.setAttribute("d", outline(stroke.points));
  path.setAttribute("stroke-width", stroke.width);
  layer.querySelector(stroke.scrolls ? ".inside" : ".outside").append(path);
  return path;
}

function show(frame) {
  const { layer, strokes } = inks.get(frame);
  for (const group of layer.children) group.replaceChildren();
  for (const stroke of strokes) addPath(layer, stroke);
  scrolled(frame);
  updateTools();
}

/* A stroke that scrolled out of its screen must not float over the rest of the board. */
function scrolled(frame) {
  const { layer, strokes } = inks.get(frame);
  const top = frame.contentWindow.scrollY;
  const inside = layer.querySelector(".inside");
  inside.setAttribute("transform", `translate(0 ${-top})`);
  strokes.filter((stroke) => stroke.scrolls).forEach((stroke, i) => {
    const isVisible = stroke.points.some(([, y]) => y >= top && y <= top + frame.offsetHeight);
    inside.children[i].style.display = isVisible ? "" : "none";
  });
}

function updateTools() {
  undoButton.disabled = !undos.length;
  clearButton.disabled = ![...inks.values()].some((ink) => ink.strokes.length);
}

const address = (frame) => `/_board/ink/${encodeURI(frame.dataset.file)}${new URL(frame.src).search}`;

function request(work) {
  requests = requests.then(work).then(
    () => tools.classList.remove("unsaved"),
    () => tools.classList.add("unsaved"));
}

function change(changes) {
  undos.push(changes.map(([frame]) => [frame, inks.get(frame).strokes]));
  put(changes);
}

function put(changes) {
  for (const [frame, strokes] of changes) {
    const ink = inks.get(frame);
    ink.strokes = strokes;
    show(frame);
    const body = JSON.stringify({ content: ink.content, strokes });
    request(async () => {
      const answer = await fetch(address(frame), {
        method: "POST", headers: { "Content-Type": "application/json" }, body });
      if (!answer.ok) throw new Error(answer.statusText);
    });
  }
}

/* The screen that the point is on, or else the nearest one. */
function nearest(x, y) {
  const distance = (frame) => {
    const box = frame.getBoundingClientRect();
    return Math.hypot(Math.max(box.left - x, 0, x - box.right), Math.max(box.top - y, 0, y - box.bottom));
  };
  return [...inks.keys()].sort((a, b) => distance(a) - distance(b))[0];
}

function inScreen(frame, x, y) {
  const box = frame.getBoundingClientRect();
  const scale = box.width / frame.offsetWidth;
  return { x: (x - box.left) / scale, y: (y - box.top) / scale, scale };
}

function addPoint(x, y) {
  const { frame, stroke } = current;
  const at = inScreen(frame, x, y);
  const top = stroke.scrolls ? frame.contentWindow.scrollY : 0;
  const point = [Math.round(at.x * 10) / 10, Math.round((at.y + top) * 10) / 10];
  // iPadOS 16 tells each place of the Pencil twice, and in whole units: without this a line gets small steps.
  const last = stroke.points.at(-1);
  if (!last || Math.hypot(point[0] - last[0], point[1] - last[1]) >= MIN_STEP) stroke.points.push(point);
}

function begin(x, y) {
  const frame = nearest(x, y);
  if (!frame) return;
  const at = inScreen(frame, x, y);
  const scrolls = at.x >= 0 && at.y >= 0 && at.x <= frame.offsetWidth && at.y <= frame.offsetHeight;
  current = { frame, stroke: { scrolls, width: PEN_WIDTH / at.scale, points: [] } };
  addPoint(x, y);
  current.path = addPath(inks.get(frame).layer, current.stroke);
}

function end() {
  if (!current) return;
  const { frame, stroke } = current;
  current = null;
  change([[frame, [...inks.get(frame).strokes, stroke]]]);
}

function press(event, toBoard) {
  wasInk = draws(event);
  if (!wasInk) return;
  event.target.setPointerCapture?.(event.pointerId);
  begin(...toBoard(event));
}

function move(event, toBoard) {
  if (!current || !event.isPrimary) return;
  const steps = event.getCoalescedEvents?.() ?? [];
  for (const step of steps.length ? steps : [event]) addPoint(...toBoard(step));
  current.path.setAttribute("d", outline(current.stroke.points));
}

/* Otherwise the Pencil scrolls the page. */
function keepStill(event) {
  const isPencil = [...event.changedTouches].some((touch) => touch.touchType === "stylus");
  const isFinger = isDrawOn() && event.touches.length === 1;
  if (isPencil) foundPencil();
  if ((isPencil || isFinger) && !isOnTools(event)) event.preventDefault();
}

/* Otherwise a stroke also follows a link, or selects text. */
function ignoreInk(event) {
  if (!wasInk || isOnTools(event)) return;
  event.preventDefault();
  event.stopPropagation();
}

/* Events inside a screen do not reach the board, so each screen is listened to as well. */
function listen(page, toBoard) {
  page.addEventListener("pointerdown", (event) => press(event, toBoard), true);
  page.addEventListener("pointermove", (event) => move(event, toBoard), true);
  for (const name of ["pointerup", "pointercancel"]) page.addEventListener(name, end, true);
  page.addEventListener("touchstart", keepStill, { capture: true, passive: false });
  for (const name of ["mousedown", "click", "dragstart"]) page.addEventListener(name, ignoreInk, true);
}

/* Called each time a screen has loaded. */
function prepareInk(frame) {
  if (current?.frame === frame) current = null;
  undos = undos.filter((changes) => changes.every(([changed]) => changed !== frame));
  listen(frame.contentDocument, (event) => {
    const box = frame.getBoundingClientRect();
    const scale = box.width / frame.offsetWidth;
    return [box.left + event.clientX * scale, box.top + event.clientY * scale];
  });
  frame.contentWindow.addEventListener("scroll", () => inks.has(frame) && scrolled(frame));
  request(async () => {
    const { content, strokes } = await (await fetch(address(frame))).json();
    const layer = inks.get(frame)?.layer ?? document.createElementNS(SVG, "svg");
    layer.setAttribute("class", "ink");
    layer.innerHTML = '<g class="inside"></g><g class="outside"></g>';
    frame.closest("figure").append(layer);
    inks.set(frame, { content, strokes, layer });
    show(frame);
  });
}

/* In a cookie, because that is shared by all ports: each board has another one. */
function foundPencil() {
  if (drawButton.hidden) return;
  document.cookie = "pencil=1; path=/; max-age=31536000; samesite=strict";
  setDraw(false);
  drawButton.hidden = true;
}

function setDraw(isOn) {
  drawButton.setAttribute("aria-pressed", isOn);
  sessionStorage.setItem("draw", isOn ? "on" : "");
}

listen(document, (event) => [event.clientX, event.clientY]);
drawButton.addEventListener("click", () => setDraw(!isDrawOn()));
undoButton.addEventListener("click", () => put(undos.pop()));
clearButton.addEventListener("click", () =>
  change([...inks].filter(([, ink]) => ink.strokes.length).map(([frame]) => [frame, []])));
setDraw(Boolean(sessionStorage.getItem("draw")));
if (/(^|; )pencil=1/.test(document.cookie)) foundPencil();
