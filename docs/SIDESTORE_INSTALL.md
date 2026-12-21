# Linux + SideStore installation path

This is the approved free-account route for installing the development IPA on the iPhone. It is not an App Store release and does not establish physical-device compatibility; that evidence belongs to P11.

## Compatibility and constraints

- Target device: iPhone 12, currently reported as iOS 27.
- App bundle ID: `com.no1xo.SwiftUICloudDev`; deployment minimum: iOS 17.0; device architecture: arm64.
- The CI artifact is intentionally **unsigned**. SideStore/iloader performs local signing with the user's Apple Account. No Apple credentials, 2FA codes, certificates, provisioning profiles, or pairing files are sent to GitHub.
- Free-account sideloading is subject to Apple's provisioning limits and short-lived signing (typically 7 days); refresh requires SideStore's LocalDevVPN and Wi-Fi.
- Keep the IPA and checksum together. Verify SHA-256 before importing.

## 1. Install SideStore from Kali Linux

1. Install the USB device multiplexer if it is not already present:

   ```bash
   sudo apt update
   sudo apt install usbmuxd
   ```

2. Download iloader only from its [official releases](https://github.com/nab138/iloader/releases/latest). For typical x86-64 Kali, select `iloader-linux-amd64.AppImage`; for ARM64, select the matching ARM64 AppImage.
3. Make the downloaded AppImage executable and launch it:

   ```bash
   chmod +x ./iloader-linux-amd64.AppImage
   ./iloader-linux-amd64.AppImage
   ```

4. Unlock the iPhone, connect it by USB, accept **Trust This Computer**, and enter the passcode if prompted. Confirm it appears in `lsusb`.
5. In iloader, sign in with the Apple Account locally, select the iPhone, and choose **Install SideStore (Stable)**. Never share the password or 2FA code in chat or repository files.

If iloader does not detect the phone, check that `usbmuxd` is running and consult the [official SideStore Linux prerequisites](https://docs.sidestore.io/docs/installation/prerequisites). The documented foreground troubleshooting mode is `sudo usbmuxd -v -f` after stopping the service; use it only if normal service detection fails.

## 2. Complete SideStore setup on iPhone

1. In **Settings → General → VPN & Device Management**, trust the developer app associated with the Apple Account used by iloader.
2. Enable **Developer Mode** under **Settings → Privacy & Security** if iOS requests it; allow the restart and confirm with the passcode.
3. Install **LocalDevVPN** from its official App Store listing or SideStore's documented source, then connect it. SideStore requires this VPN for install, update, and refresh.
4. Open SideStore, sign in with the same Apple Account, go to **My Apps**, and refresh the SideStore entry once.

For current iOS versions, follow the matching iOS 18+ steps in the [official SideStore install guide](https://docs.sidestore.io/docs/installation/install).

## 3. Import the development IPA

1. Download the GitHub Actions artifact named `ios-device-ipa-unsigned` from a successful `iOS CI` run. Extract it; it contains `SwiftUICloudDev-unsigned.ipa`, `SHA256SUMS`, and `BUILD-INFO.txt`.
2. Verify the checksum on Kali:

   ```bash
   sha256sum -c SHA256SUMS
   ```

3. Transfer the IPA to the iPhone (for example, through Files) or use iloader's **Import IPA** function over USB.
4. In SideStore, tap **+**, select the IPA from Files, and allow SideStore to sign and install it using the Apple Account. Keep LocalDevVPN connected and Wi-Fi enabled.
5. Open the app and record any installation, launch, permission, or runtime error for P11 validation.

Do not delete an existing app with the same bundle ID merely to retry an update; preserve local data first.

## 4. Refresh and account limits

- Free provisioning profiles expire after a short period (typically 7 days); refresh in SideStore before expiry.
- LocalDevVPN must be connected for refresh/install/update, and the phone must have Wi-Fi connectivity.
- Free Apple Accounts have limited sideloaded app slots and App IDs per week. If SideStore reports a provisioning limit, do not repeatedly revoke certificates; inspect the error and wait for the limit window or deliberately remove an unused sideloaded app.
- iOS 27 is within the documented modern iOS installation flow, but successful installation/launch of this specific app on the iPhone 12 remains unverified until P11.

## Official references

- [SideStore prerequisites (Linux, usbmuxd, VPN)](https://docs.sidestore.io/docs/installation/prerequisites)
- [SideStore installation guide](https://docs.sidestore.io/docs/installation/install)
- [iloader official releases and IPA import](https://github.com/nab138/iloader/releases)
