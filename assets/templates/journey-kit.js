/* Shared by every layout the page's own script draws. The source is
   assets/templates/journey-kit.js; the templates carry a copy. */

/* ==========================================================================
   The rules. Everything a rendering shows is decided here, with no drawing in
   it: the same journey always gives the same page. Written out for people in
   references/html-rendering-guide.md, "User journey map" and "Mediums".
   ========================================================================== */
var JourneyMap = (function () {
  /* Rows. Core rows appear when any step has data for them. When fewer than
     ROWS_WANTED do, extra rows join in this order until there are enough. */
  var ROWS = [
    { key: "steps", core: true, fields: ["description"], max: 1 },
    { key: "momentOfTruth", core: true, fields: ["momentOfTruth"], max: Infinity },
    { key: "thinking", core: true, fields: ["thinking"], max: 1 },
    { key: "touchpoint", core: true, fields: ["touchpoint", "channel"], max: 4 },
    { key: "emotion", core: true, fields: ["emotion"], max: 1 },
    { key: "time", fields: ["waitTime", "duration"], max: 2 },
    { key: "metric", fields: ["dropoffRate", "conversionRate", "metric", "kpi"], max: 2 },
    { key: "painPoint", core: true, fields: ["painPoint"], max: 2 },
    { key: "failureMode", fields: ["failureMode"], max: 2 },
    { key: "backstage", fields: ["backstage", "backstageAction", "systems"], max: 2 },
    { key: "opportunity", core: true, fields: ["opportunity"], max: 2 }
  ];
  var EXTRA_ORDER = ["metric", "time", "failureMode", "backstage"], ROWS_WANTED = 7, MAX_WIDTH = 120;

  /* ── values ─────────────────────────────────────────────────────────── */
  function list(v) { return v === undefined || v === null ? [] : Array.isArray(v) ? v : [v]; }
  function isOn(v) { return v !== undefined && v !== null && v !== false && !/^\s*(false|no|)\s*$/i.test(String(v)); }
  function text(v) {
    if (v === true || v === null || v === undefined) return "";
    if (typeof v !== "object") return String(v).trim();
    if (Array.isArray(v)) return v.map(text).filter(Boolean).join(", ");
    var main = v.description || v.action;
    if (main) return text(main);
    return Object.keys(v).filter(function (k) { return k[0] !== "_"; }).map(function (k) { return text(v[k]); }).filter(Boolean).join("; ");
  }
  function width(s) { var n = 0; for (var c of s) n += /[\u1100-\u11ff\u2e80-\ua4cf\uac00-\ud7a3\uf900-\ufaff\uff00-\uff60]/.test(c) ? 2 : 1; return n; }
  /* First sentence; if that is still too long, cut at a word or a comma. "…"
     marks anything left out. A quotation keeps its closing mark. */
  function shorten(s) {
    var open = s[0], close = { '"': '"', "“": "”", "「": "」", "«": "»" }[open], quoted = close && s.length > 1 && s[s.length - 1] === close;
    var body = quoted ? s.slice(1, -1) : s, m = body.match(/^[\s\S]*?(?:[。！？]|[.!?](?=\s+["“(«]?[A-ZÀ-Þ0-9]))/), out = m ? m[0] : body;
    if (width(out) > MAX_WIDTH) {
      var cut = ""; for (var c of out) { if (width(cut + c) > MAX_WIDTH) break; cut += c; }
      out = cut.replace(/(\s+\S*|[，、；,;][^，、；,;]*)$/, "") || cut;
    }
    if (out.trim() !== body.trim()) out = out.replace(/[\s,;，、；。.]+$/, "") + "…";
    return quoted ? open + out + close : out;
  }

  /* ── links ──────────────────────────────────────────────────────────── */
  function links(v, ids) {
    var found = [];
    list(v).forEach(function (item) {
      if (item && typeof item === "object") item = text(item);
      String(item).split(/[;；\n]/).forEach(function (part) {
        var from = 0, re = /→\s*([a-z0-9][a-z0-9-]*)/g, m;
        while ((m = re.exec(part))) if (ids[m[1]]) {
          found.push({ to: m[1], when: part.slice(from, m.index).replace(/^[\s,，]+|[\s:：,，]+$/g, "") });
          from = re.lastIndex;
        }
      });
    });
    return found;
  }

  /* ── plan ───────────────────────────────────────────────────────────── */
  function plan(data) {
    var ids = {}, steps = [];
    data.milestones.forEach(function (m) { (m.steps || []).forEach(function (s) {
      var f = s.fields || {}, d = text(f.description);
      var name = text(s.title || f.title) || (/[\u3040-\u30ff\u4e00-\u9fff]/.test(d) ? d.split(/[，。；：！？,;]/)[0]
        : s.id.charAt(0).toUpperCase() + s.id.slice(1).replace(/-/g, " "));
      var v = isOn(f.emotionValence) ? Number(f.emotionValence) : NaN;
      var step = { id: s.id, no: steps.length + 1, title: name, fields: f, sources: s.sources || {},
        mot: isOn(f.momentOfTruth), valence: isNaN(v) ? null : Math.max(-2, Math.min(2, v)),
        priority: { "must-fix": 0, "should-fix": 1, "nice-to-have": 2 }[String(f.priority || "").trim()] };
      if (step.priority === undefined) step.priority = 3;
      ids[s.id] = step; steps.push(step);
    }); });

    /* How each step is reached. A plain `next` makes it an ordinary step;
       otherwise the condition that leads to it is shown with it. */
    var edges = [], into = {};
    function edge(a, b, kind, when) { edges.push({ from: a.id, to: b, kind: kind }); (into[b] = into[b] || []).push({ kind: kind, when: when, from: a }); }
    steps.forEach(function (s) {
      var next = links(s.fields.next, ids), one = next.length === 1 && !next[0].when;
      next.forEach(function (l) { edge(s, l.to, one ? "next" : "if", l.when); });
      links(s.fields.branchCondition, ids).forEach(function (l) {
        if (!next.some(function (n) { return n.to === l.to; })) edge(s, l.to, "if", l.when); });
      links(s.fields.recoveryPath, ids).forEach(function (l) { edge(s, l.to, "fail", ""); });
      var par = links(s.fields.parallelPath, ids);
      par.forEach(function (l) { ids[l.to].parallel = true; });
    });
    steps.forEach(function (s) {
      var i = into[s.id] || [], has = function (k) { return i.filter(function (e) { return e.kind === k; })[0]; };
      var e = has("next") ? null : has("if") || has("fail");
      s.reached = e ? { kind: e.kind, when: e.when, from: e.from.id } : null;
    });

    /* Columns: milestones. A journey with one milestone uses its steps instead. */
    var ms = data.milestones.filter(function (m) { return (m.steps || []).length; });
    var bySteps = ms.length === 1;
    var columns = bySteps ? steps.map(function (s) { return { title: s.title, steps: [s] }; })
      : ms.map(function (m) { return { title: m.title, description: m.description, steps: m.steps.map(function (s) { return ids[s.id]; }) }; });

    /* Who speaks first in a cell: the moment of truth, then priority, then the
       lowest emotion, then the order of the journey. */
    function lead(list) {
      return list.slice().sort(function (a, b) {
        return (b.mot - a.mot) || (a.priority - b.priority) ||
          ((a.valence === null ? 9 : a.valence) - (b.valence === null ? 9 : b.valence)) || (a.no - b.no);
      });
    }
    function entriesOf(s, row) {
      if (row.key === "momentOfTruth") return s.mot ? [{ step: s, field: "momentOfTruth", text: text(s.fields.momentOfTruth).replace(/^(true|yes)$/i, "") }] : [];
      if (row.key === "time") {
        var t = row.fields.filter(function (k) { return isOn(s.fields[k]); }).map(function (k) { return { step: s, field: k, text: text(s.fields[k]), size: span(text(s.fields[k])) }; });
        return t.sort(function (a, b) { return b.size - a.size; }).slice(0, 1);
      }
      for (var k of row.fields) {            // the first of the row's fields the step has
        var got = list(s.fields[k]).map(text).filter(Boolean);
        if (k === "systems" && got.length) got = [got.join(", ")];
        if (got.length) return got.map(function (x) { return { step: s, field: k, text: x }; });
      }
      return [];
    }
    function cell(col, row) {
      var all;
      if (row.key === "touchpoint") {        // each place once, in journey order
        var seen = {};
        all = [].concat.apply([], col.steps.map(function (s) { return entriesOf(s, row); })).filter(function (e) { return seen[e.text] ? false : (seen[e.text] = true); });
        var keep = lead(all.map(function (e) { return e.step; })).slice(0, row.max);
        var show = all.filter(function (e) { return keep.indexOf(e.step) >= 0; }).slice(0, row.max);
        return { show: show, rest: all.filter(function (e) { return show.indexOf(e) < 0; }) };
      }
      var order = row.key === "momentOfTruth" ? col.steps : lead(col.steps);
      var per = order.map(function (s) { return entriesOf(s, row); }).filter(function (e) { return e.length; });
      if (row.key === "time") per.sort(function (a, b) { return b[0].size - a[0].size; });
      // one line per step first; a step's second and third lines wait behind "more"
      var first = per.map(function (e) { return e[0]; }), others = [].concat.apply([], per.map(function (e) { return e.slice(1); }));
      if (first.length < row.max) { others = first.concat(others); first = others.splice(0, row.max); }
      if (row.key === "emotion" && curve) { first = first.slice(0, row.max); others = []; }
      return { show: first.slice(0, row.max), rest: first.slice(row.max).concat(others) };
    }

    var withValence = steps.filter(function (s) { return s.valence !== null; }).length;
    var curve = withValence >= 3 && withValence * 2 >= steps.length;
    function hasData(row) {
      if (row.key === "steps") return true;
      if (row.key === "emotion" && curve) return true;
      return steps.some(function (s) { return entriesOf(s, row).length; });
    }
    var rows;
    if (data.rows && data.rows.length) {
      rows = data.rows.map(function (k) { return ROWS.filter(function (r) { return r.key === k; })[0] || { key: k, fields: [k], max: 2 }; });
      [1, 0].forEach(function (i) {          // never without the steps and the moments of truth
        if (rows.indexOf(ROWS[i]) < 0 && hasData(ROWS[i])) rows.unshift(ROWS[i]); });
    } else {
      var on = ROWS.filter(function (r) { return r.core && hasData(r); });
      EXTRA_ORDER.forEach(function (k) {
        var r = ROWS.filter(function (x) { return x.key === k; })[0];
        if (on.length < ROWS_WANTED && hasData(r)) on.push(r);
      });
      rows = ROWS.filter(function (r) { return on.indexOf(r) >= 0; });
    }
    /* A journey that writes no links at all is a line, in file order. */
    if (!edges.length) steps.forEach(function (s, i) { if (i) edges.push({ from: steps[i - 1].id, to: s.id, kind: "next" }); });
    steps.forEach(function (s, i) {
      s.milestone = data.milestones.filter(function (m) { return (m.steps || []).some(function (x) { return x.id === s.id; }); })[0];
      var out = edges.filter(function (e) { return e.from === s.id; });
      s.ending = isOn(s.fields.exitPoint) && !out.length || (!out.length && i === steps.length - 1);
      s.stuck = !out.length && !s.ending && !links(s.fields.recoveryPath, ids).length;
      s.time = time(s, data.personas || []);
    });
    var path = mainPath(steps, edges);
    steps.forEach(function (s) { s.main = path.indexOf(s) >= 0; });
    return {
      path: path, lead: lead,
      /* One cell for any field: the same choice a table cell makes, with its own number of lines. */
      cell: function (col, key, max) { var r = ROWS.filter(function (x) { return x.key === key; })[0] || { fields: [key], max: 2 }; return cell(col, { key: key, fields: r.fields, max: max || r.max }); },
      has: function (key) { return hasData(ROWS.filter(function (x) { return x.key === key; })[0] || { key: key, fields: [key] }); },
      bySteps: bySteps, band: bySteps ? ms[0] : null, steps: steps, columns: columns, edges: edges, curve: curve,
      rows: rows.map(function (r) { return { key: r.key, cells: r.key === "steps" && !bySteps ? null : columns.map(function (c) { return cell(c, r); }) }; })
    };
  }

  /* The same as one number, to put the longest first: no stated end comes before all. */
  function span(s) { var t = seconds(s); return !t ? 0 : t.open ? 1e12 : t.size; }
  /* ── how long ───────────────────────────────────────────────────────────
     Seconds, read from the words of a time field. A range counts at its upper
     end; "several" and "a few" count as 3, a bare plural ("weeks") as 2. Text
     with no length in it gives null: never a guess. `open` marks a time with no
     stated end ("often indefinite"). */
  var CJK = { "一": 1, "二": 2, "两": 2, "兩": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10, "半": .5, "数": 3, "數": 3, "几": 3, "幾": 3 };
  var UNITS = [[31536000, "years?|yrs?|ans?|années?", "年"], [2592000, "months?|mois", "个月|個月|ヶ月|か月"], [604800, "weeks?|wks?|semaines?", "周|星期|週間|週"],
    [86400, "days?|jours?", "天|日間|日"], [3600, "hours?|hrs?|h|heures?", "个小时|小时|小時|時間"], [60, "minutes?|mins?", "分钟|分鐘|分"], [1, "seconds?|secs?|s|secondes?", "秒钟|秒"]];
  function seconds(s) {
    s = String(s); var best = 0, m;
    UNITS.forEach(function (u) {
      var latin = new RegExp("(?:(\\d+(?:[.,]\\d+)?)\\s*-?\\s*|\\b(several|a few|few|quelques|plusieurs|half an?|une?|an?|one|two|three|deux|trois)\\s+)?(?:(?:business|working|calendar|more)\\s+)?(?<![a-zà-ÿ])(" + u[1] + ")(?![a-zà-ÿ])", "gi");
      while ((m = latin.exec(s))) {
        var w = (m[2] || "").toLowerCase(), bare = !m[1] && !w;
        if (bare && !/^(years|months|weeks|days|hours|minutes|seconds|années|mois|semaines|jours|heures|secondes)$/i.test(m[3])) continue;
        best = Math.max(best, u[0] * (m[1] ? Number(m[1].replace(",", ".")) : /half/.test(w) ? .5 : /^(two|deux)$/.test(w) ? 2 : /^(several|a few|few|quelques|plusieurs|three|trois)$/.test(w) ? 3 : w ? 1 : 2));
      }
      var cjk = new RegExp("(\\d+(?:\\.\\d+)?|[一二两兩三四五六七八九十半数數几幾])\\s*(?:" + u[2] + ")", "g");
      while ((m = cjk.exec(s))) best = Math.max(best, u[0] * (CJK[m[1]] || Number(m[1]) || 0));
    });
    var open = /indefinit|never|unlimited|no end|ongoing|无限|无期限|一直|不定|無期限|いつまでも|indéfini|jamais/i.test(s);
    return best || open ? { size: best, open: open } : null;
  }
  /* A step's time: `duration` is the whole of it, `waitTime` the part spent
     waiting; the whole is the longer of the two. What is not waiting is somebody
     acting, or a machine when everyone in the step is a system. On a step that
     ends the journey, "two weeks after applying" says when, not how long. */
  function time(step, personas) {
    var d = isOn(step.fields.duration) ? seconds(text(step.fields.duration)) : null, w = isOn(step.fields.waitTime) ? seconds(text(step.fields.waitTime)) : null;
    if (step.ending && /\b(after|of|since|après)\b|后|後/i.test(text(step.fields.duration))) d = null;
    var texts = ["waitTime", "duration"].filter(function (k) { return isOn(step.fields[k]) && !/^0+$/.test(text(step.fields[k])); }).map(function (k) { return { field: k, text: text(step.fields[k]) }; });
    var wait = w ? w.size : 0, all = Math.max(wait, d ? d.size : 0), who = list(step.fields.persona).map(text);
    var machine = who.length > 0 && who.every(function (n) { return personas.some(function (p) { return p.name === n && p.type === "system"; }); });
    return { texts: texts, total: all, wait: wait, act: all - wait, machine: machine, open: !!(d && d.open || w && w.open), read: all > 0 };
  }

  /* ── the main path ──────────────────────────────────────────────────────
     Through a journey that branches: the way on that passes the most moments of
     truth; then the longest; then the one written first. Links back to an
     earlier step and recoveries are not followed. */
  function mainPath(steps, edges) {
    var by = {}, best = {}; steps.forEach(function (s) { by[s.id] = s; });
    steps.slice().reverse().forEach(function (s) {
      var pick = null;
      edges.forEach(function (e) {
        if (e.from !== s.id || e.kind === "fail" || by[e.to].no <= s.no) return;
        var b = best[e.to]; if (!pick || b.mots > pick.mots || (b.mots === pick.mots && b.steps.length > pick.steps.length)) pick = b;
      });
      best[s.id] = { mots: (s.mot ? 1 : 0) + (pick ? pick.mots : 0), steps: [s].concat(pick ? pick.steps : []) };
    });
    return steps.length ? best[steps[0].id].steps : [];
  }

  /* ── mediums ────────────────────────────────────────────────────────────
     Which layouts work in which medium. `web` always does. */
  var MEDIUMS = {
    "journey-map": ["slide", "doc", "print", "share"], "storyboard": ["slide", "doc", "print", "share"],
    "classic-timeline": ["slide", "doc", "print", "share"], "folded-timeline": ["slide", "print"],
    "duration-timeline": ["slide", "doc", "print", "share"], "time-to-scale": ["slide", "doc", "print", "share"],
    "flow-graph": ["slide", "doc", "print", "share"], "coverage-xray": ["print"]
  };
  /* Columns for a page of fixed size: when there are more than fit, the ones with
     a moment of truth stay, then the lowest emotion; the order does not change. */
  function fit(map, max) {
    if (map.columns.length <= max) return { columns: map.columns, left: 0 };
    var first = map.columns.map(function (c) { return map.lead(c.steps)[0]; }), keep = map.lead(first).slice(0, max);
    return { columns: map.columns.filter(function (c, i) { return keep.indexOf(first[i]) >= 0; }), left: map.columns.length - max };
  }

  /* The icon for a touchpoint's text, from the words each icon answers to: the word
     that comes first, at the same place the longest. No word, no icon. */
  function icon(s, set) {
    var best = null; s = String(s).toLowerCase();
    set.forEach(function (i) { i.words.forEach(function (w) {
      var at = -1;
      if (/[\u3040-\u30ff\u4e00-\u9fff]/.test(w)) at = s.indexOf(w);
      else {
        var m = new RegExp("(^|[^a-z0-9à-ÿ])" + w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "(?:s|es)?(?![a-z0-9à-ÿ])").exec(s);
        if (m) at = m.index + m[1].length;
      }
      if (at >= 0 && (!best || at < best.at || (at === best.at && w.length > best.size))) best = { id: i.id, at: at, size: w.length };
    }); });
    return best && best.id;
  }
  return { plan: plan, icon: icon, shorten: shorten, links: links, text: text, span: span, seconds: seconds, fit: fit, isOn: isOn, MEDIUMS: MEDIUMS };
})();
if (typeof module !== "undefined") module.exports = JourneyMap;

/* ==========================================================================
   The page: words, marks, frame and step panel, the same for every layout.
   A layout calls JourneyPage.draw("its-name", function (p) { return html; }).
   ========================================================================== */
if (typeof document !== "undefined") var JourneyPage = (function () {
  var root = document.documentElement, data = JSON.parse(document.getElementById("journey").textContent), map = JourneyMap.plan(data);
  var lang = (root.lang || "en").slice(0, 2).toLowerCase();
  var WORDS = {
    en: { steps: "Steps", happens: "What happens", momentOfTruth: "Moment of truth", thinking: "Thoughts", touchpoint: "Touchpoints", emotion: "Emotion", time: "Time", metric: "Numbers", painPoint: "Pain points", failureMode: "What can go wrong", backstage: "Behind the scenes", opportunity: "Opportunities", evidence: "Evidence",
      if: "If ", fail: "If that fails", branch: "On one branch", parallel: "At the same time", waitTime: "Wait: ", more: "+{n} more", less: "Show fewer", none: "Not recorded", source: "Source: ", scale: "+2 good\n−2 bad", gap: "? not recorded", legendNo: "Numbers are step numbers", legendDash: "Dashed: only on some paths", click: "Select a step for its full record", count: "{s} steps", updated: "Updated {d}", close: "Close",
      noSource: "No field in this journey names a source", pos: "Good", neg: "Bad", neu: "Neutral", left: "Milestones not shown: {n}", leftSteps: "Steps not shown: {n}", notHere: "This layout is not made for this medium, so it is shown as a web page.",
      acting: "Someone is acting", machine: "A machine is working", waiting: "Waiting", unread: "No length recorded", open: "or more", mainOnly: "Main path only: {a} of {b} steps", whole: "The whole journey, to scale", magnified: "The {n} shortest parts of the strip above, magnified ({t})", waitShare: "waiting, out of {t} in all", log: "Not to scale: each line is several times longer than the one before", linear: "Bars are to scale", ends: "Ends here", stuck: "No way on is recorded", system: "Done by a system", back: "back to", leaves: "Leaves the main path", offMain: "Not on the main path", reads: "How the times were read", upper: "Ranges count at their upper end",
      filled: "{a} of {b} categories have data", withSource: "{a} of {b} values name a source", emptyCats: "Nothing recorded for:", shade: "The stronger the shade, the more fields are filled", corner: "Corner: a value names its source" },
    zh: { steps: "步骤", happens: "发生了什么", momentOfTruth: "关键时刻", thinking: "想法", touchpoint: "触点", emotion: "情绪", time: "耗时", metric: "数据", painPoint: "痛点", failureMode: "可能出错", backstage: "幕后", opportunity: "机会点", evidence: "依据",
      if: "如果：", fail: "如果没成功", branch: "其中一条分支", parallel: "同时进行", waitTime: "等待：", more: "还有 {n} 条", less: "收起", none: "未记录", source: "来源：", scale: "+2 好\n−2 差", gap: "? 未记录", legendNo: "数字是步骤编号", legendDash: "虚线：只有部分路径会走", click: "点步骤看完整记录", count: "{s} 个步骤", updated: "更新于 {d}", close: "关闭",
      noSource: "这份旅程没有任何字段写明来源", pos: "好", neg: "差", neu: "一般", left: "另有 {n} 个阶段未画出", leftSteps: "另有 {n} 个步骤未画出", notHere: "这种布局不适合这种输出形式，已按网页显示。",
      acting: "有人在操作", machine: "机器在处理", waiting: "等待", unread: "没有记录时长", open: "或更久", mainOnly: "只画主路径：{b} 步中的 {a} 步", whole: "整段旅程，按真实比例", magnified: "上面最短的 {n} 段，放大（共 {t}）", waitShare: "在等待，全程共 {t}", log: "不按真实比例：每条竖线比前一条长好几倍", linear: "条长按真实比例", ends: "到此结束", stuck: "没有记录下一步", system: "由系统完成", back: "回到", leaves: "离开主路径", offMain: "不在主路径上", reads: "时长是怎么读出来的", upper: "范围按上限计",
      filled: "{b} 类信息里有 {a} 类有数据", withSource: "{b} 个值里有 {a} 个写明来源", emptyCats: "完全没有记录：", shade: "颜色越重，填的字段越多", corner: "角标：有值写明了来源" },
    ja: { steps: "ステップ", happens: "できごと", momentOfTruth: "真実の瞬間", thinking: "思考", touchpoint: "タッチポイント", emotion: "感情", time: "所要時間", metric: "数値", painPoint: "ペインポイント", failureMode: "起こりうる失敗", backstage: "舞台裏", opportunity: "機会", evidence: "根拠",
      if: "条件：", fail: "うまくいかない場合", branch: "分岐のひとつ", parallel: "同時に進行", waitTime: "待ち：", more: "ほか {n} 件", less: "閉じる", none: "記録なし", source: "出典：", scale: "+2 良い\n−2 悪い", gap: "? 記録なし", legendNo: "数字はステップ番号", legendDash: "破線：一部の経路のみ", click: "ステップを選ぶと全項目を表示", count: "{s} ステップ", updated: "更新 {d}", close: "閉じる",
      noSource: "出典が書かれた項目はありません", pos: "良い", neg: "悪い", neu: "普通", left: "ほか {n} 段階は省略", leftSteps: "ほか {n} ステップは省略", notHere: "このレイアウトはこの出力形式に向かないため、ウェブページとして表示しています。",
      acting: "人が操作", machine: "機械が処理", waiting: "待ち", unread: "時間の記録なし", open: "以上", mainOnly: "主な経路のみ：{b} ステップ中 {a}", whole: "ジャーニー全体（実際の比率）", magnified: "上の帯で最も短い {n} 区間を拡大（計 {t}）", waitShare: "が待ち時間（全体 {t}）", log: "実際の比率ではない：目盛りごとに数倍長くなる", linear: "長さは実際の比率", ends: "ここで終了", stuck: "次の記録なし", system: "システムが実行", back: "戻る先：", leaves: "主な経路から外れる", offMain: "主な経路の外", reads: "時間の読み取り方", upper: "範囲は上限で計算",
      filled: "{b} 分類中 {a} 分類にデータあり", withSource: "{b} 件中 {a} 件に出典あり", emptyCats: "記録のない分類：", shade: "色が強いほど記入項目が多い", corner: "角の印：出典のある値" },
    fr: { steps: "Étapes", happens: "Ce qui se passe", momentOfTruth: "Moment de vérité", thinking: "Pensées", touchpoint: "Points de contact", emotion: "Émotion", time: "Durée", metric: "Chiffres", painPoint: "Points de friction", failureMode: "Ce qui peut échouer", backstage: "En coulisses", opportunity: "Opportunités", evidence: "Preuves",
      if: "Si : ", fail: "En cas d’échec", branch: "Sur une branche", parallel: "En même temps", waitTime: "Attente : ", more: "+{n} autres", less: "Réduire", none: "Non renseigné", source: "Source : ", scale: "+2 bien\n−2 mal", gap: "? non renseigné", legendNo: "Les chiffres sont les numéros d’étape", legendDash: "Pointillés : certains parcours seulement", click: "Choisir une étape pour tout voir", count: "{s} étapes", updated: "Mis à jour le {d}", close: "Fermer",
      noSource: "Aucun champ n’indique de source", pos: "Bien", neg: "Mal", neu: "Neutre", left: "Phases non affichées : {n}", leftSteps: "Étapes non affichées : {n}", notHere: "Cette disposition ne convient pas à ce support ; elle est affichée en page web.",
      acting: "Quelqu’un agit", machine: "Une machine traite", waiting: "Attente", unread: "Durée non renseignée", open: "ou plus", mainOnly: "Parcours principal : {a} étapes sur {b}", whole: "Tout le parcours, à l’échelle", magnified: "Les {n} parties les plus courtes, agrandies ({t})", waitShare: "d’attente, sur {t} au total", log: "Pas à l’échelle : chaque trait vaut plusieurs fois le précédent", linear: "Barres à l’échelle", ends: "Fin", stuck: "Aucune suite renseignée", system: "Fait par un système", back: "retour à", leaves: "Quitte le parcours principal", offMain: "Hors du parcours principal", reads: "Comment les durées ont été lues", upper: "Les fourchettes comptent à leur maximum",
      filled: "{a} catégories sur {b} contiennent des données", withSource: "{a} valeurs sur {b} citent une source", emptyCats: "Rien de renseigné pour :", shade: "Plus la teinte est forte, plus il y a de champs", corner: "Coin : une valeur cite sa source" }
  };
  var W = WORDS[lang] || WORDS.en, labels = data.labels || {};
  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return "&#" + c.charCodeAt(0) + ";"; }); }
  function say(k, o) { return W[k].replace(/\{(\w)\}/g, function (all, n) { return o[n]; }); }
  function fieldLabel(k) { return labels[k] || (W[k] && k !== "waitTime" ? W[k] : k.replace(/^[a-z]+_/, "").replace(/([A-Z])/g, " $1").toLowerCase().replace(/^./, function (c) { return c.toUpperCase(); })); }
  var DOT = '<span class="mot" role="img" aria-label="' + esc(W.momentOfTruth) + '"></span>';

  /* Icons: whatever `journey.sh theme --init` put in this file; without them, text only. */
  var ICONS = [].map.call(document.querySelectorAll("symbol[data-words]"), function (s) { return { id: s.id, words: s.getAttribute("data-words").split("|").filter(Boolean) }; });
  function svg(id, title) { return '<svg class="journey-icon"' + (title ? ' role="img" aria-label="' + esc(title) + '"><title>' + esc(title) + '</title>' : ' aria-hidden="true">') + '<use href="#' + esc(id) + '"/></svg>'; }
  function iconFor(t) { var id = JourneyMap.icon(t, ICONS); return id ? svg(id) : ""; }
  function sign(name, title) { return document.getElementById("icon-" + name) ? svg("icon-" + name, title) : ""; }   // a fixed icon, by name

  var byId = {}; map.steps.forEach(function (s) { byId[s.id] = s; });
  function reached(s) {
    var r = s.reached;
    if (r) return r.kind === "fail" ? W.fail : r.when ? (/^(if |when |unless |si |如果|若|当)/i.test(r.when) ? r.when : W.if + r.when) : W.branch;
    return s.parallel ? W.parallel : "";
  }
  function mood(v) { return '<span class="dot ' + (v === null ? "gap" : v > 0 ? "pos" : v < 0 ? "neg" : "neu") + '" role="img" aria-label="' + esc(v === null ? W.none : (v > 0 ? W.pos : v < 0 ? W.neg : W.neu)) + '"></span>'; }
  function name(s) { return '<a class="link" href="#' + esc(s.id) + '" data-step="' + esc(s.id) + '">' + esc(s.title) + '</a>'; }
  /* Seconds as words, in the page's language. */
  function howLong(n) {
    var U = [["year", 31536000], ["month", 2592000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60], ["second", 1]], u = U.filter(function (x) { return n >= x[1] * .995 && !(x[1] > 604800 && n < x[1] * 3 && Math.abs(n / x[1] - Math.round(n / x[1])) > .05); })[0] || U[6], x = n / u[1];
    x = x < 10 ? Math.round(x * 10) / 10 : Math.round(x);
    try { return new Intl.NumberFormat(root.lang || "en", { style: "unit", unit: u[0], unitDisplay: "long", maximumFractionDigits: 1 }).format(x); } catch (e) { return x + " " + u[0]; }
  }
  /* A step's time as written in the journey: the wait first when it is the longer. */
  function timeText(s) {
    var t = s.time.texts.map(function (x) { return { field: x.field, text: x.text, size: JourneyMap.span(x.text) }; }).sort(function (a, b) { return b.size - a.size; })[0];
    return t ? (t.field === "waitTime" ? W.waitTime : "") + JourneyMap.shorten(t.text) : "";
  }
  function took(s) { var t = timeText(s); return t ? '<p class="took">' + sign(t.indexOf(W.waitTime) ? "time" : "wait") + '<span>' + esc(t) + '</span></p>' : ""; }

  var medium = root.getAttribute("data-medium") || "web", main = document.getElementById("map"), after = [];
  function frame(body, o) {
    o = o || {};
    var people = (data.personas || []).filter(function (x) { return x.type === "primary"; }); if (!people.length) people = (data.personas || []).slice(0, 1);
    var who = people.map(function (x) { return '<b>' + esc(x.name) + '</b>' + (x.role ? " · " + esc(x.role) : ""); }).join("; ");
    var legend = (map.steps.some(function (s) { return s.mot; }) && o.dot !== false ? [DOT + esc(W.momentOfTruth)] : []).concat(o.legend || []);
    var web = medium === "web" || medium === "print", title = web ? data.title : data.conclusion || data.title;
    var foot = '<footer class="foot">' + legend.concat(o.note || [], medium === "web" ? esc(W.click) : []).map(function (x) { return '<span>' + x + '</span>'; }).join("") + '</footer>';
    if (medium === "doc") return '<figure><div class="body">' + body + '</div>' + foot + '<figcaption>' + (data.figure ? '<b>' + esc(data.figure) + '</b> ' : "") + esc(title) + '</figcaption></figure>';
    return '<header class="head"><h1>' + esc(title) + '</h1><p>' + who + (web || !data.conclusion ? "" : " · " + esc(data.title)) + '</p>' +
      (web ? '<p>' + esc(say("count", { s: map.steps.length })) + (data.updated ? " · " + esc(say("updated", { d: data.updated })) : "") + '</p>' : "") + '</header><div class="body">' + body + '</div>' + foot;
  }

  /* On a page of fixed size nothing may run over: parts marked data-drop go first,
     from the end; if that is not enough, the picture gets a little smaller. */
  function settle() {
    var fixed = medium === "slide" || medium === "share", b = main.querySelector(".body"); if (!fixed || !b) return;
    main.style.zoom = ""; var over = function () { return b.scrollHeight > b.clientHeight + 1; }, drops = [].slice.call(b.querySelectorAll("[data-drop]"));
    while (over() && drops.length) { var d = drops.pop(); d.remove(); }
    if (over()) { var k = Math.max(.6, b.clientHeight / b.scrollHeight); [].forEach.call(b.children, function (c) { c.style.zoom = k; }); }
    after.forEach(function (f) { f(); });
    main.style.zoom = Math.min(1, (innerWidth - 32) / main.offsetWidth);
  }

  /* A step's full record. */
  var dialog = document.getElementById("detail");
  function value(v) {
    if (v && typeof v === "object" && !Array.isArray(v)) return Object.keys(v).map(function (k) { return '<p><span class="ev">' + esc(fieldLabel(k)) + ':</span> ' + esc(JourneyMap.text(v[k])) + '</p>'; }).join("");
    if (Array.isArray(v)) return v.map(value).join("");
    return '<p>' + esc(v === true ? "✓" : v).replace(/→ ?([a-z0-9][a-z0-9-]*)/g, function (all, id) { return byId[id] ? "→ " + byId[id].no + " " + esc(byId[id].title) : all; }) + '</p>';
  }
  function show(id) {
    var s = byId[id]; if (!s || medium !== "web") return;
    dialog.innerHTML = '<button class="close">' + esc(W.close) + '</button><h2 id="detail-title">' + s.no + " " + esc(s.title) + (s.mot ? " " + DOT : "") + '</h2><p class="lead">' + esc(JourneyMap.text(s.fields.description)) + '</p><dl>' +
      Object.keys(s.fields).filter(function (k) { return k !== "description" && k !== "title"; }).map(function (k) {
        return '<dt>' + esc(fieldLabel(k)) + '</dt><dd>' + value(s.fields[k]) + (s.sources[k] ? '<p class="ev">' + esc(W.source + s.sources[k]) + '</p>' : "") + '</dd>'; }).join("") + '</dl>';
    dialog.showModal();
  }
  document.addEventListener("click", function (e) {
    var step = e.target.closest("[data-step]");
    if (step) { e.preventDefault(); show(step.getAttribute("data-step")); } else if (e.target === dialog || e.target.closest(".close")) dialog.close();
  });

  return {
    data: data, map: map, W: W, labels: labels, byId: byId, DOT: DOT, esc: esc, say: say, fieldLabel: fieldLabel, svg: svg, iconFor: iconFor, sign: sign, reached: reached, mood: mood, name: name,
    howLong: howLong, timeText: timeText, took: took, main: main, frame: frame,
    get medium() { return medium; },
    /* Draws the page. `redraw` runs once the page has its size, and again when that changes. */
    draw: function (layout, body, redraw) {
      var known = JourneyMap.MEDIUMS[layout] || [], notice = "";
      if (medium !== "web" && known.indexOf(medium) < 0) { medium = "web"; root.setAttribute("data-medium", "web"); notice = '<p class="notice" role="note">' + esc(W.notHere) + '</p>'; }
      main.innerHTML = notice + body(this);
      if (redraw) { after.push(redraw); redraw(); }
      settle();
      if (redraw && window.ResizeObserver) new ResizeObserver(redraw).observe(main);
      if (redraw && document.fonts) document.fonts.ready.then(redraw);
      // a page printed straight from the browser goes on A3: give it that width first
      if (medium === "web") {
        window.addEventListener("beforeprint", function () { main.style.width = "1496px"; if (redraw) redraw(); });
        window.addEventListener("afterprint", function () { main.style.width = ""; if (redraw) redraw(); });
      }
      if (medium !== "web") window.addEventListener("resize", function () { if (medium !== "print") main.style.zoom = Math.min(1, (innerWidth - 32) / main.offsetWidth); });
    }
  };
})();
