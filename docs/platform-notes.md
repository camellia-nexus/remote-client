# Platform notes

## Linux display requirements

Desktop capture and input support depend on the active desktop session. X11 is the broadest supported path in this baseline. Wayland behavior depends on the compositor, PipeWire portal, and permissions supplied by the distribution. A login-screen or headless session may require an operator-managed X server and display-manager configuration.

Do not weaken device permissions globally. Add the current user only to narrowly required groups, verify the distribution's package ownership, and restart the session after a permission change. If capture, input, audio, or hardware acceleration fails, collect sanitized logs and open a reproducible issue with the distribution, desktop environment, session type, and GPU stack.

## macOS permissions

The supported macOS product baseline is 10.15 or later. The x86_64 slice is
built for 10.15; the Apple Silicon slice is built for its architecture minimum,
macOS 11.0. CocoaPods and the Flutter Xcode project retain the product baseline,
while Rust and native C/C++ tooling clamp the arm64 slice to 11.0. The universal
package therefore supports 10.15 on Intel and 11.0 on Apple Silicon.

Apple CI and release builds use the `macos-15` hosted image and its installed
Xcode. An exact Xcode version and SDK discovery gate are not currently pinned.
CI builds the iOS Rust library and an unsigned iOS archive, and checks tracked
source mutation. Validate the chosen compiler/SDK against the locked plugins
when the hosted runner changes. Apple plugin resolution uses exactly CocoaPods 1.17.0 and committed
iOS and macOS locks. Project-level Swift Package Manager integration is
explicitly disabled while the current plugin graph contains CocoaPods-only
implementations and mutable package branches. Both Xcode projects inherit
plugin linkage from CocoaPods, and policy checks reject stale package-manager
markers, hard-coded plugin frameworks, or lock/tool version drift. GPU
validation and the iOS LLDB configuration remain committed.
The iOS executable links the Rust static library through a stable,
application-owned C ABI anchor; Flutter Rust Bridge's optional generated C
header is not part of that link contract.

Screen Recording and Accessibility consent is granted by macOS to the exact signed application identity. After replacing or re-signing an application, remove stale consent entries if necessary, reopen Camellia Remote, and grant only the permissions required for the enabled features. Public distribution also requires an appropriate Developer ID signature and notarization; private/internal signing remains valid for controlled environments whose trust policy accepts it.

## Windows privileges and services

Install and service operations may require elevation. Normal interactive use should remain at the caller's standard token. Verify the package digest and signer before approving an elevation prompt. Controlled deployments may use a private Authenticode chain; a public release should use a publicly trusted code-signing identity.

For release acceptance, open the signed package with a standard user, then verify service installation, cancellation of an elevation prompt, tray exit and application uninstall. Reopen after a service restart and confirm the displayed status matches the host service.

## Mobile background behavior

The supported iOS/iPadOS baseline is 13.0 or later. Android and iOS may suspend networking, capture, or notification delivery according to operating-system policy. Enable background capabilities only when needed and review the permission explanation shown by the platform. Store releases require their own privacy declarations and platform acceptance testing.

## Support information

Record the version and platform from About, along with the failure time and the affected connection path. On desktop, client logs are per account or service. The default macOS directory is `~/Library/Logs/<app-name>` and the Linux directory is `~/.local/share/logs/<app-name>`. Windows stores logs in the `log` subdirectory of the Camellia Remote configuration directory for the relevant account. Share only the relevant interval and remove credentials, file names, clipboard contents, and personal identifiers.

Use `camellia-remote --support-bundle /path/to/new-support.tar.gz` to collect system details and a bounded, redacted log tail. Review the archive locally before sharing it with support.
