# MetapiM

Flutter iOS client for your self-hosted [Metapi](https://github.com/wyf9661/metapi) server. Publication target: https://github.com/zzXan/MetapiM.

## Implemented source

- Flutter connection form, Keychain-backed saved connection, authenticated validation.
- WebView loads the server UI; web updates arrive from the server, not an embedded frontend copy.
- Origin-restricted navigation and web session bootstrap using the existing server auth keys.
- Returning to the app does not reload the WebView. Pull down from the top and release to refresh. This checks the configured LAN address again; if the address does not change, the current page is reloaded in place. Any polling built into the Metapi website itself is unchanged.
- The medium/large WidgetKit dashboard displays today's API cost, request and failure counts, success rate, an hourly call chart, relay-site balances, latency, token totals and last update time.

Activity aggregates grouped proxy logs from local midnight to the snapshot time. The main curve shows every elapsed hourly bucket, including the current partial hour. The API cost total uses `summary.totalCost` from the Metapi log-summary endpoint, independently of pagination, and falls back to complete per-row cost data when the summary is unavailable. If the bounded read is incomplete, the request count remains available when known; metrics requiring complete logs are not inferred. Older snapshots are never shown as today's statistics.

The four cards use today's server log summary and compare with yesterday at the same local time. Their sparklines show the last seven calendar days in the device time zone (six complete days plus today so far), oldest first, leaving missing days blank. The summary counts log attempts; the main hourly chart keeps using the grouped request list. Success rate is successful logs divided by total logs and is unavailable when there are no logs; its change is in percentage points. The chart retains only the latest hourly marker. Footer comparisons are on the third row; latency above 1000 milliseconds is shown in seconds.

For counts, costs, latency and tokens, widget comparisons show the normalized difference `(today − yesterday) / max(today, yesterday) × 100%` over matching local clock windows, not conventional growth relative to yesterday. Swapping the periods reverses the sign without changing the magnitude. Results range from −100% to +100%; two known zeros show `0%` and missing data shows `—`.

The relay-site balance panel reads each site's `name` and `totalBalance` from `/api/sites`, matching the web Sites page. It shows up to three sites on medium widgets and four on large widgets, sorted by balance. Bars compare positive balances with the highest displayed balance; the amounts are not call percentages. Missing balances show a dash. The server is not modified.

Widget snapshots refresh on initial connection, on manual refresh, and independently through the WidgetKit timeline. The widget also has its own refresh button. Failed refreshes retain the last successful snapshot. iOS controls the actual timeline refresh schedule.

## Build

Flutter stable, Xcode and CocoaPods on macOS are required:

```sh
flutter create --platforms=ios --org com.zzxan --project-name metapi_m .
rm -f test/widget_test.dart
flutter pub get
flutter build ios --config-only --no-codesign
gem install xcodeproj --no-document
ruby scripts/configure_ios.rb
(cd ios && pod install)
flutter analyze --no-fatal-infos
flutter test
flutter build ios --release --no-codesign
```

The GitHub Actions workflow uploads `MetapiM-unsigned.ipa` as its only build output. No Android/APK job is included. The packaging step adds certificate-free ad-hoc signatures so SideStore can read the embedded App Group declaration from both the app and Widget binaries. CI checks both declarations before creating the IPA. These are not device-installable signatures: import the IPA into SideStore, keep the Widget extension, and let SideStore authorize the same App Group for both bundles under your team. Open MetapiM after installation and pull down from the top of the page to refresh the widget snapshot.

The local Swift tests cover the snapshot and the HTTP client; the JavaScript tests cover the pull gesture. Test installation, WebView behavior and the actual WidgetKit layout on iOS after building and signing.

Legacy Swift-only prototypes are not used by the Flutter build and remain as reference material pending cleanup.
