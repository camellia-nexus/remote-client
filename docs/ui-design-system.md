# Client UI design system

This document defines the production UI contract shared by desktop, mobile,
and Web clients. Product names, server addresses, account identities, and
organization metadata are runtime inputs; layout code must not depend on a
specific deployment name.

## Information architecture

The desktop root has a collapsible navigation sidebar and a single connection
workspace. The local ID and password live beside the connection card on wide
windows and below it on narrower windows. The sidebar footer contains a bounded,
intrinsically sized service badge and a separate permissions warning button.
Settings open inside the desktop shell; compact mobile settings retain their
own route. Account actions live in settings and the device contexts.

Remote sessions use a separate command surface because the remote canvas is the
primary task. Desktop and Web command bars can dock to any edge and persist one
versioned placement record. Mobile command actions remain in a fixed safe-area
dock; secondary actions use structured sheets or dialogs.

## Responsive contract

Layout decisions use available logical width, not device names or platform
checks:

| Width | Class | Workspace behavior |
| --- | --- | --- |
| `< 600` | compact | 16 px page inset; capability cards stack; full-screen settings |
| `600–1023` | medium | 24 px inset; bounded content; settings side panel when space permits |
| `≥ 1024` | expanded | collapsible sidebar; Connect and Your Desktop cards above Devices |

Primary content is capped rather than stretched across ultrawide displays.
Every compact layout must scroll vertically without clipped actions. Text scale,
safe-area insets, keyboard insets, and right-to-left direction are allowed to
change geometry; fixed text-scale wrappers are prohibited.

The desktop workspace keeps one `NestedScrollView` across width changes. Its
header contains the connection and local credentials; the active device list or
account state pane participates in the same coordinated scroll. Input state is
preserved when the header switches between row and column. Filtering futures
are cached by model revision and filter values, so scrolling and resizing do
not restart asynchronous peer matching.

Devices use component-local breakpoints: below 520 px categories use a selector;
520–839 px uses icon tabs; wider layouts show category labels. Narrow action
bars wrap under search, and selection actions replace that same header area.
Large tiles separate identity, metadata, and quick actions vertically. Compact
tiles and lists retain a horizontal row. No operation depends on hover alone.

## Visual language

`camellia_design.dart` defines three component skins with stable primary action
locations. Each supports light, dark, midnight, and system appearance. Midnight
uses a pure black canvas without backdrop painting while retaining each skin’s
surface geometry and accent colors.

| Skin | Material and geometry | Typography and motion |
| --- | --- | --- |
| Luminous Space / 通透空间 | cool blue, layered translucent surfaces, broad round corners, soft light and shadow | open spacing, smooth feedback and restrained press scaling |
| Editorial Paper / 纸感编辑 | warm paper, forest and clay accents, fine rules, small corners, flat opaque surfaces | larger section titles, quiet spacing, short transitions |
| Precision Console / 精密控制台 | cyan and amber, dark technical surfaces, fine grid, precise corners and accent rules | compact titles with more tracking, quick transitions, no press scaling |

Components consume semantic color roles instead of inheriting the old single
palette. All owned UI text uses regular weight (400), including CJK text;
size, spacing, color and rules establish hierarchy. Surfaces follow page,
section, inset and transient roles. Touch actions target 48 logical pixels;
compact desktop icon controls may use smaller visual bounds.

Motion communicates state changes. `CamelliaMotion.resolve` applies the skin's
rhythm and honors `MediaQuery.disableAnimations`. No repeating decoration is
needed in the root workspace.

## Component behavior

- Desktop chrome provides a 40 px platform-aware title bar. Windows and Linux
  expose drag, system menu, minimize, maximize/restore, and close behavior;
  macOS retains the native traffic-light controls.
- Service health remains visible in the sidebar footer. The local credential
  card contains independently copied ID/password, password visibility and
  refresh. Combined credential copying and decorative security shortcuts have
  been removed. Clipboard and refresh feedback waits for the operation result.
- Connection-format help supports hover, keyboard and tap. Native help documents
  numeric IDs, `/r`, custom server/key targets, and direct IP/host:port targets;
  browser help describes the configured secure WebSocket transport instead.
