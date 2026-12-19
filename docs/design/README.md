# MutantKit design system

Open [index.html](index.html) locally to compare five marks, switch themes and try a sample report. It runs offline. The numbers in the example are illustrative.

## Identity

| Mark | Shape | Best use |
| --- | --- | --- |
| [Barb](marks/barb.png) | Paired blue eyes, paired wings | Working identity for the guide |
| [Fang](marks/fang.png) | Broader blue eyes and a smooth crown | Compact headers and app icons |
| [Talon](marks/talon.png) | Tightly grouped wing tips | Narrow placements |
| [Razor](marks/razor.png) | Curved blades and a white eye | Larger formats where the curves can breathe |
| [Stoop](marks/stoop.png) | Angular wings and a stepped brow | Simple polygon tracing |

Each 1254 × 1254 PNG has a white background. Keep at least a quarter of the symbol’s width clear on each side. Use the mark at 32 px or larger and keep it upright. Set the wordmark as live text. In a lockup, give the symbol an empty alt attribute so the brand is read once.

For an SVG master, draw the black silhouette first. Cut out the crown, cheek and wing gaps, then add the blue wings and eyes. Use the three brand tokens in [mutantkit.css](mutantkit.css) for flat fills. Check the hook and gaps at 32 px before exporting.

## Graphic language

Use the [split-wing pattern](flight.svg) on a cobalt field for wide banners. Keep the left half clear for the headline. Pair a heavy italic title with a short upright mono label. Use the slanted cuts on primary brand actions, then switch to upright text and plain controls for reading results.

## Use the CSS

Copy [mutantkit.css](mutantkit.css) and its [wing pattern](flight.svg) beside the consuming page and load it once. Apply the root class to the document or a wrapper. Set `data-theme` on the same element to `light` or `dark`. The preview handles theme switching and filtering in [guide.js](guide.js). The CSS works independently.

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

## Report semantics

Use the exact [model](../models/mutation.td) status in `data-status` and a readable label inside each badge. Keep the label visible even when colour and symbols are present. Follow [SCORE-DEFINITION] and [SCORE-HONEST] in the [framework spec](../specs/framework.md). A filter changes the rows while the score describes the whole run. When the denominator is zero, omit the meter and display “No scored mutants”.
