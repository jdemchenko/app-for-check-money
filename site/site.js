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

  // Sticky header shadow on scroll
  function initHeader() {
    var header = qs(".site-header");
    if (!header) return;
    var onScroll = function () {
      header.classList.toggle("is-scrolled", window.scrollY > 8);
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
  }

  // Scroll reveal via IntersectionObserver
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

    // Safety: never leave the page looking empty if IO misses.
    window.setTimeout(function () {
      nodes.forEach(function (n) {
        if (!n.classList.contains("is-in")) n.classList.add("is-in");
      });
    }, 1400);
  }

  // Animated counters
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

  // FAQ accordion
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

  // Voice demo chips → expense card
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
      // force reflow for restart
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

  // Hero mic → card loop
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

  // Soft parallax for floating phones (desktop / fine pointer only)
  function initParallax() {
    if (reduce) return;
    if (window.matchMedia("(pointer: coarse)").matches) return;
    if (window.matchMedia("(hover: none)").matches) return;
    var layers = qsa("[data-parallax]");
    if (!layers.length) return;
    var onMove = function (e) {
      var x = (e.clientX / window.innerWidth - 0.5) * 2;
      var y = (e.clientY / window.innerHeight - 0.5) * 2;
      layers.forEach(function (el) {
        var depth = Number(el.getAttribute("data-parallax") || "8");
        var isBack = el.classList.contains("back");
        var tilt = getComputedStyle(el).getPropertyValue("--tilt").trim() || "0deg";
        var base = isBack ? "translateY(-50%) rotate(" + tilt + ")" : "";
        el.style.transform =
          base +
          " translate3d(" +
          (x * depth).toFixed(2) +
          "px," +
          (y * depth).toFixed(2) +
          "px,0)";
      });
    };
    window.addEventListener("pointermove", onMove, { passive: true });
  }

  // Settings popover: language + theme
  function initSettings() {
    var prefs = window.CheckMoneyPrefs;
    var root = qs("[data-settings]");
    if (!root || !prefs) return;
    var toggle = qs("[data-settings-toggle]", root);
    var panel = qs("[data-settings-panel]", root);
    if (!toggle || !panel) return;
    var lastFocus = null;

    function syncLang() {
      var current = prefs.pageLang(location.pathname);
      qsa("[data-lang-choice]", root).forEach(function (btn) {
        var on = btn.getAttribute("data-lang-choice") === current;
        btn.setAttribute("aria-pressed", on ? "true" : "false");
      });
    }

    function syncTheme() {
      prefs.applyTheme(prefs.getTheme());
    }

    var lockY = 0;
    function lockBodyScroll() {
      lockY = window.scrollY || window.pageYOffset || 0;
      document.body.style.top = "-" + lockY + "px";
      document.body.classList.add("is-scroll-locked");
    }
    function unlockBodyScroll() {
      if (!document.body.classList.contains("is-scroll-locked")) return;
      document.body.classList.remove("is-scroll-locked");
      document.body.style.top = "";
      window.scrollTo(0, lockY);
    }

    function setOpen(open) {
      root.classList.toggle("is-open", open);
      toggle.setAttribute("aria-expanded", open ? "true" : "false");
      panel.hidden = !open;
      if (open) {
        lockBodyScroll();
        lastFocus = document.activeElement;
        var first = qs("button, a", panel);
        if (first) first.focus();
      } else {
        unlockBodyScroll();
        if (lastFocus && typeof lastFocus.focus === "function") {
          lastFocus.focus();
        }
      }
    }

    toggle.addEventListener("click", function (e) {
      e.stopPropagation();
      setOpen(panel.hidden);
    });

    qsa("[data-theme-choice]", root).forEach(function (btn) {
      btn.addEventListener("click", function () {
        prefs.setTheme(btn.getAttribute("data-theme-choice"));
        syncTheme();
      });
    });

    qsa("[data-lang-choice]", root).forEach(function (btn) {
      btn.addEventListener("click", function () {
        prefs.setLang(btn.getAttribute("data-lang-choice"));
      });
    });

    document.addEventListener("click", function (e) {
      if (!root.classList.contains("is-open")) return;
      if (!root.contains(e.target)) setOpen(false);
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && root.classList.contains("is-open")) {
        e.preventDefault();
        setOpen(false);
      }
    });

    syncLang();
    syncTheme();
  }

  // Footer / in-page language links remember preference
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

  ready(function () {
    initHeader();
    initSettings();
    initLangLinks();
    initReveal();
    initCounters();
    initFaq();
    initDemo();
    initHeroLoop();
    initParallax();
  });
})();