# DualSense Desk

English · [简体中文](README.zh-CN.md)

Forgot which shortcut connects your DualSense to your console, tablet, or Mac? Plug the controller into your Mac with a USB data cable. DualSense Desk reads its four saved Bluetooth pairing slots. Give each address a name once, and the app will recognize it the next time it appears, even on another controller.

![Paired Devices showing the four saved slots on a sample DualSense](docs/images/paired-devices.png)

## Read your pairings

1. If you want to preserve all four existing pairings, open **Settings** before plugging in the controller. On supported systems, turn off **Automatically pair controllers over USB**. Changing this Mac-wide setting asks for administrator approval and briefly restarts Bluetooth. Reading slots still works with automatic pairing turned off.
2. Connect a standard PS5 DualSense over USB. Click its picture and open **Paired Devices**. The four rows follow the controller's slot order: **01 △**, **02 ○**, **03 ×**, **04 □**.
3. Click the pencil or **Name** to label an address and choose an icon. When you switch to Bluetooth or disconnect, the app shows the last successful USB reading for that controller.

To change a pairing, use the controller's own pairing shortcut, then plug it back in to refresh. The device library keeps your labels. To remove a label, open **Device Library** and select a device. The app checks the saved slots on all known controllers before allowing removal.

## See and test your controllers

| Select a controller | Test live input |
| --- | --- |
| [![Controller gallery with a rotatable DualSense](docs/images/controllers.png)](docs/images/controllers.png) | [![Input Test with a two-dimensional button diagram](docs/images/input-test.png)](docs/images/input-test.png) |
| Browse controllers, rotate the model, set its finish, and check connection and reported battery level. | Press buttons, move sticks, squeeze triggers, or touch the pad to see the input. Available readings depend on the USB or Bluetooth report. |

Screenshots use fictional device names and simulated controller input. The interface is available in English and Simplified Chinese, with system, light, and dark appearance settings.

## Install

Download the universal DMG from [GitHub Releases](https://github.com/Alex-wangyang/DualSenseDesk/releases). Open it and drag **DualSense Desk** to **Applications**. The download includes a SHA-256 checksum. The v0.6.1 binary is ad-hoc signed and has not been notarized by Apple. Gatekeeper may prevent it from opening. You can also build it yourself.

The app targets **macOS 13 or later** on Apple silicon and Intel. Four-slot reading was tested on standard DualSense hardware (USB product ID `0CE6`, firmware `0630`). DualSense Edge compatibility is unverified. The USB auto-pairing setting was tested on macOS 27.2.1 and depends on system behavior that can vary by macOS version.

## Build from source

With Apple's Command Line Tools installed, run these commands from the repository root:

```sh
make test
open build/DualSenseDesk.app
```

`make package` also builds and verifies a universal DMG and writes its checksum in `build/`. The tests use synthetic controller reports, isolated device libraries, and a temporary preference domain. They can run without a physical controller.

## Data and iCloud

Controller readings and device labels are stored in `~/Library/Application Support/DualSenseDesk/`. The optional **Sync with iCloud Drive** setting shares your controller list, finishes, pairing history, device names and icons, and interface preferences through the **DualSense Desk** folder in your iCloud Drive. Each Mac uses its own live input, connection state, and USB auto-pairing setting.

## License and credits

DualSense Desk's original code is available under the [MIT License](LICENSE). The controller model is by Taohid Animation, adapted through DualSense Studio under CC BY 4.0. Haptic test code incorporates work from PS5MacCompanion under MIT. DualSense Desk is an independent project unaffiliated with Sony Interactive Entertainment. [Model credits and modifications](Resources/Model-Credits.txt) · [PS5MacCompanion license](Resources/PS5MacCompanion-LICENSE.txt)
