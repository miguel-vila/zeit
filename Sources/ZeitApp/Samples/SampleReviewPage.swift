#if DEBUG
/// The review page `SampleReviewAPI` serves: one self-contained document with
/// no outside dependencies, since it only ever runs against this machine.
enum SampleReviewPage {
    static let html = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Zeit Sample Review</title>
<link rel="icon" href="data:,">
<style>
:root {
  --bg: #f6f5f3; --panel: #ffffff; --text: #1c1917; --muted: #78716c; --border: #e4e2df;
  --accent: #2563eb; --accent-soft: rgba(37, 99, 235, .12);
  --ok: #15803d; --ok-soft: #dcfce7; --bad: #b91c1c; --bad-soft: #fee2e2; --code: #f1f0ee;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #0f0e0d; --panel: #1a1918; --text: #e7e5e4; --muted: #a8a29e; --border: #2e2c2a;
    --accent: #60a5fa; --accent-soft: rgba(96, 165, 250, .16);
    --ok: #4ade80; --ok-soft: #12351f; --bad: #f87171; --bad-soft: #3d1616; --code: #232120;
  }
}
* { box-sizing: border-box; }
body { margin: 0; font: 14px/1.45 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; background: var(--bg); color: var(--text); }
.app { display: grid; grid-template-columns: 320px minmax(0, 1fr); height: 100vh; }
aside { display: flex; flex-direction: column; min-height: 0; background: var(--panel); border-right: 1px solid var(--border); }
.side-head { padding: 14px; border-bottom: 1px solid var(--border); }
h1 { font-size: 15px; margin: 0 0 6px; }
.muted { color: var(--muted); }
.small { font-size: 12px; }
.progress { height: 6px; border-radius: 3px; background: var(--border); overflow: hidden; margin: 8px 0; display: flex; }
.progress span { display: block; height: 100%; }
.progress .ok { background: var(--ok); }
.progress .bad { background: var(--bad); }
.filters { display: flex; gap: 4px; margin-top: 10px; }
.filters button { flex: 1; padding: 4px 0; font-size: 11.5px; white-space: nowrap; }
.filters button.on { background: var(--accent-soft); border-color: var(--accent); }
#list { list-style: none; margin: 0; padding: 0; overflow-y: auto; flex: 1; }
#list li { display: flex; align-items: center; gap: 8px; padding: 7px 14px; border-bottom: 1px solid var(--border); cursor: pointer; }
#list li:hover { background: var(--accent-soft); }
#list li.selected { background: var(--accent-soft); box-shadow: inset 3px 0 var(--accent); }
#list .when { font-variant-numeric: tabular-nums; font-size: 12px; color: var(--muted); flex: none; }
#list .what { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.dot { width: 9px; height: 9px; border-radius: 50%; border: 1.5px solid var(--muted); flex: none; }
.dot.correct { background: var(--ok); border-color: var(--ok); }
.dot.incorrect { background: var(--bad); border-color: var(--bad); }
main { overflow-y: auto; padding: 18px 28px 60px; }
.empty { margin: 20vh auto; max-width: 420px; text-align: center; }
.top { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; flex-wrap: wrap; }
.top button { padding: 2px 10px; font-size: 12px; margin-left: 10px; }
.screens { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 12px; margin-top: 12px; }
.screens figure { margin: 0; }
.screens img { display: block; width: 100%; border-radius: 6px; border: 2px solid var(--border); background: var(--code); }
.screens figure.active img { border-color: var(--accent); }
figcaption { font-size: 12px; color: var(--muted); margin-top: 4px; }
.grid2 { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 12px; }
.card { background: var(--panel); border: 1px solid var(--border); border-radius: 8px; padding: 12px 16px; margin-top: 12px; }
.label { font-size: 11px; letter-spacing: .05em; text-transform: uppercase; color: var(--muted); margin-bottom: 4px; }
.predicted { font-size: 20px; font-weight: 600; }
.group { font-size: 12px; color: var(--muted); margin-left: 6px; font-weight: 400; }
.verdict-card { border-width: 2px; }
.verdict-card.correct { border-color: var(--ok); }
.verdict-card.incorrect { border-color: var(--bad); }
.row { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
button { font: inherit; color: var(--text); background: var(--panel); border: 1px solid var(--border); border-radius: 6px; padding: 6px 14px; cursor: pointer; }
button:hover { border-color: var(--muted); }
button.ok.on, button.ok:hover { background: var(--ok-soft); border-color: var(--ok); }
button.bad.on, button.bad:hover, button.danger:hover { background: var(--bad-soft); border-color: var(--bad); }
button.primary { background: var(--accent); border-color: var(--accent); color: #fff; }
button.primary kbd { color: #fff; border-color: rgba(255, 255, 255, .55); }
textarea, select { font: inherit; color: var(--text); background: var(--bg); border: 1px solid var(--border); border-radius: 6px; padding: 8px; width: 100%; }
textarea { min-height: 72px; resize: vertical; }
.form { display: grid; gap: 8px; margin-top: 10px; }
.error { color: var(--bad); font-size: 12px; }
kbd { font: 11px ui-monospace, Menlo, monospace; border: 1px solid var(--border); border-bottom-width: 2px; border-radius: 4px; padding: 0 4px; color: var(--muted); }
details { margin-top: 10px; }
summary { cursor: pointer; color: var(--muted); font-size: 13px; }
pre { white-space: pre-wrap; word-break: break-word; font: 12px/1.5 ui-monospace, Menlo, monospace; background: var(--code); border-radius: 6px; padding: 10px; max-height: 420px; overflow: auto; margin: 6px 0 0; }
table { border-collapse: collapse; width: 100%; font-size: 12px; }
td, th { text-align: left; padding: 3px 6px; border-bottom: 1px solid var(--border); }
td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
@media (max-width: 800px) {
  .app { grid-template-columns: 1fr; grid-template-rows: 38vh minmax(0, 1fr); }
  aside { border-right: 0; border-bottom: 1px solid var(--border); }
  main { padding: 14px 16px 48px; }
  .grid2 { grid-template-columns: 1fr; }
}
</style>
</head>
<body>
<div class="app">
  <aside>
    <div class="side-head">
      <h1>Sample review</h1>
      <div id="stats" class="small muted"></div>
      <div class="progress" id="progress"></div>
      <div id="collection" class="small muted"></div>
      <div class="filters" id="filters"></div>
    </div>
    <ul id="list"></ul>
  </aside>
  <main id="main"></main>
</div>
<script>
"use strict";

const FILTERS = [
  ["todo", "To review"],
  ["all", "All"],
  ["correct", "Correct"],
  ["incorrect", "Incorrect"],
];

const state = {
  samples: [],
  currentTypes: [],
  collection: null,
  filter: "todo",
  selectedId: null,
  // The incorrect-verdict form being filled in, kept apart from the sample so
  // a reload of the list cannot wipe what is being typed.
  draft: null,
  error: null,
};

// ---------- data ----------

async function load() {
  const response = await fetch("/api/samples");
  if (!response.ok) throw new Error(await response.text());
  const data = await response.json();
  state.samples = data.samples;
  state.currentTypes = data.activity_types;
  state.collection = data.collection;
  if (!selected()) {
    const first = state.samples.find(s => !s.review) || state.samples[state.samples.length - 1];
    state.selectedId = first ? first.id : null;
  }
}

async function saveVerdict(sample, verdict) {
  const response = await fetch(`/api/samples/${sample.id}/review`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(verdict),
  });
  if (!response.ok) throw new Error(await response.text());
  sample.review = await response.json();
}

async function clearVerdict(sample) {
  const response = await fetch(`/api/samples/${sample.id}/review`, { method: "DELETE" });
  if (!response.ok) throw new Error(await response.text());
  delete sample.review;
}

async function deleteSample(sample) {
  const response = await fetch(`/api/samples/${sample.id}`, { method: "DELETE" });
  if (!response.ok) throw new Error(await response.text());
}

// ---------- derived ----------

function selected() {
  return state.samples.find(s => s.id === state.selectedId) || null;
}

function status(sample) {
  return sample.review ? sample.review.verdict : "todo";
}

function visible() {
  return state.samples.filter(s => state.filter === "all" || status(s) === state.filter);
}

function typesFor(sample) {
  return sample.classification.activity_types || state.currentTypes;
}

function typeOf(sample, id) {
  return typesFor(sample).find(t => t.id === id) || state.currentTypes.find(t => t.id === id) || null;
}

function typeName(sample, id) {
  const type = typeOf(sample, id);
  return type ? type.name : id;
}

const GROUP_NAMES = { work: "Work", personal_projects: "Personal Projects", personal: "Personal" };

function when(id) {
  // ids are local times written as yyyy-MM-ddTHH-mm-ss
  const [day, time] = id.split("T");
  return `${day.slice(5)} ${time.replace(/-/g, ":")}`;
}

// ---------- rendering ----------

function el(tag, attrs, ...children) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(attrs || {})) {
    if (value === null || value === undefined || value === false) continue;
    if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
    else if (key === "class") node.className = value;
    else node.setAttribute(key, value === true ? "" : value);
  }
  for (const child of children.flat()) {
    if (child === null || child === undefined || child === false) continue;
    node.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return node;
}

function renderSide() {
  const reviewed = state.samples.filter(s => s.review);
  const correct = reviewed.filter(s => s.review.verdict === "correct").length;
  const total = state.samples.length;
  const accuracy = reviewed.length ? Math.round(100 * correct / reviewed.length) : null;

  document.getElementById("stats").textContent =
    `${reviewed.length} of ${total} reviewed` + (accuracy === null ? "" : ` · ${accuracy}% correct`);

  const progress = document.getElementById("progress");
  progress.replaceChildren(
    el("span", { class: "ok", style: `width:${total ? 100 * correct / total : 0}%` }),
    el("span", { class: "bad", style: `width:${total ? 100 * (reviewed.length - correct) / total : 0}%` }),
  );

  const c = state.collection;
  document.getElementById("collection").textContent = c && c.goal
    ? `Collecting: ${c.count} of ${c.goal} samples`
    : "Not collecting";

  document.getElementById("filters").replaceChildren(...FILTERS.map(([key, label]) => {
    const count = state.samples.filter(s => key === "all" || status(s) === key).length;
    return el("button", {
      class: state.filter === key ? "on" : "",
      onclick: () => { state.filter = key; renderSide(); },
    }, `${label} ${count}`);
  }));

  const list = document.getElementById("list");
  list.replaceChildren(...visible().map(sample => el("li", {
    class: sample.id === state.selectedId ? "selected" : "",
    onclick: () => select(sample.id),
  },
    el("span", { class: `dot ${status(sample)}` }),
    el("span", { class: "when" }, when(sample.id)),
    el("span", { class: "what" }, typeName(sample, sample.classification.parsed_activity)),
  )));
  const current = list.querySelector(".selected");
  if (current) current.scrollIntoView({ block: "nearest" });
}

function renderMain() {
  const main = document.getElementById("main");
  const sample = selected();
  if (!sample) {
    main.replaceChildren(el("div", { class: "empty muted" },
      el("p", {}, "No samples yet."),
      el("p", { class: "small" }, "Start a collection from the Zeit menu (debug section) or run ",
        el("code", {}, "zeit samples collect"), ". New samples appear here as the tracker takes them."),
    ));
    return;
  }

  const v = sample.vision;
  const c = sample.classification;
  const predicted = typeOf(sample, c.parsed_activity);

  main.replaceChildren(...[
    el("div", { class: "top" },
      el("div", {},
        el("strong", {}, new Date(v.timestamp).toLocaleString()),
        el("span", { class: "muted small" }, v.frontmost_app ? `  ·  frontmost app: ${v.frontmost_app}` : ""),
      ),
      el("div", { class: "small muted" },
        el("kbd", {}, "C"), " correct  ", el("kbd", {}, "X"), " incorrect  ",
        el("kbd", {}, "J"), "/", el("kbd", {}, "K"), " next/previous  ", el("kbd", {}, "U"), " undo verdict",
        el("button", { class: "danger", onclick: deleteSelected }, "Delete sample ", el("kbd", {}, "D"))),
    ),

    renderVerdict(sample),

    el("div", { class: "grid2" },
      el("div", { class: "card" },
        el("div", { class: "label" }, "Classification"),
        el("div", { class: "predicted" }, predicted ? predicted.name : c.parsed_activity,
          predicted ? el("span", { class: "group" }, GROUP_NAMES[predicted.group] || predicted.group) : null),
        c.parsed_reasoning ? el("p", {}, c.parsed_reasoning) : null,
      ),
      el("div", { class: "card" },
        el("div", { class: "label" }, "Vision description"),
        el("p", {}, v.response),
      ),
    ),

    el("div", { class: "screens" }, Array.from({ length: sample.screen_count }, (_, i) => {
      const n = i + 1;
      const src = `/api/samples/${sample.id}/screens/${n}`;
      const active = v.active_screen === n;
      return el("figure", { class: active ? "active" : "" },
        el("a", { href: src, target: "_blank" }, el("img", { src, alt: `Screen ${n}` })),
        el("figcaption", {}, `Screen ${n}` + (active ? " · active" : "")),
      );
    })),

    el("div", { class: "card" },
      el("div", { class: "label" }, "Pipeline"),
      el("div", { class: "small" },
        `Vision: ${v.model}${timing(v.timing)}`, el("br"),
        `Classification: ${c.model} (${c.provider})${timing(c.timing)}`),
      details("Vision prompt", v.prompt),
      details("Vision thinking", v.thinking),
      details("Classification prompt", c.prompt),
      details("Classification thinking", c.thinking),
      details("Classification response", c.response),
    ),

    renderBreakdown(),
  ].filter(Boolean));
}

function timing(t) {
  return t ? ` · load ${t.load_seconds.toFixed(1)}s, generate ${t.generate_seconds.toFixed(1)}s` : "";
}

function details(title, text) {
  if (!text) return null;
  return el("details", {}, el("summary", {}, title), el("pre", {}, text));
}

function renderVerdict(sample) {
  const review = sample.review;
  const editing = state.draft && state.draft.id === sample.id;
  const verdict = review ? review.verdict : null;

  const card = el("div", { class: `card verdict-card ${editing ? "incorrect" : verdict || ""}` },
    el("div", { class: "label" }, "Your verdict"),
    el("div", { class: "row" },
      el("button", { class: `ok ${verdict === "correct" && !editing ? "on" : ""}`, onclick: markCorrect }, "✓ Correct ", el("kbd", {}, "C")),
      el("button", { class: `bad ${verdict === "incorrect" || editing ? "on" : ""}`, onclick: startIncorrect }, "✗ Incorrect ", el("kbd", {}, "X")),
      review ? el("button", { onclick: undo }, "Undo ", el("kbd", {}, "U")) : null,
      review && !editing && verdict === "incorrect"
        ? el("span", { class: "small" },
            review.expected_activity ? `Should be ${typeName(sample, review.expected_activity)}. ` : "",
            el("span", { class: "muted" }, review.note))
        : null,
    ),
  );

  if (editing) {
    const types = typesFor(sample);
    const groups = [...new Set(types.map(t => t.group))];
    const note = el("textarea", {
      id: "note",
      placeholder: "Why is it wrong? (required)",
      oninput: e => {
        state.draft.note = e.target.value;
        if (state.error) {
          state.error = null;
          card.querySelector(".error")?.remove();
        }
      },
    });
    note.value = state.draft.note;
    const select = el("select", { oninput: e => { state.draft.expected = e.target.value; } },
      el("option", { value: "" }, "Correct type (optional)"),
      groups.map(g => el("optgroup", { label: GROUP_NAMES[g] || g },
        types.filter(t => t.group === g).map(t => el("option", { value: t.id }, t.name)))),
    );
    select.value = state.draft.expected;
    card.append(el("div", { class: "form" },
      note,
      select,
      state.error ? el("div", { class: "error" }, state.error) : null,
      el("div", { class: "row" },
        el("button", { class: "primary", onclick: submitIncorrect }, "Save ", el("kbd", {}, "⌘↵")),
        el("button", { onclick: cancelDraft }, "Cancel ", el("kbd", {}, "Esc")),
      ),
    ));
  } else if (state.error) {
    card.append(el("div", { class: "error" }, state.error));
  }
  return card;
}

function renderBreakdown() {
  const reviewed = state.samples.filter(s => s.review);
  if (!reviewed.length) return null;
  const rows = {};
  for (const s of reviewed) {
    const key = s.classification.parsed_activity;
    rows[key] = rows[key] || { name: typeName(s, key), reviewed: 0, correct: 0 };
    rows[key].reviewed += 1;
    if (s.review.verdict === "correct") rows[key].correct += 1;
  }
  const sorted = Object.values(rows).sort((a, b) => b.reviewed - a.reviewed);
  return el("details", { class: "card" },
    el("summary", {}, "Accuracy by predicted type"),
    el("table", {},
      el("tr", {}, el("th", {}, "Predicted"), el("th", { class: "num" }, "Reviewed"),
        el("th", { class: "num" }, "Correct"), el("th", { class: "num" }, "Accuracy")),
      sorted.map(r => el("tr", {},
        el("td", {}, r.name),
        el("td", { class: "num" }, r.reviewed),
        el("td", { class: "num" }, r.correct),
        el("td", { class: "num" }, `${Math.round(100 * r.correct / r.reviewed)}%`))),
    ),
  );
}

function render() {
  renderSide();
  renderMain();
}

// ---------- actions ----------

function select(id) {
  if (state.draft && state.draft.id !== id) state.draft = null;
  state.selectedId = id;
  state.error = null;
  render();
  document.getElementById("main").scrollTop = 0;
}

function step(delta) {
  const list = visible();
  if (!list.length) return;
  const index = list.findIndex(s => s.id === state.selectedId);
  const next = index === -1 ? 0 : Math.min(list.length - 1, Math.max(0, index + delta));
  select(list[next].id);
}

/// After a verdict: the next sample still to review, looking forward first.
function advance(fromId) {
  const index = state.samples.findIndex(s => s.id === fromId);
  const after = state.samples.slice(index + 1).find(s => !s.review);
  const before = state.samples.slice(0, index).find(s => !s.review);
  const next = after || before;
  if (next) select(next.id);
  else render();
}

async function act(work) {
  state.error = null;
  try {
    await work();
  } catch (error) {
    state.error = String(error.message || error);
    render();
  }
}

function markCorrect() {
  const sample = selected();
  if (!sample) return;
  act(async () => {
    await saveVerdict(sample, { verdict: "correct" });
    state.draft = null;
    advance(sample.id);
  });
}

function startIncorrect() {
  const sample = selected();
  if (!sample) return;
  const review = sample.review && sample.review.verdict === "incorrect" ? sample.review : null;
  state.draft = {
    id: sample.id,
    note: review ? review.note : "",
    expected: review && review.expected_activity ? review.expected_activity : "",
  };
  state.error = null;
  renderMain();
  document.getElementById("note").focus();
}

function submitIncorrect() {
  const sample = selected();
  if (!sample || !state.draft) return;
  if (!state.draft.note.trim()) {
    state.error = "Add a note saying why.";
    renderMain();
    document.getElementById("note").focus();
    return;
  }
  act(async () => {
    await saveVerdict(sample, {
      verdict: "incorrect",
      note: state.draft.note,
      expected_activity: state.draft.expected || null,
    });
    state.draft = null;
    advance(sample.id);
  });
}

function cancelDraft() {
  state.draft = null;
  state.error = null;
  renderMain();
}

function undo() {
  const sample = selected();
  if (!sample || !sample.review) return;
  act(async () => {
    await clearVerdict(sample);
    state.draft = null;
    render();
  });
}

/// Deleting cannot be undone, so it asks first, and then shows the sample that
/// took the deleted one's place in the list.
function deleteSelected() {
  const sample = selected();
  if (!sample) return;
  if (!confirm("Delete this sample? Its screenshots, records and verdict are removed for good.")) return;
  const list = visible();
  const index = list.findIndex(s => s.id === sample.id);
  const neighbour = list[index + 1] || list[index - 1];
  act(async () => {
    await deleteSample(sample);
    state.draft = null;
    state.selectedId = neighbour ? neighbour.id : null;
    await load();
    render();
  });
}

// ---------- keyboard ----------

document.addEventListener("keydown", event => {
  const typing = ["TEXTAREA", "SELECT", "INPUT"].includes(event.target.tagName);
  if (typing) {
    if (event.key === "Enter" && (event.metaKey || event.ctrlKey)) { event.preventDefault(); submitIncorrect(); }
    else if (event.key === "Escape") { event.preventDefault(); cancelDraft(); }
    return;
  }
  if (event.metaKey || event.ctrlKey || event.altKey) return;
  switch (event.key) {
    case "c": markCorrect(); break;
    case "x": event.preventDefault(); startIncorrect(); break;
    case "u": undo(); break;
    case "d": deleteSelected(); break;
    case "j": case "ArrowDown": event.preventDefault(); step(1); break;
    case "k": case "ArrowUp": event.preventDefault(); step(-1); break;
    case "Escape": cancelDraft(); break;
  }
});

// ---------- start ----------

load().then(render).catch(error => {
  document.getElementById("main").replaceChildren(el("p", { class: "error" }, `Could not load samples: ${error.message}`));
});

// New samples arrive while a collection runs. Only the list is redrawn, so
// the open sample and any half-written note stay as they are.
setInterval(() => { load().then(renderSide).catch(() => {}); }, 60000);
</script>
</body>
</html>
"""#
}
#endif
