# Finn 1.0 App Privacy answers

**Draft for 1.0 build 1, team ZUQ3ZP29N4.** Check the exact signed archive before entering responses. The [release worksheet](store-1.0.md) lists outstanding checks.

## Proposed answers

App Store Connect > Finn > App Privacy:

1. **Privacy Policy URL:** https://james8464.github.io/finn/privacy.html
2. **Data collection:** choose **No, we do not collect data from this app** after confirming the signed build and public policy.

Export compliance, asked when you attach the build: the project declares `ITSAppUsesNonExemptEncryption = NO` for the app, watch and widget targets. Verify the exact signed archive and answer App Store Connect's export question from that build. Finn does not add its own encryption. The backend reliability update uses the on-device Coach model and does not request Private Cloud Compute.

### Data flows in the release candidate

| Feature | Leaves the iPhone? | Label |
| --- | --- | --- |
| Camera, pose points, rep count | No; processed in memory on the device | not collected |
| Sessions, Awards, plans, profile and Coach conversation | Local storage on the iPhone. Setup can include a name, training location, equipment and past injury notes. Delete all local data clears these records. | not collected |
| Connect Apple Health during setup | With permission, Finn can import biological sex, height and weight. Finishing setup saves the reviewed fields in local profile preferences. Revoking access does not erase the saved profile. | not collected |
| Personalize with Health | With permission, resting heart rate, HRV, VO₂ max, workouts, active energy, steps, sleep, weight and height inform advice and workout suggestions on the iPhone. A saved plan can include adjusted targets and a note about recovery. Raw readings are excluded from set summaries. | not collected |
| Save workouts to Apple Fitness | Finn writes finished workouts to Health on the iPhone. The user controls Health storage and sync. | not collected |
| Spoken reps | No microphone, no recording | nothing to declare |
| Apple Watch mirror and Rhythm | Watch Connectivity sends set status and cues to the paired watch. Rhythm can start a temporary workout and discards it when the set ends. | not collected |
| Widget and Live Activity | An App Group shares the last measured set with the widget. The Lock Screen can display the current exercise, count and elapsed time. | not collected |
| Reword comparison | On-device Foundation Models only | not collected |
| Coach (backend reliability update) | No; on-device Foundation Models can generate replies and workout suggestions using training context. The conversation is stored locally | not collected; no Coach request goes to a server in this build |

The app declares private defaults (CA92.1), shared defaults for the widget (1C8F.1) and elapsed time (35F9.1). The Watch declares private defaults and elapsed time. The widget declares shared defaults. All three declare no tracking or collection. Check the built resources with `verify-archive.sh` and confirm the App Group matches the provisioning profiles. StoreKit handles payments. Finn checks current entitlements. It keeps the last free workout date locally even after Delete all local data to enforce the 14-day interval.

### Coach: what the team must do before the server model can select sets

The backend reliability update deliberately excludes Private Cloud Compute from normal engine selection. The app lacks Apple's managed entitlement; device-level model availability is not evidence that this app may use it. See [Apple's entitlement documentation](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute) and [server-side integration guidance](https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute). Enabling it later requires entitlement approval, a correctly signed build, physical-device verification and another review of these data-flow statements. It is not required for the on-device Coach.

The explicit Claude demo option remains Debug-only. It is outside the release policy and sends requests to Anthropic only when configured with a key. Check its absence in the final Release archive before publishing these answers.

## Historical source audit · October 2026

This section records the October build. Use the release candidate data flows above and the final checks below for the next upload.

### Proposed App Store Connect selection

