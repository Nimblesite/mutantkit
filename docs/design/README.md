# MutantKit design system

[Fang](../assets/logo.svg) is the MutantKit logo. Open [index.html](index.html) locally to compare the symbol and wordmark, switch themes and try a sample report. The guide works offline.

## Identity

<img src="../assets/logo.svg" width="160" alt="Fang, the four-winged MutantKit osprey with twin blue eyes">

Use the [SVG](../assets/logo.svg) for the web and print. It has a transparent background and a white edge that separates the wings from dark surfaces. The original [1254 × 1254 PNG](marks/fang.png) has a white background.

Keep at least a quarter of the symbol’s width clear on each side. Use the mark at 32 px or larger and keep it upright. Set the wordmark as live text. In a lockup, give the symbol an empty alt attribute so the brand is read once.

## Graphic language

The [Fang banner](flight.svg) shows the osprey’s twin eyes and hooked beak. Keep its proportions intact and place the headline on the cobalt field to its left. Pair a heavy italic title with a short upright mono label. Use the slanted cuts on primary brand actions, then switch to upright text and plain controls for reading results.

## Use the CSS

Copy [mutantkit.css](mutantkit.css) and its [Fang banner](flight.svg) beside the consuming page and load it once. Apply the root class to the document or a wrapper. Set `data-theme` on the same element to `light` or `dark`. The preview handles theme switching and filtering in [guide.js](guide.js). The CSS works independently.

```html
<link rel="stylesheet" href="mutantkit.css">
<section class="mk" data-theme="light" aria-label="Run summary">
  <div class="mk-panel mk-row">
    <h2 class="mk-heading">Mutation score</h2>
    <strong class="mk-mono">75%</strong>
    <progress class="mk-meter" aria-label="Mutation score" max="100" value="75">75%</progress>
    <span class="mk-badge" data-status="Survived">Survived</span>
  </div>
</section>
```

Use `--mk-action` with `--mk-on-action` for interactive elements. Reserve `--mk-cobalt` for the fixed brand colour. The spacing scale counts 4 px units, so `--mk-3` gives 12 px. Use the sans stack for prose and headings, and mono for locations, operators and measurements.

## Motion

Use `--mk-speed` (140 ms) for feedback and `--mk-reveal` (240 ms) for the logo and headings. Movement settles after each interaction. With reduced motion enabled, state changes are immediate and section links jump directly to their destinations.

## Report semantics

Use the exact [model](../models/mutation.td) status in `data-status` and a readable label inside each badge. Keep the label visible even when colour and symbols are present. Follow [SCORE-DEFINITION] and [SCORE-HONEST] in the [framework spec](../specs/framework.md). A filter changes the rows while the score describes the whole run. When the denominator is zero, omit the meter and display “No scored mutants”.

---

© 2025–2026 [NIMBLESITE PTY LTD](https://www.nimblesite.co/), Australia · [Osprey on GitHub](https://github.com/Nimblesite/osprey)
