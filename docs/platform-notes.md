# Platform notes

## Linux display requirements

Run Camellia Remote in a logged-in graphical desktop session. X11 generally offers the broadest capture and input support. On Wayland, accept any screen-sharing prompt and select the display or window you want to share. Available capture and input features depend on the desktop and its permissions.

If the screen is blank or remote input fails, check which session type you are using and confirm that the host's desktop is available. For an unattended or headless host, ask the system administrator to configure a supported graphical session.

## macOS permissions

The universal package supports macOS 10.15 or later on Intel and 11.0 or later on Apple Silicon.

On the Mac being controlled, open **System Settings → Privacy & Security** (or **System Preferences → Security & Privacy** on older macOS). Allow Camellia Remote to record the screen to share the display and grant Accessibility permission to accept remote input. Reopen Camellia Remote when macOS asks. If permissions stop working after replacing the app, remove the old permission entry and add the current app again.

## Windows privileges and services

Use your normal account to connect. Installing the Client or changing its background service can prompt for administrator approval. Check that the prompt is for the Camellia Remote package you downloaded before approving it.

If the Client shows that the service is stopped, open the service controls in Settings. On a managed computer, ask your administrator to start the service.

## Mobile background behavior

iOS and iPadOS support starts at version 13. Android and iOS can suspend networking, capture, or notifications in the background. If you lose a session after locking the device or switching apps, reopen Camellia Remote to reconnect.

## Support information

Record the version from **About**, the operating system, the time of the failure, and whether the connection was direct, relayed, or through Nearby Devices. On Linux, also include the desktop and session type.

Use `camellia-remote --support-bundle /path/to/new-support.tar.gz` on desktop to collect system details and a limited log excerpt. Review the archive before sharing it and remove private details.
