---
title: VM-Based Windows WIM Imaging Guide for Administrators
---

<script>
(function () {
  var key = "imagebuild-theme";
  var saved = null;
  try {
    saved = window.localStorage.getItem(key);
  } catch (error) {
    saved = null;
  }
  var preferred = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  document.documentElement.dataset.theme = saved || preferred;
})();
</script>

<style>
:root {
  color-scheme: light;
  --bg: #f7f8fa;
  --panel: #ffffff;
  --text: #1f2328;
  --muted: #57606a;
  --border: #d0d7de;
  --link: #0969da;
  --code-bg: #f6f8fa;
  --code-text: #24292f;
  --button-bg: #ffffff;
  --button-text: #1f2328;
  --button-border: #8c959f;
  --button-hover: #f3f4f6;
}

html[data-theme="dark"] {
  color-scheme: dark;
  --bg: #0d1117;
  --panel: #161b22;
  --text: #e6edf3;
  --muted: #9da7b3;
  --border: #30363d;
  --link: #58a6ff;
  --code-bg: #161b22;
  --code-text: #e6edf3;
  --button-bg: #21262d;
  --button-text: #e6edf3;
  --button-border: #8b949e;
  --button-hover: #30363d;
}

html {
  background: var(--bg);
}

body {
  max-width: 980px;
  margin: 0 auto;
  padding: 4.75rem 1.5rem 3rem;
  background: var(--bg);
  color: var(--text);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif;
  line-height: 1.6;
}

a {
  color: var(--link);
}

h1,
h2,
h3,
h4,
h5,
h6 {
  line-height: 1.25;
}

hr {
  border: 0;
  border-top: 1px solid var(--border);
}

blockquote {
  margin-left: 0;
  padding-left: 1rem;
  color: var(--muted);
  border-left: 4px solid var(--border);
}

code {
  padding: 0.15em 0.35em;
  border-radius: 4px;
  background: var(--code-bg);
  color: var(--code-text);
}

pre {
  overflow-x: auto;
  padding: 1rem;
  border: 1px solid var(--border);
  border-radius: 6px;
  background: var(--code-bg);
}

pre code {
  padding: 0;
  background: transparent;
}

table {
  display: block;
  width: 100%;
  overflow-x: auto;
  border-collapse: collapse;
}

th,
td {
  padding: 0.45rem 0.65rem;
  border: 1px solid var(--border);
}

th {
  background: var(--panel);
}

.theme-toggle {
  position: fixed;
  top: 1rem;
  right: 1rem;
  z-index: 20;
  display: inline-flex;
  align-items: center;
  gap: 0.5rem;
  min-height: 2.5rem;
  padding: 0.45rem 0.75rem;
  border: 1px solid var(--button-border);
  border-radius: 6px;
  background: var(--button-bg);
  color: var(--button-text);
  box-shadow: 0 4px 16px rgba(0, 0, 0, 0.12);
  cursor: pointer;
  font: inherit;
}

.theme-toggle:hover {
  background: var(--button-hover);
}

.theme-toggle:focus-visible {
  outline: 3px solid var(--link);
  outline-offset: 2px;
}

.theme-toggle__icon {
  width: 0.85rem;
  height: 0.85rem;
  border-radius: 999px;
  background: currentColor;
}

@media (max-width: 640px) {
  body {
    padding: 4.25rem 1rem 2rem;
  }

  .theme-toggle {
    right: 0.75rem;
  }
}

@media print {
  body {
    max-width: none;
    padding: 0;
    background: #ffffff;
    color: #000000;
  }

  .theme-toggle {
    display: none;
  }
}
</style>

<button class="theme-toggle" id="theme-toggle" type="button" aria-label="Toggle dark mode" aria-pressed="false">
  <span class="theme-toggle__icon" aria-hidden="true"></span>
  <span id="theme-toggle-label">Dark mode</span>
</button>

<script>
(function () {
  var key = "imagebuild-theme";
  var button = document.getElementById("theme-toggle");
  var label = document.getElementById("theme-toggle-label");

  function applyTheme(theme) {
    document.documentElement.dataset.theme = theme;
    try {
      window.localStorage.setItem(key, theme);
    } catch (error) {
      // Keep the in-page toggle working even when persistent storage is unavailable.
    }
    var isDark = theme === "dark";
    button.setAttribute("aria-pressed", String(isDark));
    label.textContent = isDark ? "Light mode" : "Dark mode";
  }

  applyTheme(document.documentElement.dataset.theme || "light");

  button.addEventListener("click", function () {
    applyTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark");
  });
})();
</script>

{% include_relative README.md %}
