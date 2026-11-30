# MetapiM

Flutter iOS client for your self-hosted [Metapi](https://github.com/wyf9661/metapi) server. Publication target: https://github.com/zzXan/MetapiM.

## Implemented source

- Flutter connection form, Keychain-backed saved connection, authenticated validation.
- WebView loads the server UI; web updates arrive from the server, not an embedded frontend copy.
- Origin-restricted navigation and web session bootstrap using the existing server auth keys.
- Returning to the app does not reload the WebView. Pull down from the top and release to refresh. This checks the configured LAN address again; if the address does not change, the current page is reloaded in place. Any polling built into the Metapi website itself is unchanged.
- The medium/large WidgetKit dashboard displays today's API cost, request and failure counts, cache hit rate, an hourly call chart, relay-site balances, latency, token totals and last update time.

Activity aggregates grouped proxy logs from local midnight to the snapshot time; changes compare yesterday through the same local time. The main curve shows every elapsed hourly bucket, including the current partial hour; card sparklines retain at most the last six buckets of today. The API cost total uses `summary.totalCost` from the Metapi log-summary endpoint for the same window, independently of pagination. If the summary is unavailable, the widget falls back to summing complete per-row `estimatedCost` data. The hourly cost sparkline still uses per-row data and leaves unknown buckets blank. The widget sums `cacheReadTokens` and divides by the summed effective input for rows with known cache usage (`cacheRead + cacheCreation > prompt ? prompt + cacheRead + cacheCreation : prompt`). If the bounded read is incomplete, the server-provided request count remains available when known; metrics requiring complete logs are not inferred. Older snapshots are never shown as today's statistics.

The weekly request tile uses the grouped log count from Monday midnight in the device time zone, compared with the same point last week. Its sparkline still shows today's recent hourly activity. The other comparisons use yesterday through the same local time. Relative changes are `(current - baseline) / baseline × 100%`; a zero baseline with a nonzero current value and a missing baseline are labeled separately. Cache hit rate changes are in percentage points.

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
