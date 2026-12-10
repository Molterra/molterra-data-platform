# Participant app prototype

Open the redesigned [interactive prototype](prototype.html) in a browser, or [view the 12 baseline screens](screen-overview.png). Use the desktop Figma importer below for editable frames and prototype interactions. The prototype uses synthetic checkouts and simulated USD credits. Each reload starts a new session. The [iPhone design audit](../../docs/product/ios-design-audit.md) documents the design references.

The [existing Figma prototype](https://www.figma.com/proto/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=2-2&starting-point-node-id=2%3A2) still has the previous visual design. The Figma connector reached its editing quota during this redesign. The [architecture and roadmap page](https://www.figma.com/design/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=1-3) remains available in that file.

## Import the redesigned screens into Figma Desktop

1. Download and unzip the [Figma development plugin](molterra-figma-import.zip). In Figma Desktop, open a Design file. Choose **Plugins → Development → Import plugin from manifest** and select the extracted `manifest.json`. [Figma’s development plugin instructions](https://github.com/figma/plugin-samples#getting-started)
2. In the [existing design](https://www.figma.com/design/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP?node-id=2-2), select **01 · Participant prototype** and run **Plugins → Development → Molterra participant prototype → Refresh the participant page**. In a different file, choose **Create on a new page**. Refresh stops on unrecognized pages.
3. Wait for the frame-count message. The plugin selects **Services**. Click **Present** to test the flow. Figma must have DM Sans in Regular, Medium, SemiBold, Bold and ExtraBold. [DM Sans](https://fonts.google.com/specimen/DM+Sans)

Refresh keeps existing participant frame IDs, positions and flow links. Screen contents are editable inside **Molterra / Generated interface**. Keep custom overlays as siblings above that layer so they survive a subsequent import. The first upgrade places the new interface above the older generated artwork and disables the old tap targets. Other pages are outside the import. All six PNG illustrations are bundled. The plugin requests no network access.

The Figma prototype represents choices with linked frames. Its primary paths retain the selected category, earlier category-only receipt, new study grant, withdrawal and terminal inbox. Some secondary paths, including leaving a completed decision through the Privacy tab, open a representative sample state. Use the offline HTML for arbitrary tab navigation with one continuous session.

The manifest uses a local development ID following Figma’s own Bar Chart sample. Figma assigns a separate ID when a team publishes a plugin. [Official sample manifest](https://github.com/figma/plugin-samples/blob/main/barchart/manifest.json) · [Plugin manifest reference](https://developers.figma.com/docs/plugins/manifest/)

## Walk through the participant experience

1. Connect the sample merchant and open the pending offer. The merchant confirms an eligible checkout. The participant chooses the category.
2. Review the recipient, purpose, retention, expiry and reward. Accept to see a receipt and a simulated $0.25 credit, or decline and check the empty inbox.
3. Open History and enable study linkage. The earlier receipt stays category-only. Preview a new offer, review the new linkage terms, and approve it to see the two decisions. Each accepted field has its own 30-day retention period.
4. Use the privacy controls to disconnect the merchant, withdraw linkage or remove a contribution. Try the built-in reminder and the optional Apple Shortcuts handoff. Template installation requires a verified release link and a physical iPhone.

The desktop screen navigator opens individual sample states. The scenario picker exercises offline, expired, alerts-off, accepted, linked and removed states. On a phone, scroll below the preview and open **Prototype controls** to choose a sample. Restart returns to the initial service screen.

## Edit the design

[screen-kit.js](screen-kit.js) defines the layouts, text wordmark, labels and synthetic states. The Services screen uses six [original studio-rendered illustrations](art/) with transparent backgrounds. The browser preview embeds DM Sans and its SIL Open Font License. [DM Sans source](https://github.com/google/fonts/tree/main/ofl/dmsans)

[figma-render.js](figma-render.js) creates the native Figma text, image fills and links. To rebuild the ready-to-import plugin from the repository root after installing the repository’s development dependencies, run the following command.

```sh
node design/participant-mvp/export.mjs --plugin /tmp/molterra-figma-import
```

The output directory contains `manifest.json` and `code.js`. The desktop importer uses Figma’s native reactions API and adds a prototype start point for Services. [Figma plugin typings](https://github.com/figma/plugin-typings/blob/master/plugin-api.d.ts)

To regenerate the offline HTML, the individual SVGs, and an SVG version of the overview:

```sh
node design/participant-mvp/export.mjs --board /tmp/participant-overview.svg
```

Render the resulting overview at its native 1840 × 2960 size to update [screen-overview.png](screen-overview.png). The PNG and interactive browser preview include the intended typography. Install DM Sans when opening standalone SVGs in a desktop design tool.

The **Verify participant prototype and Figma package** PR check rebuilds the offline HTML and screen SVGs. It also compares the installable ZIP file by file with a freshly built plugin so reviewers can inspect the source behind the packaged JavaScript.
