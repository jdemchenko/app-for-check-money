(function () {
  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  function ready(fn) {
    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", fn);
    } else {
      fn();
    }
  }

  function qs(sel, root) {
    return (root || document).querySelector(sel);
  }

  function qsa(sel, root) {
    return Array.prototype.slice.call((root || document).querySelectorAll(sel));
  }

  function initHeader() {
    var header = qs(".site-header");
    if (!header) return;
    var onScroll = function () {
      header.classList.toggle("is-scrolled", window.scrollY > 8);
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
  }

  function initReveal() {
    var nodes = qsa("[data-reveal]");
    if (!nodes.length) return;

    function showAll() {
      nodes.forEach(function (n) {
        n.classList.add("is-in");
      });
    }

    if (reduce || !("IntersectionObserver" in window)) {
      showAll();
      return;
    }

    var io = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (e) {
          if (e.isIntersecting) {
            e.target.classList.add("is-in");
            io.unobserve(e.target);
          }
        });
      },
      { threshold: 0.08, rootMargin: "0px 0px -4% 0px" }
    );
    nodes.forEach(function (n) {
      io.observe(n);
    });

    window.setTimeout(function () {
      nodes.forEach(function (n) {
        if (!n.classList.contains("is-in")) n.classList.add("is-in");
      });
    }, 1400);
  }

  function initCounters() {
    var nodes = qsa("[data-count]");
    if (!nodes.length) return;

    function animate(el) {
      var target = Number(el.getAttribute("data-count") || "0");
      var suffix = el.getAttribute("data-suffix") || "";
      var prefix = el.getAttribute("data-prefix") || "";
      if (reduce) {
        el.textContent = prefix + target + suffix;
        return;
      }
      var start = 0;
      var dur = 1100;
      var t0 = null;
      function frame(ts) {
        if (!t0) t0 = ts;
        var p = Math.min(1, (ts - t0) / dur);
        var eased = 1 - Math.pow(1 - p, 3);
        var val = Math.round(start + (target - start) * eased);
        el.textContent = prefix + val + suffix;
        if (p < 1) requestAnimationFrame(frame);
      }
      requestAnimationFrame(frame);
    }

    if (!("IntersectionObserver" in window)) {
      nodes.forEach(animate);
      return;
    }
    var io = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (e) {
          if (e.isIntersecting) {
            animate(e.target);
            io.unobserve(e.target);
          }
        });
      },
      { threshold: 0.4 }
    );
    nodes.forEach(function (n) {
      io.observe(n);
    });
  }

  function initFaq() {
    qsa(".faq-item").forEach(function (item) {
      var btn = qs("button", item);
      var panel = qs(".faq-panel", item);
      if (!btn || !panel) return;
      btn.addEventListener("click", function () {
        var open = item.classList.contains("is-open");
        qsa(".faq-item.is-open").forEach(function (other) {
          if (other !== item) {
            other.classList.remove("is-open");
            var ob = qs("button", other);
            var op = qs(".faq-panel", other);
            if (ob) ob.setAttribute("aria-expanded", "false");
            if (op) op.hidden = true;
          }
        });
        item.classList.toggle("is-open", !open);
        btn.setAttribute("aria-expanded", open ? "false" : "true");
        panel.hidden = open;
      });
    });
  }

  function initDemo() {
    var root = qs("[data-demo]");
    if (!root) return;
    var chips = qsa("[data-demo-phrase]", root);
    var out = qs("[data-demo-out]", root);
    var amount = qs("[data-demo-amount]", root);
    var category = qs("[data-demo-category]", root);
    var currency = qs("[data-demo-currency]", root);
    var phraseEl = qs("[data-demo-heard]", root);
    if (!chips.length || !out) return;

    function play(chip) {
      chips.forEach(function (c) {
        c.setAttribute("aria-pressed", c === chip ? "true" : "false");
      });
      var a = chip.getAttribute("data-amount") || "";
      var cat = chip.getAttribute("data-category") || "";
      var cur = chip.getAttribute("data-currency") || "";
      var phrase = chip.textContent.trim();
      if (phraseEl) phraseEl.textContent = phrase;
      if (amount) amount.textContent = a;
      if (category) category.textContent = cat;
      if (currency) currency.textContent = cur;
      out.classList.remove("is-pop");
      void out.offsetWidth;
      out.classList.add("is-pop", "is-visible");
    }

    chips.forEach(function (chip) {
      chip.addEventListener("click", function () {
        play(chip);
      });
    });
    play(chips[0]);
  }

  function initHeroLoop() {
    var stage = qs("[data-hero-stage]");
    if (!stage || reduce) {
      if (stage) stage.classList.add("is-static");
      return;
    }
    var states = ["listen", "parse", "card"];
    var i = 0;
    function tick() {
      stage.setAttribute("data-state", states[i % states.length]);
      i += 1;
    }
    tick();
    setInterval(tick, 2200);
  }

  function initParallax() {
    if (reduce) return;
    var layers = qsa("[data-parallax]");
    if (!layers.length) return;
    var onMove = function (e) {
      var x = (e.clientX / window.innerWidth - 0.5) * 2;
      var y = (e.clientY / window.innerHeight - 0.5) * 2;
      layers.forEach(function (el) {
        var depth = Number(el.getAttribute("data-parallax") || "8");
        el.style.transform =
          "translate3d(" + (x * depth).toFixed(2) + "px," + (y * depth).toFixed(2) + "px,0)";
      });
    };
    window.addEventListener("pointermove", onMove, { passive: true });
  }

  function initThemeToggle() {
    var prefs = window.CheckMoneyPrefs;
    var btn = qs("#themeToggle");
    if (!prefs || !btn) return;

    function nextTheme(current) {
      if (current === "light") return "dark";
      if (current === "dark") return "auto";
      return "light";
    }

    function labelFor(mode, lang) {
      if (lang === "en") {
        if (mode === "light") return "Theme: light (click for dark)";
        if (mode === "dark") return "Theme: dark (click for auto)";
        return "Theme: auto (click for light)";
      }
      if (mode === "light") return "Тема: светлая (нажмите для тёмной)";
      if (mode === "dark") return "Тема: тёмная (нажмите для авто)";
      return "Тема: авто (нажмите для светлой)";
    }

    function sync() {
      var mode = prefs.getTheme();
      var lang = prefs.pageLang(location.pathname);
      btn.setAttribute("aria-label", labelFor(mode, lang));
      prefs.applyTheme(mode);
    }

    btn.addEventListener("click", function () {
      prefs.setTheme(nextTheme(prefs.getTheme()));
      sync();
    });
    sync();
  }

  function initLangToggle() {
    var prefs = window.CheckMoneyPrefs;
    if (!prefs) return;
    var current = prefs.pageLang(location.pathname);
    qsa("[data-lang]").forEach(function (btn) {
      var lang = btn.getAttribute("data-lang");
      btn.setAttribute("aria-pressed", lang === current ? "true" : "false");
      btn.addEventListener("click", function () {
        prefs.setLang(lang);
      });
    });
  }

  function initMobileMenu() {
    var btn = qs("#menuBtn");
    var menu = qs("#mobileMenu");
    if (!btn || !menu) return;

    function setOpen(open) {
      btn.setAttribute("aria-expanded", open ? "true" : "false");
      menu.classList.toggle("is-open", open);
      menu.hidden = !open;
      document.body.classList.toggle("menu-open", open);
    }

    btn.addEventListener("click", function () {
      setOpen(btn.getAttribute("aria-expanded") !== "true");
    });

    qsa("a", menu).forEach(function (a) {
      a.addEventListener("click", function () {
        setOpen(false);
      });
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && btn.getAttribute("aria-expanded") === "true") {
        setOpen(false);
        btn.focus();
      }
    });

    window.addEventListener("resize", function () {
      if (window.matchMedia("(min-width: 900px)").matches) setOpen(false);
    });
  }

  function initLangLinks() {
    var prefs = window.CheckMoneyPrefs;
    if (!prefs) return;
    qsa("[data-set-lang]").forEach(function (a) {
      a.addEventListener("click", function () {
        var lang = a.getAttribute("data-set-lang");
        if (lang === "en" || lang === "ru") {
          try {
            localStorage.setItem(prefs.LANG_KEY, lang);
          } catch (err) {}
        }
      });
    });
  }

  function initLightbox() {
    var lightbox = qs("#lightbox");
    var lightboxImg = lightbox && qs(".lightbox-img", lightbox);
    var lightboxClose = lightbox && qs(".lightbox-close", lightbox);
    var returnEl = null;
    if (!lightbox || !lightboxImg) return;

    function openLightbox(src, alt, fromEl) {
      returnEl = fromEl || document.activeElement;
      lightboxImg.src = src;
      lightboxImg.alt = alt || "";
      lightbox.hidden = false;
      document.body.classList.add("menu-open");
      if (lightboxClose) lightboxClose.focus();
    }

    function closeLightbox() {
      lightbox.hidden = true;
      lightboxImg.src = "";
      lightboxImg.alt = "";
      document.body.classList.remove("menu-open");
      if (returnEl && returnEl.focus) returnEl.focus();
      returnEl = null;
    }

    qsa("[data-shots] .shot").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var src = btn.getAttribute("data-full");
        var alt = btn.getAttribute("data-caption") || "";
        if (src) openLightbox(src, alt, btn);
      });
    });

    if (lightboxClose) lightboxClose.addEventListener("click", closeLightbox);
    lightbox.addEventListener("click", function (e) {
      if (e.target === lightbox) closeLightbox();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && !lightbox.hidden) closeLightbox();
    });
  }

  ready(function () {
    initHeader();
    initThemeToggle();
    initLangToggle();
    initMobileMenu();
    initLangLinks();
    initReveal();
    initCounters();
    initFaq();
    initDemo();
    initHeroLoop();
    initParallax();
    initLightbox();
  });
})();
