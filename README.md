# Daymark

<img src="Daymark/Assets.xcassets/CalendarMark.imageset/CalendarMark.png" width="88" alt="Daymark calendar showing 28">

[![Daymark iOS](https://github.com/mute417/Daymark/actions/workflows/ios.yml/badge.svg)](https://github.com/mute417/Daymark/actions/workflows/ios.yml)

Daymark is a SwiftUI countdown and anniversary app for **iPhone and iPad running iOS or iPadOS 17 or later**. A narrow window uses a navigation stack. A regular-width window shows the list and detail side by side. Both respond to resizing, rotation, and the system safe areas.

## Build on GitHub from Windows

1. Open [Daymark iOS in Actions](https://github.com/mute417/Daymark/actions/workflows/ios.yml). Pushes and pull requests start the workflow automatically. To build again, choose **Run workflow** on `main`.
2. Open the run and scroll to **Artifacts**. Download **Daymark-unsigned-ipa-xcode27** for the newest widget family or **Daymark-unsigned-ipa** for the Xcode 26 build. Unzip either file to get `Daymark-unsigned.ipa`. Both target iOS 17 and later.
3. Both packages require signing before installation. Choose **Daymark-unsigned.ipa** for the app and widget. Choose **Daymark-app-only-unsigned.ipa** if your signing setup only supports the main app. A physical device needs valid identifiers and provisioning profiles for the capabilities you use.
4. Download **Daymark-screenshots** to see the simulator screens, or **Daymark-test-results** for Xcode result bundles. On failures, **build-logs** contains the diagnostics. Each device has its own artifact suffix.

The workflow uses standard macOS runners. It checks the device binaries, both supported device families, minimum OS, launch screen and widget before uploading each IPA. Separate jobs test iPhone SE, iPhone 17 Pro Max, iPad mini, iPhone Duo and iPad Pro when available. The SE job prefers an older supported runtime. An IPA can be present even if a later simulator check fails. A green workflow indicates that all steps passed. No signing keys or Apple account credentials are required by the workflow.

## Open in Xcode

Use a Mac with Xcode, the iOS SDK, an iPhone simulator, an iPad simulator, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open Daymark.xcodeproj
```

Select the **Daymark** scheme, then a simulator, and run. Use **Product → Test** to run XCTest and XCUITest. For the same build commands as GitHub Actions, run `bash Scripts/ci.sh`, or pass `build` or `test` to run one stage. The repository stores `project.yml` as the source for the Xcode project.

### Device signing and sharing

- Set `DAYMARK_BUNDLE_ID` in `project.yml` to a unique reverse-DNS identifier and regenerate the project. The app, widget, App Group, and iCloud container identifiers derive from that value. Use the same development team for both targets.
- Enable the matching [App Group](https://developer.apple.com/documentation/xcode/configuring-app-groups) on both targets and the iCloud CloudKit container and Time Sensitive Notifications on the app. Without the shared container, the app uses its own SwiftData store. A local-only build cannot feed the widget or share events through iCloud.
- Test CloudKit invitations between two iCloud accounts in the same CloudKit environment. The app uses a custom zone named `DaymarkShares` with a `SharedCountdown` record type. Deploy the development schema to production before distribution. Only a countdown’s title, short label, date, calendar settings, recurrence, business-day preference and location are shared with invited viewers.
- If your signing tool cannot provision the extension, exclude `DaymarkWidgetExtension.appex` while signing. Preserve a JSON backup before switching between local and App Group installations.

## Try Daymark

The first launch shows an empty timeline. Tap **+** or open **Import** to review an example, then save it. Use the layout menu to switch between Bar, Collage and Grid. Long-press a card to edit, pin a hero or archive it. **Memories** keeps the archived occurrence and its notes. Restore returns the event to the active list.

- **Dates** support all-day and precise times, weekly, monthly and annual recurrences, Gregorian, Chinese, Islamic and Indian calendars, time zones and Monday–Friday business days. Public holidays are counted as weekdays when applicable.
- **Reminders** use offsets of 0, 1, 3, 7 or 30 calendar days. All-day alerts fire at 9 a.m. in the event’s time zone. Daymark queues the next 60 distinct alerts and replenishes them when opened or edited.
- **Privacy** uses device authentication to unlock individual countdowns. Backgrounding locks them again. Private titles are excluded from notification text, Siri and widgets. The lock controls access in the app. It does not separately encrypt the database.
- **Import** reads calendars and reminders with permission. Paste notes or confirmation emails, or select a text file, an ICS calendar or a PDF with selectable text. Review the detected date before adding it.
- **Export** creates an ICS snapshot with one occurrence per active event. JSON backup also preserves photos, reminders, archived dates and memories. Restore merges missing IDs. Locked events stay out of exports, and unlocked private events require explicit inclusion. Store exported files securely because their contents are readable.
- **Widgets** feature the next public event on Home and Lock Screens. Compatible StandBy and CarPlay displays use the small widget. Daymark shows an Apple Watch layout preview inside the app. There is no separate watchOS target.

## Project layout

| Path | Contents |
| --- | --- |
| `Daymark/` | App lifecycle, views, editor, sharing, local alerts and imports |
| `Shared/` | SwiftData models, calendar arithmetic, theme matching and shared storage |
| `DaymarkWidgetExtension/` | Widget timelines, display families and links to the app |
| `DaymarkTests/`, `DaymarkUITests/` | Calendar, reminder, backup, persistence and interface tests |
| `Scripts/ci.sh`, `.github/workflows/ios.yml` | Xcode generation, unsigned packaging and simulator runs |
