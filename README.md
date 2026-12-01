# Camellia Remote Client

Camellia Remote lets you view and control another device, transfer files, and connect to devices on the same network. Use it on devices you own or have permission to administer.

## Install the client

Download the package for your device from [GitHub Releases](https://github.com/camellia-nexus/remote-client/releases). Use the `SHA256SUMS` file for that release to check your download.

| Device | Choose |
| --- | --- |
| Windows x64 | MSI for installation, or the portable EXE for interactive use. |
| Mac | Universal DMG. See [macOS permissions](docs/platform-notes.md#macos-permissions) if the Mac will share its screen or accept remote input. |
| Linux x64 | DEB on a Debian-based system, AppImage, or the tar archive. See [Linux display requirements](docs/platform-notes.md#linux-display-requirements) for capture and input. |
| Android ARM64 | An APK signed by your distributor. AAB files are for app distribution. |
| Browser | Open the `/webui/` address provided by your administrator. |

## Connect to a device

1. Open the Client on both devices and complete the host's screen-sharing and input permissions as needed.
2. Use the network settings provided by your administrator. For a connection on the same local network, you can use **Nearby Devices** below.
3. On the controlling device, enter the ID shown on the host. Follow the host's connection approval or password prompt.

### Nearby Devices

For a standalone connection on a local network, enable network discovery and direct IP access on the host. Select the host in **Nearby Devices**. When prompted to verify the device, compare the fingerprint shown with the fingerprint in the host's **About** page.

Desktop video adapts automatically. On a trusted, directly attached IPv4 network, both native devices can opt into **Allow plaintext LAN video**. The session shows when it uses this mode. Login and control traffic stay encrypted.

## Connect to your own servers

Open **Settings → Network → ID/Relay Server** and use the values from your administrator. A typical native setup looks like this.

| Field | Example | Purpose |
| --- | --- | --- |
| **ID Server** | `id.example.com:21116` | Finds and registers devices. |
| **Relay Server** | `relay.example.com:21117` | Used when a session needs to go through a relay. Where this field is available, fill it in if your administrator supplies a separate value. |
| **API Server** | `https://api.example.com` | Account sign-in, address book, and device management. |
| **Key** | Contents of Server's `id_ed25519.pub` | Verifies the server. Get it from your administrator. |

The Web console gets its connection settings from Management. To deploy your own service, start with the [Server deployment guide](https://github.com/camellia-nexus/remote-server#production-deployment) and the [Management deployment guide](https://github.com/camellia-nexus/remote-management-server/blob/main/README_EN.md#production-deployment).

## Administration and support

- See the [Management CLI guide](docs/admin-cli.md) for scripted administration.
- See [platform notes](docs/platform-notes.md) for permissions and troubleshooting.
- See [privacy and session data](docs/privacy.md) for what devices and the service may collect. Report security issues through [SECURITY.md](SECURITY.md).

## License

Camellia Remote Client is licensed under [AGPL-3.0-only](LICENSE). See [NOTICE](NOTICE) and [SOURCE_PROVENANCE.json](SOURCE_PROVENANCE.json) for third-party attribution and source information.
