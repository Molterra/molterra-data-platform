# Participant MVP design

[Play the Figma prototype](https://www.figma.com/proto/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=2-2&starting-point-node-id=2%3A2) · [Edit the iPhone screens](https://www.figma.com/design/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=2-2) · [Explore the study architecture](https://www.figma.com/design/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=1-3)

Open [the interactive prototype](prototype.html) in a browser. It runs offline, resets on reload, and uses synthetic checkouts and simulated USD credits. The 12 baseline screens are 390 × 844. [View the screen overview](screen-overview.png).

## Review the flow

1. Connect the synthetic merchant, open the offer, choose a category and review its terms. The merchant confirms checkout eligibility. The participant supplies the category.
2. Accept to see one simulated $0.25 credit, a decision receipt and a retention end date. Decline to see a receipt with no category or credit.
3. From an accepted receipt, open History, then Study linkage. Enabling the proposed permission leaves that receipt category-only. **Preview a new linked offer** generates a second synthetic invitation with explicit 30-day study linkage. Approve it to compare the two receipts. Turning linkage off withdraws the new grant. Each decision keeps its own retention date.
4. Open Privacy to disconnect the source, remove the contribution or explore Shortcuts. The built-in reminder works locally. The optional automation preview ends at the handoff to Apple. A physical-device import and an approved release URL are product gates.

The screen list jumps to independent sample states. The scenario picker starts an interactive session with a pending, offline, expired, denied, accepted, linked or removed example. Study linkage and deletion are proposed flows. The prototype contacts no service and has no durable ledger.

## Edit and export

[screen-kit.js](screen-kit.js) defines layout, tokens, fixture states and copy. [figma-render.js](figma-render.js) draws native Figma text, rectangles and vector icons and adds prototype interactions. The Figma branches illustrate review, decision and withdrawal paths. The browser prototype keeps state across navigation.

To import an individual screen, drag an [SVG from the screens folder](screens/) into a Figma Design canvas. Named groups identify interface sections. The native renderer preserves live Figma text for team editing. In an authorized Figma Design Plugin API context, evaluate both source files in the order above, then run the following on the intended page.

```js
await renderMolterraFrames(figma.currentPage, MolterraKit.order)
```

Run this on an empty page for a fresh set. To refresh the supplemental study-linkage designs, pass `'consent-refresh'` as the second argument on the existing participant page. This replaces generated child layers for the affected scenes while keeping their frame IDs.

After editing the screen kit, regenerate the SVGs and embedded browser copy with Node.

```sh
node design/participant-mvp/export.mjs
```

Add `--board /tmp/participant-overview.svg` to emit the overview artwork. Render it at 1830 × 2974 to update the PNG. The prototype embeds a subset of the Inter typeface with its SIL Open Font License.
