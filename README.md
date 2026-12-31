# Daymark

<img src="Daymark/Assets.xcassets/CalendarMark.imageset/CalendarMark.png" width="88" alt="Daymark calendar showing 28">

[![Daymark iOS](https://github.com/mute417/Daymark/actions/workflows/ios.yml/badge.svg)](https://github.com/mute417/Daymark/actions/workflows/ios.yml)

Daymark is a SwiftUI countdown and anniversary app for **iPhone and iPad running iOS or iPadOS 17 or later**. A narrow window uses a navigation stack. A regular-width window shows the list and detail side by side. Both respond to resizing, rotation, and the system safe areas.

## Get an iPhone or iPad build

1. Open [Daymark iOS in Actions](https://github.com/mute417/Daymark/actions/workflows/ios.yml) and choose a successful run. To compile on demand, choose **Run workflow** on `main`. The optional app identifier and App Group fields are public build settings. Never enter secrets.
2. Under **Artifacts**, download **Daymark-unsigned-ipa-xcode27** for the newest widget family, or **Daymark-unsigned-ipa** for Xcode 26. The workflow checks that all three device binaries are arm64 and target iOS 17 and newer.
3. Unzip the download. Sign **Daymark-unsigned.ipa** for the full app, both widgets and the share extension. **Daymark-app-only-unsigned.ipa** omits both extensions for signers that only support an app. The `signing` folder contains the capability requests for each target. These files contain no signing identities or private keys.
4. Download the **Daymark-screenshots** artifacts to see the tested layouts. Each device has its own suffix. **Daymark-test-results** contains the corresponding Xcode result bundles. Build uploads happen before simulator checks finish.

GitHub runs the workflow on pushes, pull requests and manual requests. [Standard hosted runners are free for public repositories](https://docs.github.com/en/actions/concepts/billing-and-usage). Runner availability and concurrency limits still apply. GitHub does not need your Apple account or signing keys.

## Sign the full app

An unsigned IPA needs valid Apple signing before installation. For automatic widgets and the share inbox, register **one App Group** with your Apple development team. Use the **same group** in all three target signatures and provisioning profiles. [Apple’s App Groups guide](https://developer.apple.com/documentation/xcode/configuring-app-groups) explains registration. Each entitlement must be included in the signature and allowed by the profile. [Apple’s provisioning profile guide](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)

| Target | Default bundle ID | Default App Group |
| --- | --- | --- |
| Daymark | `com.daymark.app` | `group.com.daymark.app` |
| DaymarkWidgetExtension | `com.daymark.app.widgets` | `group.com.daymark.app` |
| DaymarkShareExtension | `com.daymark.app.share` | `group.com.daymark.app` |

- If those identifiers are unavailable, enter your registered main app identifier and group under **Run workflow**. A blank group defaults to `group.` followed by the main identifier. The main app requests Time Sensitive Notifications and CloudKit using `iCloud.` followed by its identifier.
- For Xcode builds, change `DAYMARK_BUNDLE_ID` and, if necessary, `DAYMARK_GROUP_ID` in [project.yml](project.yml). Use the same team for all three targets. Confirm **Signing & Capabilities → App Groups** on each.
- To check a locally signed development or ad hoc build on a Mac, extract the IPA and run `python3 Scripts/check_signing.py /path/to/Payload/Daymark.app`. The script checks each signature and embedded profile locally.
- Back up existing data before changing signing identifiers. An existing app-only database continues to drive the widget if the new shared container is empty. A different app identifier or team can change which data iOS makes available.

### Widget setup

Open the signed app once, save a future countdown, and enable **Settings → Show in Widgets & Siri**. Add **Next countdown** on the Home or Lock Screen. This widget reads a small shared snapshot that omits notes, attachments, exact locations, archived events and previously private events. The small family also supports StandBy and compatible CarPlay displays. The Apple Watch design in the app is a preview.

**Settings → Refresh Widgets** requests a WidgetKit update and reports a missing group. If the extension is installed but your signer cannot provision App Groups, choose **Custom Countdown** instead. Touch and hold it, choose **Edit Widget**, and set its title and date. Custom widgets are independent of the app database. The app-only IPA cannot install widgets.

## Use Daymark

- **Countdowns** starts empty. Tap **+** to create an event. Choose an all-day date or an exact time, a time zone, a calendar and an optional weekly, monthly or yearly repeat. Counts include weekends. Long-press a card to edit, pin, archive or restore it. Choose Bar, Collage or Grid in the header.
- **Calendar** shows colored dots for active countdowns and their repeats. Swipe or use the arrows to change month. Tap a day to see its events, the month title to jump to a date, or **Today** to return.
- **Background → Photo** opens a framing screen. Drag to reposition, pinch to zoom or use the zoom buttons. Preview the framing on three card shapes. Tap **Done**, then save the countdown.
- **Location** opens a map. Type in the top address field, tap the map, or pan and choose **Pin Center**. Only **My Location** requests access to the device position. Reverse address lookup needs a network connection. Pins still work offline. Tap a saved location, map or **Directions** to view it or request a route in Apple Maps, Google Maps or Waze. A web link can open in a browser if the app is missing.
- **Memory Timeline → +** attaches a photo and a video up to 64 MB to each dated memory. Text is optional when media is attached. Photos are stored as optimized JPEG copies up to 2,048 pixels on the long side. Saving a copy to Photos requires add-only permission. Deleting from Daymark leaves Photos untouched.
- **Delete** uses the top-right trash button. Confirm deletion, cancel, or choose **Save Media & Delete** to copy attached media to Photos first. A failed save keeps the countdown. For shared events, manage the invitation in Settings before deletion.
- **Reminders** use offsets of 0, 1, 3, 7 or 30 calendar days. All-day reminders arrive at 9 a.m. in the event’s time zone. The app schedules the next 60 distinct alerts and replenishes them on launch and edits.
- **Settings → Lock** enables app-wide Face ID, Touch ID or the device passcode. Authentication is required at cold launch and when iOS reports a device lock through its [data protection notifications](https://developer.apple.com/documentation/uikit/uiapplication/protecteddatawillbecomeunavailablenotification). Switching apps alone keeps the session open. App lock hides reminder titles. Turn off **Show in Widgets & Siri** to hide automatic previews outside the app. Previous private events remain excluded from these previews.
- **Settings → Share with iCloud** lets you invite read-only viewers individually. A shared record includes the title, label, schedule, calendar, time zone and location including its pin. Notes, media and reminders stay local. For distribution, test between two iCloud accounts and deploy the CloudKit schema for the `DaymarkShares` zone and `SharedCountdown` record type.

## Bring in notes and mail

Daymark imports the content you select. Apple does not expose a general [iOS Notes API](https://developer.apple.com/forums/thread/813810), and [MailKit](https://developer.apple.com/documentation/mailkit.md) is for macOS. Daymark never asks for your mail password.

- **Apple Notes** — Choose **Share → Send a Copy → Daymark**. Review the text and tap **Save**, then open Daymark. [Apple’s instructions for sending a copy](https://support.apple.com/guide/iphone/iphe4d04f674/ios)
- **Apple Mail, Gmail and other clients** — Share selected text or a supported attachment to Daymark. When an app hides the Share command, copy the relevant text and open **Import → Email → Paste**. You can also open a saved EML file or a PDF with selectable text.
- **Shared with Daymark** — Open a saved selection in Import, review its dates, or use it as notes. For an existing countdown or memory, tap the insert button next to the notes field. Shared copies stay on the device until you remove them.
- **Shortcuts** — Pass text from a chosen note, message or Share Sheet to **Import Text into Daymark**. This also works with the app-only build. Review the draft in Daymark.
- **Calendar and Reminders** — Grant permission to browse a list of events or reminders and import one. **Documents** reads ICS, PDF, EML, RTF, Markdown and text files.
- **Backup & export** — Export one occurrence per active countdown to ICS, or create a JSON backup including media, reminders, archived dates and memories. Restore merges missing IDs and accepts older Daymark backups. Invitations stay with the original account. Keep exports private because the files are readable.

## Build and test on a Mac

Install Xcode with iOS simulators and [XcodeGen](https://github.com/yonaskolb/XcodeGen), then run the following from the checkout.

```sh
brew install xcodegen
xcodegen generate
open Daymark.xcodeproj
```

Select the **Daymark** scheme and a simulator. Use **Product → Test** for XCTest and XCUITest. Use `bash Scripts/ci.sh` for the full workflow, or pass `build` or `test` for one stage. The CI matrix targets iPhone SE, iPhone 17 Pro Max, iPhone Duo, iPad mini and iPad Pro, depending on the runtimes installed. Tests use an in-memory store and simulated authentication. Confirm Face ID, actual device locking, photo permissions, external map handoff, signed widgets and iCloud invitations on hardware.
