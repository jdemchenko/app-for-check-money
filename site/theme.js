(function () {
  var THEME_KEY = "cm-theme";
  var LANG_KEY = "cm-lang";
  var root = document.documentElement;
  root.classList.add("js");

  function isBot() {
    try {
      return /bot|crawl|spider|slurp|bingpreview|facebookexternalhit|embedly|quora link preview|redditbot|ia_archiver|linkedinbot|twitterbot|pinterest|applebot|semrush|ahrefs|yandex|duckduck/i.test(
        navigator.userAgent || ""
      );
    } catch (e) {
      return false;
    }
  }

  function normalizePath(pathname) {
    var p = pathname || "/";
    if (p.endsWith("/index.html")) p = p.slice(0, -10);
    if (p.length > 1 && !p.endsWith("/")) p += "/";
    return p;
  }

  function pageLang(pathname) {
    return /(?:^|\/)en(?:\/|$)/.test(pathname) ? "en" : "ru";
  }

  function mapPath(pathname, target) {
    var p = normalizePath(pathname);
    var ruToEn = {
      "/": "/en/",
      "/privacy/": "/en/privacy/",
      "/support/": "/en/support/",
      "/accessibility/": "/en/accessibility/",
      "/wallet/": "/en/wallet/",
      "/404.html": "/en/404.html"
    };
    var enToRu = {
      "/en/": "/",
      "/en/privacy/": "/privacy/",
      "/en/support/": "/support/",
      "/en/accessibility/": "/accessibility/",
      "/en/wallet/": "/wallet/",
      "/en/404.html": "/404.html"
    };
    if (target === "en") return ruToEn[p] || null;
    if (target === "ru") return enToRu[p] || null;
    return null;
  }

  function preferEnglish(langs) {
    var list = langs && langs.length ? langs : ["en"];
    for (var i = 0; i < list.length; i++) {
      var primary = String(list[i] || "")
        .toLowerCase()
        .split("-")[0];
      if (primary === "ru" || primary === "be" || primary === "uk") return false;
    }
    return true;
  }

  // First-visit language redirect without flash. Skip bots for SEO.
  (function redirectLang() {
    if (isBot()) return;
    var path = normalizePath(location.pathname);
    var current = pageLang(path);
    var saved = null;
    try {
      saved = localStorage.getItem(LANG_KEY);
    } catch (e) {}
    var target = null;
    if (saved === "en" || saved === "ru") {
      target = saved;
    } else {
      var langs = navigator.languages;
      if (!langs || !langs.length) {
        langs = navigator.language ? [navigator.language] : [];
      }
      // Browser preference when known; RU is the fallback.
      target = langs.length && preferEnglish(langs) ? "en" : "ru";
    }
    if (target === current) return;
    var next = mapPath(path, target);
    if (!next || next === path) return;
    location.replace(next);
  })();

  function normalizeTheme(value) {
    if (value === "light" || value === "dark") return value;
    return "auto";
  }

  var THEME_COLOR_LIGHT = "#eef3f1";
  var THEME_COLOR_DARK = "#090e0e";

  function syncThemeColor(mode) {
    var meta = document.querySelector('meta[name="theme-color"][data-cm-dynamic]');
    if (mode === "light" || mode === "dark") {
      if (!meta) {
        meta = document.createElement("meta");
        meta.setAttribute("name", "theme-color");
        meta.setAttribute("data-cm-dynamic", "1");
        document.head.appendChild(meta);
      }
      meta.setAttribute("content", mode === "dark" ? THEME_COLOR_DARK : THEME_COLOR_LIGHT);
    } else if (meta && meta.parentNode) {
      meta.parentNode.removeChild(meta);
    }
  }

  function resolvedTheme(theme) {
    var mode = normalizeTheme(theme == null ? null : theme);
    if (mode === "light" || mode === "dark") return mode;
    try {
      return window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
    } catch (e) {
      return "light";
    }
  }

  function syncThemeToggle(mode) {
    var effective = resolvedTheme(mode);
    document.querySelectorAll("[data-theme-toggle]").forEach(function (btn) {
      var isEn = (document.documentElement.lang || "").toLowerCase().indexOf("en") === 0;
      var label =
        effective === "dark"
          ? isEn
            ? "Switch to light theme"
            : "Переключить на светлую тему"
          : isEn
            ? "Switch to dark theme"
            : "Переключить на тёмную тему";
      btn.setAttribute("aria-label", label);
      btn.setAttribute("aria-pressed", effective === "dark" ? "true" : "false");
    });
  }

  function applyTheme(theme) {
    var mode = normalizeTheme(theme);
    if (mode === "light" || mode === "dark") {
      root.setAttribute("data-theme", mode);
    } else {
      root.removeAttribute("data-theme");
    }
    syncThemeColor(mode);
    syncThemeToggle(mode);
    document.querySelectorAll("[data-theme-choice]").forEach(function (btn) {
      var on = btn.getAttribute("data-theme-choice") === mode;
      btn.setAttribute("aria-pressed", on ? "true" : "false");
    });
  }

  var savedTheme = null;
  try {
    savedTheme = localStorage.getItem(THEME_KEY);
  } catch (e) {}
  applyTheme(savedTheme);

  window.CheckMoneyPrefs = {
    THEME_KEY: THEME_KEY,
    LANG_KEY: LANG_KEY,
    applyTheme: applyTheme,
    normalizeTheme: normalizeTheme,
    resolvedTheme: function () {
      return resolvedTheme(this.getTheme());
    },
    mapPath: mapPath,
    pageLang: pageLang,
    normalizePath: normalizePath,
    getTheme: function () {
      try {
        return normalizeTheme(localStorage.getItem(THEME_KEY));
      } catch (e) {
        return "auto";
      }
    },
    setTheme: function (theme) {
      var mode = normalizeTheme(theme);
      try {
        if (mode === "auto") localStorage.removeItem(THEME_KEY);
        else localStorage.setItem(THEME_KEY, mode);
      } catch (e) {}
      applyTheme(mode);
    },
    toggleTheme: function () {
      var next = resolvedTheme(this.getTheme()) === "dark" ? "light" : "dark";
      this.setTheme(next);
    },
    setLang: function (lang) {
      if (lang !== "en" && lang !== "ru") return;
      try {
        localStorage.setItem(LANG_KEY, lang);
      } catch (e) {}
      var next = mapPath(location.pathname, lang);
      if (next && next !== normalizePath(location.pathname)) {
        location.assign(next);
      }
    }
  };

  // Keep theme in sync if system preference changes while on Auto.
  try {
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", function () {
      if (window.CheckMoneyPrefs.getTheme() === "auto") applyTheme("auto");
    });
  } catch (e) {}
})();
