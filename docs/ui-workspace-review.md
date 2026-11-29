# Workspace UI implementation review

Date: 2026-11-29

This change addresses the desktop workspace and the shared desktop/mobile/Web
components. It does not change remote-control transport or the Management API
contract, so Server, Management and Protocol do not need matching source edits.

## Implemented behavior

- Service badges size to their text within a maximum width; warnings use one
  centered standard icon button. Service status strings use the language catalog.
- Connection inputs share centered text metrics and accessible format help.
  Native target syntax remains supported. The decorative Enter marker is removed.
- Local ID and password share regular typography and a consistent credential
  layout on desktop and mobile. They copy independently, and clipboard/refresh
  feedback follows completion. Combined copy and decorative security shortcuts
  are removed. Password visibility and refresh remain available.
- Large device tiles separate metadata and quick actions. Compact rows suppress
  secondary metadata/actions when there is insufficient room. Selection actions
  occupy the device header, with operations aligned to its trailing edge.
- The desktop header and active device view use coordinated scrolling across
  width changes. Inputs retain state at the header breakpoint. Peer filtering
  futures are keyed to data/filter revisions, not to layout rebuilds; online
  state matching uses indexed lookups instead of nested scans.
- Account state panes keep login reachable in short windows. Signed-out menus
  explain how to add a device to an address book. Login cancellation does not
  write, account changes invalidate the pending action, and writable-target/load
  failures receive visible feedback.
- Luminous Space, Editorial Paper and Precision Console use different surface
  materials, geometry, background treatments, title rhythm and motion. Light,
  dark, system and pure-black midnight appearance remain available. All owned
  text uses regular weight, including CJK text.
- About is a fixed brand/version overview shared across platforms. Long details
  and licenses open separately; diagnostics are in More.
- The Web bridge uses generated native language catalogs and honors Chinese
  script/region selection. Both Web build helpers reject missing entrypoints.

## Validation

With Flutter 3.44.9 / Dart 3.12.2 and Node 24.22.1:

- Flutter suite: 631 passing tests, including the actual home resizing/input
  state, real address-book/group login dialogs, and compact About at 200% text.
- Flutter analyzer: no errors or warnings; existing informational lints remain.
- Web bridge: 90 passing tests and TypeScript checking; CSP/build checks pass.
- Build/metadata/language Python suite: 49 passing tests.
- Five existing visual baselines regenerated with repository fonts and reviewed.
  Actual home components were additionally rendered in all nine skin/appearance
  combinations, compact windows, selection, hover, account and small-tile states.

Commands:

```sh
cd flutter
flutter analyze --no-pub
flutter test --no-pub test
cd web/js
npm run lint
npm run build
```

Web release output is also built with `flutter/web/tools/build_web.sh` and opened
in Chromium. Entry-file presence matters in addition to Flutter's compile status.

## Acceptance boundary

Widget rendering and Chromium checks do not substitute for native Windows 11,
macOS, Android or iOS device acceptance. OS font rasterization, mixed DPI,
platform permissions, native title-bar behavior, accessibility services and live
remote sessions still need those environments. Current-host checks do not claim
that every native device or every remote-session state has been exercised.
