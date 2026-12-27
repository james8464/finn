import { skeleton, hipTrace, repFrames, frameAt } from "./trace.mjs";

const get = (id) => document.getElementById(id);
const language = get("language");
const labels = document.querySelectorAll("[data-fr]");
for (const label of labels) label.dataset.en = label.textContent;
let french = navigator.language.startsWith("fr");
const copy = (en, fr) => (french ? fr : en);

function translate() {
  const lang = copy("en", "fr");
  document.documentElement.lang = lang;
  document.title = copy("Finn | Squat replay, support and privacy", "Finn | Squats, aide et confidentialité");
  for (const label of labels) label.textContent = label.dataset[lang];
  language.lang = copy("fr", "en");
  language.textContent = copy("Français", "English");
}
translate();

function mount(data) {
  let scene = "clear";
  let frames = data.clear.frames;
  let index = 0;
  let animation = null;
  const play = get("play");
  const scrub = get("scrub");
  const jumps = get("jumps");
  const scenes = document.querySelectorAll("[data-scene]");
  const joints = frames[0].points.map((_, i) => {
    const circle = document.createElementNS("http://www.w3.org/2000/svg", "circle");
    if (i === 0 || i === 3) circle.classList.add("hip");
    circle.setAttribute("r", 11);
    get("joints").append(circle);
    return circle;
  });

  function draw(i) {
    index = i;
    const { ms, count, points } = frames[i];
    const total = frames.at(-1).ms;
    const seconds = (value) => (value / 1000).toFixed(1).replace(".", copy(".", ","));
    get("count").textContent = count;
    get("clock").textContent = seconds(ms) + " / " + seconds(total) + " s";
    get("bones").setAttribute("d", skeleton(points));
    get("missing").hidden = points.some(Boolean);
    joints.forEach((joint, id) => {
      const point = points[id];
      joint.style.display = point ? "" : "none";
      if (!point) return;
      joint.setAttribute("cx", point[0]);
      joint.setAttribute("cy", point[1]);
    });
    for (const end of ["x1", "x2"]) get("cursor").setAttribute(end, (1000 * ms) / total);
    for (const button of jumps.children)
      button.setAttribute("aria-current", Number(button.textContent) === count);
    scrub.value = i;
    scrub.setAttribute(
      "aria-valuetext",
      seconds(ms) + copy(" seconds, count ", " secondes, compteur ") + count,
    );
    play.textContent =
      animation !== null ? "Pause" : ms === total ? copy("Replay", "Revoir") : copy("Play", "Lecture");
  }

  function pause() {
    cancelAnimationFrame(animation);
    animation = null;
    draw(index);
  }

  function select(key) {
    scene = key;
    const { frames: samples, finalCount, postureReadings } = data[key];
    frames = samples;
    scrub.max = frames.length - 1;
    for (const button of scenes) button.setAttribute("aria-pressed", button.dataset.scene === scene);
    const ankles = frames.filter(({ points }) => points[2] || points[5]).length;
    const visibility = copy(
      "Vision picked up an ankle in " + ankles + " of " + frames.length + " frames. ",
      "Vision a repéré une cheville sur " + ankles + " images sur " + frames.length + ". ",
    );
    const reasons = {
      clear:
        visibility +
        copy(
          "That gives Finn a reference for depth. It also measured posture on " + postureReadings + " reps.",
          "Finn a donc un repère pour la profondeur. Il a aussi mesuré la posture sur " +
            postureReadings +
            " répétitions.",
        ),
      covered:
        visibility +
        copy(
          "The hips still move enough to count each squat. Finn leaves out depth and posture feedback.",
          "Le mouvement des hanches suffit à compter les squats. Finn ne commente ni la profondeur ni la posture.",
        ),
      frozen: copy(
        "This is the first pose repeated for the whole set. The clock keeps running, but the hips never move.",
        "La première pose se répète pendant toute la série. Le temps passe mais les hanches restent immobiles.",
      ),
    };
    get("outcome").textContent = finalCount + copy(" reps", " répétitions");
    get("why").textContent = reasons[key];
    get("height").setAttribute("d", hipTrace(frames));
    const jumpLabel = copy("Jump to rep ", "Aller à la répétition ");
    jumps.setAttribute("aria-label", copy("Jump to a rep", "Choisir une répétition"));
    jumps.replaceChildren();
    for (const i of repFrames(frames)) {
      const button = document.createElement("button");
      button.textContent = frames[i].count;
      button.title = jumpLabel + frames[i].count;
      button.setAttribute("aria-label", button.title);
      button.onclick = () => {
        pause();
        draw(i);
      };
      jumps.append(button);
    }
    draw(index);
  }

  play.onclick = () => {
    if (animation !== null) return pause();
    if (index === frames.length - 1) draw(0);
    const start = performance.now() - frames[index].ms;
    function tick(now) {
      const next = frameAt(frames, now - start);
      if (next !== index) draw(next);
      if (index === frames.length - 1) return pause();
      animation = requestAnimationFrame(tick);
    }
    animation = requestAnimationFrame(tick);
    draw(index);
  };
  scrub.oninput = () => {
    const target = Number(scrub.value);
    pause();
    draw(target);
  };
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) pause();
  });
  for (const button of scenes) button.onclick = () => select(button.dataset.scene);
  language.onclick = () => {
    french = !french;
    translate();
    select(scene);
  };
  select(scene);
  get("fallback").hidden = true;
  get("replay").hidden = false;
  language.hidden = false;
}

try {
  const response = await fetch("./poses.json");
  if (response.ok) mount(await response.json());
} catch {
  // The static summary and support links remain available offline.
}
