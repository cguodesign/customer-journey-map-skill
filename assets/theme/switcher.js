/* ==========================================================================
   switcher.js — the colour and font control every rendering carries.

   Colour and font are two separate choices, so there are two menus. The lists
   are not written here: `journey.sh theme` fills COLORS and FONTS below from
   assets/theme/presets/ and assets/theme/fonts/ when it installs this file, so
   the menus always offer exactly what the skill ships.

   Mechanism: a choice is written as INLINE custom properties on <html>. Element
   style beats every stylesheet rule, so this sidesteps the specificity fight
   between a :root override and the token file's dark blocks entirely (see
   journey-tokens.css § OVERRIDING TIER 1). data-theme still selects which of
   the shipped palettes derives underneath. Going back to the file's own colour
   or font only removes the inline properties.
   ========================================================================== */
(function () {
  var root = document.documentElement;
  var COLORS = {/*colors*/};
  var FONTS = {/*fonts*/};
  var DEFAULTS = {/*defaults*/};

  var lang = (root.lang || "en").slice(0, 2).toLowerCase();
  var NAMES = lang === "zh" ? {
    color: "配色", font: "字体", light: "默认", dark: "默认（深色）", custom: "自定义",
    paper: "纸白", blueprint: "蓝图", contrast: "高对比", graphite: "石墨", midnight: "午夜", cyanotype: "晒图",
    sans: "黑体", serif: "衬线", rounded: "圆体", condensed: "窄体"
  } : lang === "ja" ? {
    color: "配色", font: "書体", light: "標準", dark: "標準（ダーク）", custom: "カスタム",
    paper: "ペーパー", blueprint: "ブループリント", contrast: "ハイコントラスト", graphite: "グラファイト", midnight: "ミッドナイト", cyanotype: "青写真",
    sans: "ゴシック", serif: "明朝", rounded: "丸ゴシック", condensed: "コンデンス"
  } : lang === "fr" ? {
    color: "Couleur", font: "Police", light: "Par défaut", dark: "Par défaut (sombre)", custom: "Personnalisé",
    paper: "Papier", blueprint: "Plan", contrast: "Contraste élevé", graphite: "Graphite", midnight: "Minuit", cyanotype: "Cyanotype",
    sans: "Sans empattement", serif: "Avec empattements", rounded: "Arrondie", condensed: "Étroite"
  } : { color: "Color", font: "Font", light: "Default", dark: "Default (dark)", custom: "Custom", contrast: "High contrast" };
  function label(k) { return NAMES[k] || k.charAt(0).toUpperCase() + k.slice(1).replace(/-/g, " "); }

  /* What the file itself was given: a named colour, custom seeds, or nothing. */
  var own = {
    color: root.getAttribute("data-color") || (root.getAttribute("data-theme") === "dark" ? "dark" : "light"),
    font: root.getAttribute("data-font") || "sans",
    theme: root.getAttribute("data-theme") || "light"
  };
  function colors(mode) { return Object.keys(COLORS).filter(function (k) { return COLORS[k].mode === mode; }); }
  var menus = {
    color: ["light"].concat(colors("light"), "dark", colors("dark")),
    font: Object.keys(FONTS).sort(function (a, b) { return (b === "sans") - (a === "sans"); })
  };
  if (menus.color.indexOf(own.color) < 0) menus.color.unshift(own.color);
  if (!menus.font.length) menus.font = [own.font];

  function put(all, seeds) {
    all.forEach(function (set) { Object.keys(set).forEach(function (k) { root.style.removeProperty(k); }); });
    Object.keys(seeds || {}).forEach(function (k) { root.style.setProperty(k, seeds[k]); });
  }
  function seedsOf(sets) { return Object.keys(sets).map(function (n) { return sets[n].seeds; }); }
  var apply = {
    color: function (name) {
      var c = COLORS[name];
      put(seedsOf(COLORS).concat(DEFAULTS.light || {}), name === own.color ? null : c ? c.seeds : DEFAULTS[name]);
      root.setAttribute("data-theme", name === own.color ? own.theme : c ? c.mode : name);
    },
    font: function (name) {
      put(seedsOf(FONTS), name === own.font ? null : (FONTS[name] || {}).seeds);
      // the file's own font may carry a Japanese stack the chosen one does not have
      if (name !== own.font && !root.style.getPropertyValue("--brand-font-ja")) root.style.setProperty("--brand-font-ja", "initial");
    }
  };

  /* Remembered per page, so a choice made on one map does not repaint the next. */
  function key(kind) { return "journey-" + kind + ":" + location.pathname; }
  function pick(kind, name) {
    apply[kind](name);
    try { sessionStorage.setItem(key(kind), name); } catch (e) {}
  }

  var box = document.createElement("div");
  box.className = "journey-theme-switch";
  box.innerHTML =
    '<style>' +
    '.journey-theme-switch{position:absolute;top:12px;right:16px;z-index:50;display:flex;gap:14px;' +
      'font:400 12px/1.4 var(--font);color:var(--ink-muted)}' +
    '.journey-theme-switch label{display:flex;align-items:center;gap:6px}' +
    '.journey-theme-switch select{font:inherit;color:var(--ink);background:var(--bg);' +
      'border:1px solid var(--line-strong);border-radius:var(--radius-sm);padding:3px 4px}' +
    '.journey-theme-switch select:focus-visible{outline:2px solid var(--accent);outline-offset:1px}' +
    '@media print{.journey-theme-switch{display:none}}' +
    '</style>' +
    ["color", "font"].map(function (kind) {
      return '<label>' + label(kind) + '<select data-kind="' + kind + '">' + menus[kind].map(function (k) {
        return '<option value="' + k + '">' + label(k) + '</option>';
      }).join("") + '</select></label>';
    }).join("");
  box.addEventListener("change", function (e) { pick(e.target.getAttribute("data-kind"), e.target.value); });

  function mount() {
    document.body.appendChild(box);
    ["color", "font"].forEach(function (kind) {
      var saved;
      try { saved = sessionStorage.getItem(key(kind)); } catch (e) {}
      var name = menus[kind].indexOf(saved) < 0 ? own[kind] : saved;
      box.querySelector('[data-kind="' + kind + '"]').value = name;
      apply[kind](name);
    });
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mount);
  else mount();
})();
