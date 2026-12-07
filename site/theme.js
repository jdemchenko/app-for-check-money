(function () {
  var KEY = "cm-theme";
  var root = document.documentElement;
  // Progressive enhancement marker: CSS only hides [data-reveal] when JS is on.
  root.classList.add("js");

  function apply(theme) {
    if (theme === "light" || theme === "dark") {
      root.setAttribute("data-theme", theme);
    } else {
      root.removeAttribute("data-theme");
    }
    var btn = document.getElementById("theme-toggle");
    if (!btn) return;
    var dark =
      theme === "dark" ||
      (!theme && window.matchMedia("(prefers-color-scheme: dark)").matches);
    btn.setAttribute("aria-pressed", dark ? "true" : "false");
    btn.textContent = dark ? "Светлая" : "Темная";
    if (btn.dataset.en === "1") {
      btn.textContent = dark ? "Light" : "Dark";
    }
  }

  var saved = null;
  try {
    saved = localStorage.getItem(KEY);
  } catch (e) {}
  apply(saved);

  document.addEventListener("DOMContentLoaded", function () {
    apply(saved);
    var btn = document.getElementById("theme-toggle");
    if (!btn) return;
    btn.addEventListener("click", function () {
      var current = root.getAttribute("data-theme");
      var systemDark = window.matchMedia("(prefers-color-scheme: dark)").matches;
      var nowDark = current === "dark" || (!current && systemDark);
      var next = nowDark ? "light" : "dark";
      try {
        localStorage.setItem(KEY, next);
      } catch (e) {}
      saved = next;
      apply(next);
    });
  });
})();
