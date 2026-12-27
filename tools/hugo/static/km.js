/* molnar.ai house style for the tutorial sites: theme switch, diagrams, contents of the chapter.
 * The same file in every tutorial. The saved theme is applied in <head>, before first paint. */
(() => {
  const root = document.documentElement;
  const main = document.querySelector("main");

  /* 1. theme switch */
  const buttons = document.querySelectorAll("[data-theme-choice]");
  const show = () => {
    const theme = root.dataset.theme;
    buttons.forEach(b => b.setAttribute("aria-pressed", String(b.dataset.themeChoice === theme)));
    document.querySelector('meta[name="theme-color"]').content = theme === "light" ? "#ffffff" : "#000000";
  };
  buttons.forEach(b => b.addEventListener("click", () => {
    if (root.dataset.theme === b.dataset.themeChoice) return;
    root.dataset.theme = b.dataset.themeChoice;
    try { localStorage.setItem("km-theme", root.dataset.theme); } catch { /* storage blocked */ }
    show();
    window.dispatchEvent(new Event("km:theme"));
  }));
  show();

  /* 2. sites without a category switch: scrolling tables and the contents of this chapter in the
   *    navigation. With a switch, the site's own script does both, because it hides parts of them. */
  if (!document.querySelector(".switch")) {
    main.querySelectorAll("table").forEach(t => {
      const w = document.createElement("div");
      w.className = "table-wrap"; t.replaceWith(w); w.append(t);
    });
    const active = document.querySelector("nav.chapters a.active");
    if (active) {
      const ol = document.createElement("ol");
      ol.className = "toc";
      main.querySelectorAll("h2[id]").forEach(h => {
        const li = document.createElement("li"), a = document.createElement("a");
        a.href = "#" + h.id; a.textContent = h.textContent; li.append(a); ol.append(li);
      });
      active.after(ol);
    }
  }

  /* 3. Mermaid takes concrete colours, so read the tokens; called again when the theme changes */
  const mermaidConfig = () => {
    const css = getComputedStyle(root), t = name => css.getPropertyValue(name).trim();
    const scale = {};                                    /* timeline: all sections alike */
    for (let i = 0; i < 12; i++) {
      scale[`cScale${i}`] = t("--km-surface-hover");
      scale[`cScaleLabel${i}`] = t("--km-text");
      scale[`cScaleInv${i}`] = t("--km-divider");
    }
    return {
      startOnLoad: false, securityLevel: "strict", theme: "base",
      themeVariables: {
        ...scale, darkMode: root.dataset.theme !== "light", fontFamily: "sans-serif", fontSize: "14px",
        background: t("--km-page"), textColor: t("--km-text"), titleColor: t("--km-text-muted"), lineColor: t("--km-text-muted"),
        primaryColor: t("--km-card"), primaryTextColor: t("--km-text"), primaryBorderColor: t("--km-divider"),
        secondaryColor: t("--km-surface-hover"), tertiaryColor: t("--km-surface"),
        mainBkg: t("--km-card"), nodeBorder: t("--km-divider"), edgeLabelBackground: t("--km-page"),
        clusterBkg: t("--km-surface"), clusterBorder: t("--km-border"),
        noteBkgColor: t("--km-surface"), noteTextColor: t("--km-text"), noteBorderColor: t("--km-divider"),
        actorBkg: t("--km-card"), actorBorder: t("--km-divider"), actorTextColor: t("--km-text"),
        signalColor: t("--km-text"), signalTextColor: t("--km-text"),
        labelBoxBkgColor: t("--km-surface"), labelTextColor: t("--km-text"), loopTextColor: t("--km-text"),
        attributeBackgroundColorOdd: t("--km-surface"), attributeBackgroundColorEven: t("--km-surface-hover"),
        xyChart: {
          backgroundColor: t("--km-page"), titleColor: t("--km-text"), plotColorPalette: t("--viz-1"),
          xAxisLabelColor: t("--km-text"), xAxisTitleColor: t("--km-text"), xAxisTickColor: t("--viz-axis"), xAxisLineColor: t("--viz-axis"),
          yAxisLabelColor: t("--km-text"), yAxisTitleColor: t("--km-text"), yAxisTickColor: t("--viz-axis"), yAxisLineColor: t("--viz-axis"),
        },
      },
    };
  };
  window.kmMermaid = mermaid => {
    const all = [...main.querySelectorAll("pre.mermaid")];
    all.forEach(e => { e.dataset.source = e.textContent; });
    /* one drawing at a time; a diagram in a hidden section has no size, so it waits until it is visible */
    let queue = Promise.resolve();
    window.renderMermaid = () => {
      queue = queue.then(() => mermaid.run({ nodes: all.filter(e => e.offsetParent && !e.hasAttribute("data-processed")) }))
        .catch(e => console.error(e));
    };
    window.addEventListener("km:theme", () => {
      queue = queue.then(() => {
        mermaid.initialize(mermaidConfig());
        all.forEach(e => { e.removeAttribute("data-processed"); e.textContent = e.dataset.source; });
      });
      window.renderMermaid();
    });
    mermaid.initialize(mermaidConfig());
    window.renderMermaid();
  };
})();