- Signed-out device menus expose sign-in before adding to an address book.
  Canceled sign-in never writes; the destination is confirmed after sign-in.
  Account changes invalidate an open add operation, and missing writable
  destinations receive visible feedback.
- About is a fixed overview with brand/version and a short action footer.
  Details and license content open separately. Diagnostic copying belongs to
  the More menu.
- Device categories are mutually exclusive and never control the visibility of
  search or peer actions. Category selection, search, refresh, and view controls
  remain independent. Selecting a category explicitly starts its first load;
  rendering a peer list never causes repeated network requests. View and sort
  use compact icon triggers with tooltips and the same selectable-row pattern.
  Address-book selection remains visible, while tags live in a bounded popover
  instead of consuming a permanent content row.
- Credential dialogs group each credential type, keep labels adjacent to their
  controls, present validation inline, prevent duplicate submission, and use
  aligned Cancel/Connect actions. Explanatory text is subordinate to the input,
  not another nested card. Desktop represents optional credential persistence
  with one 40 px stateful icon and tooltip; touch layouts retain a visible label
  and a minimum 48 px target.
- Session status uses a compact two-column information panel and always exposes
  secure state, direct/relay route, protocol, latency, throughput, frame rate,
  bitrate, codec, and chroma as text. Unknown values render as an em dash.
- The remote canvas is never covered by persistent action labels. Desktop/Web
  command buttons use a 40 px icon target with tooltip, semantic label, focus,
  and hover state. Status, control, display, and close remain directly available;
  secondary actions progressively move into a labeled More menu at 720, 560,
  and 420 px dock extents. Top-level actions are direct anchored controls, not
  nested menu bars. General display and cursor options use named submenus;
  ordinary menus are 168–232 px wide, status is 216–260 px wide, and rows are
  36 px high. Menus remain viewport-bounded and scroll when necessary. The
  collapsed command bar is a fully rounded 64 px drag-and-restore surface with
  explicit tooltips and semantic labels. Mobile touch targets remain at least
  48 px.
- Settings surfaces always have a root Settings header plus the selected
  section header. Desktop navigation is 216 px wide, content is capped at
  720 px, and rows use compact desktop density without dropping accessible
  interaction targets. New screens use the in-tree Material 3 components.

## Accessibility and localization

Interactive icons require tooltips and semantic labels. Selection, toggle,
busy, secure, and destructive state must be exposed to assistive technology.
Keyboard traversal follows visual order, Escape cancels dismissible dialogs,
and Enter submits only when validation permits. Focus must not be trapped or
discarded when responsive layouts change.

All user-facing text goes through the localization bridge. The maintained
catalogs are English, Simplified Chinese, and Traditional Chinese. The Web
bridge generates its catalog from `src/lang` during the JS build; locale
selection honors explicit Chinese script tags before regional fallbacks. Empty/default
selection follows the operating-system locale; Chinese script/region variants
resolve to the corresponding Chinese catalog and every other unsupported locale
falls back to English. Typography selects the locale family with platform CJK fallbacks. The large
Noto variable-font sources remain in the repository under OFL-1.1; they are not
unconditionally bundled into every client build. Layouts must tolerate long translations and 200% text
scaling without hiding the only path to an action. Examples and fixtures use
synthetic identifiers and must not contain real people, hosts, organizations,
tokens, or service endpoints.

## Brand asset contract

The portal mark represents two offset screens joined by a secure transport
node. The connector follows the exact 45-degree screen-offset axis and is
centered on the canvas. `portal_mark_spec.dart` is the geometry source for the
runtime painter and `tool/generate_brand_assets.dart`. Generated PNG, ICO, ICNS,
SVG, Android, Apple, Windows, Web, and tray assets are reviewed outputs and must
never be edited independently. CI regenerates them and rejects drift.

## Review gates

Verify semantic changes with static analysis and the relevant existing tests;
add regression coverage for substantial behavior changes. Review actual screens
in all three skins and appearance modes, including compact windows and large
text. Keep visual fixtures distinct from native-device acceptance. Tests cover exact
breakpoints, reduced motion, settings interaction, command-bar tiers and
persistence, invalid persisted data, typography selection, and brand geometry.
Platform builds remain the authority for native packaging, font rendering,
accessibility services, title-bar behavior, and launcher-mask behavior.