Choose **“No, we do not collect data from this app”** for the current Finn 1.0 build, if the final upload retains the data flows below. Apple defines collection as transmitting data off the device so the developer or a third-party partner can access it beyond servicing a request. Apple says on-device-only processing is not collected for this label. This is an inference from [Apple's App Privacy Details definitions](https://developer.apple.com/app-store/app-privacy-details/) and the current code, not a published App Store answer.

| Data | Current handling | Developer access |
| --- | --- | --- |
| Camera frames | AVFoundation delivers frames to Vision on the iPhone; no movie or frame file is written | None through the app |
| Pose points and analysis | Held in memory for the set; used for rep count and one provisional cue | None through the app |
| Set summaries and feedback | JSON in the app's local Application Support directory; removable in History | None through the app |
| User-initiated summary export | A text summary of the latest measured set and, when available, its compatible two-set range change opens in the system Share Sheet only after the person taps **Share summary**; the person chooses the destination | None through the app |
| Optional recap | Apple's Foundation Models receives structured comparison facts on eligible devices; no Finn server or third-party model endpoint | None through the app |
| Spoken reps and observation | AVSpeechSynthesizer says the countdown, live rep counts and observations (on by default, Options switch) and reads the on-screen measured cue after a tap, through the system audio route; no microphone input or audio file | None through the app |
| Measured patterns per set | A list of measured patterns (for example "shallowMovements") inside each local set summary, used for the most-frequent-pattern focus | None through the app |
| Validation timing | A local result-screen readout only when Xcode launches with `-finn-validation`; not saved or uploaded | None through the app |
| Health reading for personalization (optional, off by default) | After the person turns on **Personalize with Health** (Options, or the one-time offer after a first measured set) and allows types on Health's sheet, `HKSampleQueryDescriptor` and `HKStatisticsCollectionQueryDescriptor` read heart rate, resting heart rate, HRV, VO2 max, workouts, active energy, steps, sleep, date of birth, weight and height on the iPhone; the watch reads heart rate through a workout session it discards. Values are used in memory for on-screen tips and are not saved or sent | None through the app |
| Apple Health workout (optional, off by default) | After the person turns on **Save workouts to Apple Fitness** and allows it on Health's sheet, `HKWorkoutBuilder` writes one workout per finished session to the HealthKit store on the iPhone: type, start and end, pauses, indoor flag, set count, measured reps, exercise names. Share (write) permission for the workout type; reading is the separate personalization row above. The local session summary records the save date and Health's workout identifier | None through the app |

The app currently has no account, analytics, advertising, support form, cloud sync, microphone capture, or third-party SDK. A 13 October source search found no `URLSession`, `URLRequest`, Network framework connection, web view, or upload path. The Xcode project has no package dependency; its only entitlements are HealthKit on the iPhone and the watch (`Finn/Finn.entitlements`, `Finn/FinnWatch.entitlements`, no clinical records), used to write workouts and, when the person opts in, to read the types above. The development-signed Release archive of 13 October, built before HealthKit was added, passed `verify-archive.sh`: it excludes the Debug-only demo, video-file input, and validation paths. This source and binary check cannot establish what a future App Store upload will contain.

#### Why Apple Health workouts are not "collected"

Writing a workout to HealthKit does not change the proposed answer. Apple's definition of *collect* is "transmitting data off the device in a way that allows you and/or your third-party partners to access it for a period longer than what is necessary to service the transmitted request in real time", and it states that "data that is processed only on device is not 'collected'" ([App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)). Finn's workout goes from the app to the Health store on the same iPhone; Finn has no server and never reads it back, so neither the team nor a third-party partner can access it. If Health syncs it through iCloud, that is Apple's processing under the person's Health settings, and Apple says developers "are not responsible for disclosing data collected by Apple". The **Health & Fitness** data types (which name the HealthKit API) apply only to data the app collects in that sense, so they stay unselected. This must be revisited if Finn ever reads Health data and sends anything derived from it off the device. The privacy manifest's empty collected-data list stays correct; HealthKit is not a required-reason API.

Apple separately requires every HealthKit app to have a privacy policy, not to use Health data for advertising, and to disclose how it uses Health data ([Protecting user privacy](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)); the [privacy policy](privacy-policy.md) has an Apple Health section and the app's **Privacy** screen explains it. [App Review Guideline 5.1.3(ii)](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research) forbids writing false or inaccurate data into HealthKit: Finn writes only the measured set count and reps and a time span derived from set capture times and rep timing, and never estimates calories.

Local Application Support data may enter an iPhone backup if the person enables backup. Finn neither operates nor accesses that backup; the [privacy policy draft](privacy-policy.md) explains this. Apple's App Privacy guidance says developers are not responsible for disclosing data collected by Apple itself. Confirm this treatment against the final Apple account configuration before publishing the label.

## Required final checks

1. Inspect the exact signed 1.0 upload for added SDKs, network calls, analytics, crash reporting, remote model use, or changed storage. Change the answer if any developer or third-party partner gains off-device access to fitness, camera, usage, or diagnostic data.
2. Verify normal and offline physical-iPhone behavior, including the optional Foundation Models fallback. A simulator source audit does not prove physical-device network behavior.
3. Confirm that the [updated disclosures](public-pages.md) are live and match the signed app, including the separate setup import, Health personalization, subscription and deletion behavior. The [public HTTPS privacy-policy URL](https://james8464.github.io/finn/privacy.html), publisher name (James Durup), and support contact (jamesdurup@icloud.com) were verified on 11 October. Recheck before entering the URL in App Store Connect. Apple requires a privacy policy URL for iOS even when the app selects “Data Not Collected.” See [Manage App Privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/).
4. Have the authorized App Store Connect role review the product-page preview and publish the answers only after the uploaded build matches this audit. Record the actual published state in [the submission log](app-store-submission.md).

Separately consented research recordings for product validation are outside the app's 1.0 data flow and must follow the [validation protocol](../validation/squat-v1-protocol.md). If Finn later uploads clips, syncs history, adds support messaging, or adds analytics, re-audit and update the App Privacy answers before release.
