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

  // Screens showcase (tabs + phone mockup)
  function initShowcase() {
    var root = qs("[data-showcase]");
    if (!root) return;

    var tabs = qsa("[data-showcase-tab]", root);
    var slides = qsa("[data-showcase-slide]", root);
    var titleEl = qs("[data-showcase-title]", root);
    var caption = qs("[data-showcase-caption]", root);
    var bulletsEl = qs("[data-showcase-bullets]", root);
    var tabsEl = qs("[data-showcase-tabs]", root);
    var tabsWrap = tabsEl && tabsEl.parentElement;
    var swipeEl = qs("[data-showcase-swipe]", root);
    if (!tabs.length || !slides.length) return;

    var index = 0;
    var busy = false;
    var exitTimer = 0;

    function syncCopy(slide) {
      var delay = reduce ? 0 : 90;
      var parts = (slide.getAttribute("data-bullets") || "")
        .split("|")
        .map(function (s) {
          return s.trim();
        })
        .filter(Boolean);

      function apply() {
        if (titleEl) titleEl.textContent = slide.getAttribute("data-title") || "";
        if (caption) caption.textContent = slide.getAttribute("data-caption") || "";
        if (bulletsEl) {
          bulletsEl.innerHTML = parts
            .map(function (item, n) {
              var hint = n === parts.length - 1 ? ' class="showcase-hint"' : "";
              return "<li" + hint + ">" + item + "</li>";
            })
            .join("");
        }
      }

      if (!delay) {
        apply();
        return;
      }
      if (titleEl) titleEl.style.opacity = "0";
      if (caption) caption.style.opacity = "0";
      if (bulletsEl) bulletsEl.style.opacity = "0";
      window.setTimeout(function () {
        apply();
        if (titleEl) titleEl.style.opacity = "";
        if (caption) caption.style.opacity = "";
        if (bulletsEl) bulletsEl.style.opacity = "";
      }, delay);
    }

    function updateTabFade() {
      if (!tabsEl || !tabsWrap) return;
      var max = tabsEl.scrollWidth - tabsEl.clientWidth;
      if (max <= 2) {
        tabsWrap.classList.remove("is-overflow-start", "is-overflow-end");
        return;
      }
      tabsWrap.classList.toggle("is-overflow-start", tabsEl.scrollLeft > 2);
      tabsWrap.classList.toggle("is-overflow-end", tabsEl.scrollLeft < max - 2);
    }

    function go(nextIndex, opts) {
      opts = opts || {};
      nextIndex = ((nextIndex % slides.length) + slides.length) % slides.length;
      if (nextIndex === index && !opts.force) return;
      if (busy && !opts.force) return;

      var prev = slides[index];
      var next = slides[nextIndex];
      index = nextIndex;
      busy = true;
      if (exitTimer) window.clearTimeout(exitTimer);

      tabs.forEach(function (tab, i) {
        var on = i === index;
        tab.classList.toggle("is-active", on);
        tab.setAttribute("aria-selected", on ? "true" : "false");
        tab.tabIndex = on ? 0 : -1;
        if (on && opts.focusTab) {
          try {
            tab.focus({ preventScroll: true });
          } catch (err) {
            tab.focus();
          }
        }
        if (on && !opts.skipScroll) {
          try {
            tab.scrollIntoView({
              inline: "center",
              block: "nearest",
              behavior: reduce ? "auto" : "smooth"
            });
          } catch (err) {}
        }
      });

      syncCopy(next);

      if (reduce) {
        slides.forEach(function (slide, i) {
          var on = i === index;
          slide.classList.toggle("is-active", on);
          slide.classList.remove("is-exit");
          slide.setAttribute("aria-hidden", on ? "false" : "true");
          if (on) slide.removeAttribute("hidden");
          else slide.setAttribute("hidden", "");
        });
        busy = false;
        updateTabFade();
        return;
      }

      /* Crossfade: keep previous visible while next fades in */
      prev.classList.add("is-exit");
      prev.classList.remove("is-active");
      prev.setAttribute("aria-hidden", "true");
      prev.removeAttribute("hidden");

      next.classList.remove("is-exit");
      next.classList.add("is-active");
      next.setAttribute("aria-hidden", "false");
      next.removeAttribute("hidden");

      exitTimer = window.setTimeout(function () {
        prev.classList.remove("is-exit");
        prev.setAttribute("hidden", "");
        slides.forEach(function (slide, i) {
          if (i === index) return;
          if (!slide.classList.contains("is-exit")) {
            slide.setAttribute("hidden", "");
            slide.classList.remove("is-active");
          }
        });
        busy = false;
      }, 440);

      updateTabFade();
    }

    tabs.forEach(function (tab, i) {
      tab.addEventListener("click", function () {
        go(i);
      });
      tab.addEventListener("keydown", function (e) {
        var next = index;
        if (e.key === "ArrowRight" || e.key === "ArrowDown") next = index + 1;
        else if (e.key === "ArrowLeft" || e.key === "ArrowUp") next = index - 1;
        else if (e.key === "Home") next = 0;
        else if (e.key === "End") next = slides.length - 1;
        else return;
        e.preventDefault();
        go(next, { focusTab: true });
      });
    });

    if (swipeEl) {
      var startX = 0;
      var startY = 0;
      var tracking = false;
      swipeEl.addEventListener("pointerdown", function (e) {
        if (e.pointerType === "mouse" && e.button !== 0) return;
        tracking = true;
        startX = e.clientX;
        startY = e.clientY;
      });
      swipeEl.addEventListener("pointerup", function (e) {
        if (!tracking) return;
        tracking = false;
        var dx = e.clientX - startX;
        var dy = e.clientY - startY;
        if (Math.abs(dx) >= 48 && Math.abs(dx) > Math.abs(dy)) {
          if (dx < 0) go(index + 1);
          else go(index - 1);
        }
      });
      swipeEl.addEventListener("pointercancel", function () {
        tracking = false;
      });
    }

    if (tabsEl) {
      tabsEl.addEventListener("scroll", updateTabFade, { passive: true });
      window.addEventListener("resize", updateTabFade, { passive: true });
    }

    syncCopy(slides[0]);
    updateTabFade();
    window.requestAnimationFrame(updateTabFade);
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
    /** Restore Y instantly — html{scroll-behavior:smooth} would otherwise
     *  animate from 0 after position:fixed unlock (visible jump-to-top). */
    function scrollToYInstant(y) {
      var rootEl = document.documentElement;
      var prev = rootEl.style.scrollBehavior;
      rootEl.style.scrollBehavior = "auto";
      if (typeof window.scrollTo === "function") {
        try {
          window.scrollTo({ top: y, left: 0, behavior: "instant" });
        } catch (err) {
          window.scrollTo(0, y);
        }
        // Safari / older: "instant" may be ignored — force with auto too
        if (Math.abs((window.scrollY || 0) - y) > 1) {
          window.scrollTo({ top: y, left: 0, behavior: "auto" });
        }
        if (Math.abs((window.scrollY || 0) - y) > 1) {
          window.scrollTo(0, y);
        }
      }
      rootEl.style.scrollBehavior = prev;
    }
    function unlockBodyScroll() {
      if (!document.body.classList.contains("is-scroll-locked")) return;
      document.body.classList.remove("is-scroll-locked");
      document.body.style.top = "";
      scrollToYInstant(lockY);
    }

    function setOpen(open, opts) {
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
        if (!(opts && opts.skipFocus) && lastFocus && typeof lastFocus.focus === "function") {
          lastFocus.focus();
        }
      }
    }

    function scrollToHash(hash) {
      var id = String(hash || "").replace(/^#/, "");
      if (!id) return;
      var el = document.getElementById(id);
      if (!el) return;
      try {
        if (history.replaceState) {
          history.replaceState(null, "", "#" + id);
        } else {
          location.hash = "#" + id;
        }
      } catch (err) {
        location.hash = "#" + id;
      }
      // scroll-margin on section[id] supplies the floating-pill offset
      if (typeof el.scrollIntoView === "function") {
        el.scrollIntoView({ block: "start", behavior: "smooth" });
      } else {
        var top = el.getBoundingClientRect().top + (window.scrollY || 0);
        window.scrollTo({ top: Math.max(0, top - 86), left: 0, behavior: "smooth" });
      }
    }

    toggle.addEventListener("click", function (e) {
      e.stopPropagation();
      setOpen(panel.hidden);
    });

    // Mobile: section links in popover — unlock (instant restore), then smooth to hash.
    qsa(".settings-nav a", panel).forEach(function (a) {
      a.addEventListener("click", function (e) {
        var href = a.getAttribute("href") || "";
        if (href.charAt(0) !== "#") return; // leave cross-page links alone
        e.preventDefault();
        setOpen(false, { skipFocus: true });
        requestAnimationFrame(function () {
          scrollToHash(href);
        });
      });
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
    initShowcase();
    initDemo();
    initHeroLoop();
    initParallax();
  });
})();