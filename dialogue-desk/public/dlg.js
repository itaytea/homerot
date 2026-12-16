// Reads and writes homerot's Dialogue Manager files. A port of dlg.py, which was checked
// line for line against what Godot compiles.
//
// A file is: header comment lines, then cues. Each cue keeps the comment/blank lines
// written above it ("pre"), and its body in one of three shapes:
//   seq    - lines played in order:            Speaker: text   /   text
//            ...and player choices among them: "- answer" lines, each with its indented reply lines
//            (Dialogue Manager responses). In the Desk a choice is {choice: [{t, lines}, {t, lines}]}.
//   random - one option picked at random:      % text   /   %2 text   /   %  + indented lines
//   raw    - anything else (if/else, jumps...), kept exactly as written
// Every cue ends with "=> END" when written back.
(function (root) {
  const SPECIAL = ["if ", "elif ", "else", "=>", "- ", "do ", "set ", "~ ", "import "];
  const indented = (l) => l.startsWith("\t") || l.startsWith("  ");
  const blank = (l) => l.trim() === "";

  function splitSpeaker(s) {
    let i = 0;
    for (;;) {
      const j = s.indexOf(":", i);
      if (j < 0) return ["", s.split("\\:").join(":")];
      if (j > 0 && s[j - 1] === "\\") { i = j + 1; continue; }
      const speaker = s.slice(0, j).trim();
      if (!speaker) return ["", s.split("\\:").join(":")];
      return [speaker, s.slice(j + 1).replace(/^\s+/, "").split("\\:").join(":")];
    }
  }
  function line(s) { const [sp, t] = splitSpeaker(s.trim()); return {s: sp, t}; }
  function weight(tok) { const w = tok.slice(1); return w === "" ? 1 : Number(w); }

  // Lines in order, with player choices: "- answer" at the cue's level, its reply lines indented under it.
  // Answers next to each other are one choice. Anything fancier (jumps, conditions) stays raw.
  function parseChoices(body) {
    const items = []; let group = null, opt = null;
    for (const l of body) {
      if (blank(l)) continue;
      const s = l.trim();
      if (!indented(l) && s.startsWith("- ")) {
        const t = s.slice(2).trim();
        if (!t || t.includes("=>") || t.includes("[if ")) return null;
        if (!group) { group = {choice: []}; items.push(group); }
        opt = {t, lines: []};
        group.choice.push(opt);
        continue;
      }
      if (SPECIAL.some((p) => s.startsWith(p)) || s.startsWith("%") || s.includes("[if ")) return null;
      if (indented(l)) { if (!opt) return null; opt.lines.push(line(s)); continue; }
      group = null; opt = null;
      items.push(line(s));
    }
    return {kind: "seq", lines: items};
  }

  function parseBody(body) {
    body = body.slice();
    while (body.length && blank(body[body.length - 1])) body.pop();
    const solid = body.filter((l) => !blank(l));
    if (solid.some((l) => !indented(l) && l.trim().startsWith("- ")) && !solid.some((l) => !indented(l) && l.trim().startsWith("%")))
      return parseChoices(body);
    if (body.some((l) => SPECIAL.some((p) => l.trim().startsWith(p)) || l.includes("[if "))) return null;
    if (body.filter((l) => !blank(l)).every((l) => !l.trim().startsWith("%") && !indented(l)))
      return {kind: "seq", lines: body.filter((l) => !blank(l)).map(line)};
    const variants = []; let cur = null;
    for (const l of body) {
      if (blank(l)) continue;
      const m = l.trim().match(/^%([0-9.]*)(\s+(.*))?$/);
      if (m && !indented(l)) {
        const rest = (m[3] || "").trim();
        cur = {w: weight("%" + m[1]), lines: rest ? [line(rest)] : []};
        variants.push(cur);
      } else if (indented(l) && cur) cur.lines.push(line(l));
      else return null;
    }
    if (variants.some((v) => !v.lines.length)) return null;
    return {kind: "random", variants};
  }

  function parse(text) {
    const lines = text.replace(/\r\n/g, "\n").split("\n");
    const header = [], cues = []; let pending = [], i = 0;
    while (i < lines.length) {
      const l = lines[i];
      if (l.startsWith("~ ")) {
        const name = l.slice(2).trim();
        const body = []; let j = i + 1, ended = false;
        while (j < lines.length && !lines[j].startsWith("~ ")) {
          if (lines[j].trim() === "=> END") { ended = true; j++; break; }
          body.push(lines[j]); j++;
        }
        const after = [];
        while (j < lines.length && !lines[j].startsWith("~ ")) { after.push(lines[j]); j++; }
        const shape = ended ? parseBody(body) : null;
        const pre = pending;
        while (pre.length && blank(pre[0])) pre.shift();
        while (pre.length && blank(pre[pre.length - 1])) pre.pop();
        const cue = {name, pre};
        if (!shape) Object.assign(cue, {kind: "raw", raw: body.join("\n").replace(/\n+$/, ""), ended});
        else Object.assign(cue, shape);
        cues.push(cue);
        pending = after;
        i = j;
      } else {
        (cues.length ? pending : header).push(l);
        i++;
      }
    }
    while (header.length && blank(header[header.length - 1])) header.pop();
    while (pending.length && blank(pending[pending.length - 1])) pending.pop();
    while (pending.length && blank(pending[0])) pending.shift();
    return {header, cues, tail: pending};
  }

  const esc = (t) => t.replace(/(?<!\\):/g, "\\:");
  const fmt = (l) => (l.s ? l.s + ": " + esc(l.t) : esc(l.t));
  const wtok = (w) => (Number(w) === 1 ? "%" : "%" + String(Number(w)));

  function cueLines(c) {
    const out = ["~ " + c.name];
    if (c.kind === "raw") {
      if (c.raw) out.push(...c.raw.split("\n"));
      if (c.ended !== false) out.push("=> END");
      return out;
    }
    if (c.kind === "seq") for (const l of c.lines) {
      if (!l.choice) { out.push(fmt(l)); continue; }
      for (const o of l.choice) { out.push("- " + o.t.trim()); out.push(...o.lines.map((x) => "\t" + fmt(x))); }
    }
    else for (const v of c.variants) {
      if (v.lines.length === 1) out.push(wtok(v.w) + " " + fmt(v.lines[0]));
      else { out.push(wtok(v.w)); out.push(...v.lines.map((l) => "\t" + fmt(l))); }
    }
    out.push("=> END");
    return out;
  }

  function serialize(model) {
    const out = [...model.header];
    for (const c of model.cues) {
      out.push("");
      const pre = [...(c.pre || [])];
      while (pre.length && blank(pre[pre.length - 1])) pre.pop();
      out.push(...pre, ...cueLines(c));
    }
    if (model.tail && model.tail.length) out.push("", ...model.tail);
    return out.join("\n").replace(/\n+$/, "") + "\n";
  }

  // ---------- Visitors: written in a fixed layout, grouped by attribute ----------
  const SET_CUE = /^v(\d+)_(greet|tested|rejected)$/;
  const PARTS = ["greet", "tested", "rejected"];
  const VISITOR_HEADER = [
    "# Written by the Dialogue Desk (Export for Godot). Edits made here are fine too:",
    "# bring them back into the Desk with \"Import from game\" before anyone edits there.",
    "#",
    "# Each visitor greeting set has three cues: v<id>_greet, v<id>_tested, v<id>_rejected.",
    "# A visitor's FIRST attribute picks one of that attribute's sets (see Dialogue/greetings.gd).",
    "# Keep each line under ~120 characters.",
    "# Every cue must end with => END, or it runs on into the next cue.",
  ];

  // attrs: [{name, traits:[..]}] in display order. docs: the visitor cue docs (removed ones skipped).
  function visitorSets(docs) {
    const sets = new Map();
    for (const d of docs) {
      const m = d.name.match(SET_CUE);
      if (!m || d.removed) continue;
      const n = Number(m[1]);
      const s = sets.get(n) || {n, parts: {}, attr: "", note: "", order: Infinity};
      s.parts[m[2]] = d;
      if (m[2] === "greet" || !s.attr) { s.attr = d.attr || s.attr; }
      if (m[2] === "greet") { s.note = d.note || ""; s.order = d.order; }
      sets.set(n, s);
    }
    return [...sets.values()].sort((a, b) => a.order - b.order || a.n - b.n);
  }

  function serializeVisitors(docs, attrs, tail) {
    const out = [...VISITOR_HEADER];
    const others = docs.filter((d) => !SET_CUE.test(d.name) && !d.removed).sort((a, b) => a.order - b.order);
    for (const c of others) {
      out.push("", "# " + (c.name === "refused" ? "Said when someone refuses the test (any set)" : c.name));
      out.push(...cueLines(c));
    }
    const sets = visitorSets(docs);
    const known = new Set(attrs.map((a) => a.name));
    const groups = attrs.map((a) => ({title: `${a.name.toUpperCase()}  (${a.traits.join(" + ")})`, sets: sets.filter((s) => s.attr === a.name)}));
    const lost = sets.filter((s) => !known.has(s.attr));
    if (lost.length) groups.push({title: "NO ATTRIBUTE (not used by the game)", sets: lost});
    for (const g of groups) {
      if (!g.sets.length) continue;
      out.push("", "", "# " + "=".repeat(60), "# " + g.title, "# " + "=".repeat(60));
      for (const s of g.sets) {
        out.push("", "#-- v" + s.n + (s.note ? "  (" + s.note + ")" : ""));
        for (const p of PARTS) {
          const c = s.parts[p] || {name: `v${s.n}_${p}`, kind: "seq", lines: []};
          out.push("", ...cueLines(c));
        }
      }
    }
    if (tail && tail.length) out.push("", "", ...tail);
    return out.join("\n") + "\n";
  }

  function greetingsScript(docs, attrs) {
    const sets = visitorSets(docs);
    const out = [
      "class_name DialogueGreetings",
      "extends RefCounted",
      "## Written by the Dialogue Desk (Export for Godot). Which visitor greeting sets",
      "## (v<n> in visitors.dialogue) each attribute can use. A visitor's FIRST attribute",
      "## picks one of its sets. Edit in the Desk, or by hand and then \"Import from game\".",
      "",
      "const SETS := {",
    ];
    for (const a of attrs) {
      const ns = sets.filter((s) => s.attr === a.name).map((s) => s.n);
      out.push(`\t${JSON.stringify(a.name)}: [${ns.join(", ")}],`);
    }
    out.push("}", "");
    return out.join("\n");
  }

  // "SETS" from greetings.gd, or the "greetings" lists in personality_data.gd.
  function readGreetings(text) {
    const map = {};
    const pd = /"([^"]+)"\s*:\s*\{[^}]*"greetings"\s*:\s*\[([\d,\s]*)\]/g;
    const gs = /"([^"]+)"\s*:\s*\[([\d,\s]*)\]/g;
    const re = text.includes("\"greetings\"") ? pd : gs;
    for (const m of text.matchAll(re)) for (const n of m[2].split(",").map((x) => x.trim()).filter(Boolean)) map[Number(n)] = m[1];
    return map;
  }

  // A parsed file -> the documents the Desk stores, one per cue.
  function toDocs(file, model, setAttr) {
    return model.cues.map((c, i) => {
      const d = {file, name: c.name, order: i * 10, kind: c.kind};
      if (c.kind === "seq") d.lines = c.lines;
      else if (c.kind === "random") d.variants = c.variants;
      else { d.raw = c.raw; d.ended = c.ended; }
      const m = c.name.match(SET_CUE);
      if (file === "visitors" && m) {
        d.set = Number(m[1]); d.part = m[2];
        if (setAttr && setAttr[d.set]) d.attr = setAttr[d.set];
        const note = (c.pre || []).map((l) => l.match(/^#--\s*v\d+\s*(?:\((.*)\))?\s*$/)).find(Boolean);
        if (note && note[1]) d.note = note[1];
      } else if (file !== "visitors") d.pre = c.pre || [];
      return d;
    });
  }

  function serializeFile(file, docs, meta, attrs) {
    const live = docs.filter((d) => d.file === file && !d.removed).sort((a, b) => a.order - b.order);
    if (file === "visitors") return serializeVisitors(live, attrs, (meta && meta.tail) || []);
    return serialize({header: (meta && meta.header) || [], cues: live, tail: (meta && meta.tail) || []});
  }

  const api = {parse, serialize, serializeFile, serializeVisitors, greetingsScript, readGreetings, toDocs, visitorSets};
  if (typeof module !== "undefined" && module.exports) module.exports = api; else root.DLG = api;
})(this);
