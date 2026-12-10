# SussyNotch

SussyNotch is a personal fork of [Boring Notch](https://github.com/TheBoredTeam/boring.notch) based on the [2.8-rc.2 interface](https://github.com/TheBoredTeam/boring.notch/releases/tag/v2.8-rc.2).

## What's different in SussyNotch

| Feature | SussyNotch changes |
| --- | --- |
| Notch sizing | Set the closed notch width from 185 to 360 pt and the custom height up to 80 pt. The custom height also applies to the idle notch on external displays. |
| Mission Control | The notch slides up when Mission Control opens and slides down when it closes on external displays. Choose the animation speed or switch instantly. The hover expansion runs independently of the slide. |
| System HUD | Set how long the HUD stays visible and how much the built-in volume and brightness keys change per press. Permission checks target the process that intercepts media keys. |
| External displays | Adjust combined brightness, hardware brightness, software brightness, and hardware contrast per supported display. These controls use the [BetterDisplay integration API](https://github.com/waydabber/BetterDisplay/wiki/Integration-features,-CLI) and require BetterDisplay to be running. |
| HUD feedback | Value changes animate independently of the HUD entrance and exit. Rapid slider changes are coalesced before sending commands. If the target display has no notch window, the HUD appears on a display that does. |
| Updates and issues | Build updates from this fork. The in-app GitHub and bug report links point to SussyNotch. |

During development, volume and brightness HUDs, Mission Control, and hardware brightness reads and writes were checked on a setup with an MSI MD342CQP and an LG UltraFine.

## Settings

- **Settings → Notch → Sizing** sets the closed width. Choose **Custom height** for the appropriate display type to set the height.
- **Settings → Notch → Window** controls Mission Control visibility and slide speed.
- **Settings → OSD** enables **Replace System OSD** and configures providers, appearance, key steps, and display duration.
- **Settings → OSD → External displays** selects a display and exposes its supported brightness and contrast controls. Set **Brightness Source** to **BetterDisplay** to show BetterDisplay brightness events in the notch.

Media-key interception requires authorization for the running app in **System Settings → Privacy & Security → Accessibility**. On macOS 27.2, the setting is named **Device Control and Data Access**. After rebuilding a locally signed copy, macOS may show the old permission entry as enabled. If the app reports that media-key replacement is inactive, remove the old entry, add the exact `.app` you're running, and relaunch it. [Apple’s accessibility permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

## Build from source

You'll need macOS 15.6 or later and Xcode 26 or later. The fork was checked with Xcode 27.2.

```bash
git clone https://github.com/VuxSussy/sussynotch.git
cd sussynotch
open boringNotch.xcodeproj
```

Select the `boringNotch` scheme and click **Run** in Xcode. Use a suitable development signing identity for the app and its bundled frameworks when running a standalone build.

Run the test suite with:

```bash
xcodebuild -project boringNotch.xcodeproj -scheme boringNotch \
  -configuration Debug -destination 'platform=macOS' test
```

## Credits and license

Thanks to [TheBoredTeam](https://github.com/TheBoredTeam/boring.notch) and the authors of [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) and [NotchDrop](https://github.com/Lakr2003/NotchDrop). The original icon is by [@maxtron95](https://github.com/maxtron95). See the [GPL-3.0 license](LICENSE) and [third-party licenses](THIRD_PARTY_LICENSES).
