# Finn

Finn uses the iPhone camera to count reps during a workout. You can follow the count and read short technique cues on your Apple Watch without walking back to the phone. The video stays on the iPhone and isn’t saved.

Counting a squat and judging its depth turned out to be two different problems. The [replay](https://james8464.github.io/finn/) shows why.

[Try the squat replay](https://james8464.github.io/finn/) · [Open the project](#open-the-project) · [Team](CONTRIBUTORS.md) · [Support and privacy](https://james8464.github.io/finn/)

## What happens if your feet are out of shot?

Jump to rep four and switch to **Feet hidden**. Finn still counts the rep from the movement of the hips. It leaves out the depth comparison because Vision picked up an ankle in just two of the 188 frames. **Frozen feed** repeats a single pose over the same 12 seconds. The counter stays at zero.

We used two computer-generated clips and [ran the recorded poses through the app’s Swift code](tools/replay/README.md#web-replay). You can try the replay without a camera, an iPhone or Xcode.

## Rep counting tests

In the [December replay test](COUNTING.md), Finn counted six reps in each of 480 simulated sets and zero in all 240 still controls. These tests measure the counting rules on synthetic movements. We haven't measured accuracy on a representative set of people exercising in front of a phone.

## Device testing

| Status | Details |
|--------|---------|
| **Date** | Features as of 14 November 2026; device evidence from 16 October 2026 |
| **Coverage** | Simulator + replay |
| **Device testing** | Development-signed build launched on iPhone 16 Pro Max; live camera opened after permission |
| **Gaps** | No real-person set or independent expert review of coaching accuracy |
| **Classification** | Fitness aid. Finn cannot diagnose injuries or assess whether a movement is safe. |

---

## Current Build

### Workout

Choose one of six exercises:

| Rule set | Exercises |
|----------|-----------|
| **Side-view** | Squat, push-up, static lunge, stiff-leg deadlift |
| **Shoulder-movement** | Pull-ups, bar muscle-ups |

On the setup screen, use the plus button in the toolbar to create a workout. Start a set has its own row at the bottom. You can start and stop a set yourself or let Finn do it hands-free. The camera preview shows which joints Finn can see. The live counter names the exercise in English or French as the count changes. You can hear rep counts and observations through your usual audio output. If several reps register at once, the iPhone and Watch give the technique cue first.

Live counts are provisional. Finn withdraws the current cue when tracking becomes unreliable. A retake clears the live count, explains what Finn could track and leaves the set out of History. A suggestion to try a different exercise requires matching posture or angle evidence and at least two measured reps.

Tap **Stop set** to see the result. From there you can repeat the set, continue a guided workout or tap **Done** to finish.

### Results

Finn shows a count and at most one observation about range or posture. Sometimes it can count a rep even when it can't see enough to offer advice. For example, if your ankles fall outside the frame during a squat, Finn can follow your hips. Each squat still needs a usable reading in at least 65% of its frames. For push-ups it can follow your shoulders. In either case you get a count without a range comparison or posture advice.

<details>
<summary>How Finn handles gaps in tracking</summary>

- Finn follows one side of the body. If it loses track or the reference point drifts, it checks the other side against the same limits.
- Pausing and bending deeper still counts as one rep. Returning to the starting position on the last frame can complete it.
- Turning during a rep can rule it out of side-view comparisons without losing the count. For a front-facing squat, Finn suggests turning sideways.
- When several people are visible, the estimated camera angle must agree with the tracked person's torso. Exercise recognition ignores hidden athletes.
- Finn keeps your choice of pull-ups or muscle-ups unless it can confidently tell them apart. If the view is too poor, it explains why you should try again. Finn only reports straight arms on every rep when every start could be checked.

</details>

Side-view form checks produce an observation when a fault appears on **at least two reps**:

| Exercise | Form checks |
|----------|-------------|
| Push-up | Hips and depth |
| Squat | Depth and chest |
| Lunge | Torso and front knee |
| Deadlift | Knees and hinge |

A few words of the same advice appear large on the camera screen during the set. A check that cannot see its joints says so.
Pull-up summaries report whether the tracked face reached hand height. Vision does not locate the chin or bar precisely, so Finn does not claim a chin-over-bar result.

The camera pipeline uses [Vision 2D pose](https://developer.apple.com/documentation/vision/detecting-human-body-poses-in-images) to follow the athlete and [Vision 3D pose](https://developer.apple.com/documentation/vision/identifying-3d-human-body-poses-in-images) to check viewpoint. [MediaPipe Pose Landmarker](https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker?tab=iOS) is an on-device candidate for a future comparison, especially where additional landmarks could help. The [multi-view fitness dataset](https://data.mendeley.com/datasets/kgbb3yn47p/3) provides real side, front, and diagonal recordings for squats and push-ups. Its whole-video labels do not validate individual technique cues.

History stores local summaries, compares compatible sets, identifies a recurring pattern, and shares text through the system sheet.

Turning off Health personalisation clears the current Health snapshot and any heart-rate readings held for coaching.

### Interface and Coach

Returning users can interact as soon as local data is ready. The welcome animation still plays on first launch unless Reduce Motion is on. The Home, Progress, Coach and Workout tabs keep their navigation state. Home shows recent sessions, measured progress and awards. Progress combines posture guidance with saved strength history and a separately labelled projection. Posture shows looping illustrated exercise movements, short cues and comparisons with eligible saved measurements. You can pause and resume the illustration with a tap target of at least 44 × 44 points. Reduce Motion keeps it still. The illustrations are guidance, not validated video of a person. The empty Coach field grows to fit its prompt. The Apple Fitness and Health switches in Options allow their labels to wrap. The app is dark-only, whatever the system appearance. System text and adaptive layouts support larger text. See the [design research](docs/architecture/specs/2026-10-15-native-ui-design.md) and [HIG review](docs/design/hig-ui-coverage.md).

Onboarding shows a labeled six-squat example on iPhone and Apple Watch. First launch asks about your goal, experience, past training, preferred intensity, weekly availability and choice of coach. Coach keeps the most recent question and answer together for accessibility. In Options you can replay the welcome, open iPhone Settings to change the app language and preview optional sounds without waiting for audio startup. Your choices stay on the iPhone. Awards mark measured milestones, including a set with no pattern flagged by Finn's current checks; they do not certify perfect form.

Coach is a chat with Finn on the on-device Apple Intelligence model, streamed word by word in the person's language. It knows the onboarding answers and sees saved sets only when a question is about training; it must quote their labels and numbers exactly, never invent results, and give no medical advice. Finn keeps up to 1,000 messages in the active conversation. Delete all data clears the thread. If the saved workout context changes while a reply is streaming, Coach clears the draft and answers from the updated records. Direct questions about the latest set use the saved record without model inference. When Finn detects a report of pain, it gives a fixed safety response and skips workout generation. Coach invites a greeting only on the first turn. For short acknowledgements such as “OK”, Finn checks the complete reply for numbers and set or rep claims before displaying it. If two attempts fail that check, Finn uses its local fallback. When the model is unavailable, Finn says why and lists the saved records; when it declines, Finn answers with fixed text. Private Cloud Compute is not used (the app lacks the entitlement). A Claude demo engine exists in Debug builds only.

Onboarding ends with the Finn Coach+ offer (weekly or annual subscription, StoreKit, local test catalog in `Finn/TestConfig.storekit`). Settings → Finn Coach+ opens plans and Restore Purchases, or Apple’s subscription management sheet for active subscribers. Restore remains available even if the store returns no offers. Each selection shows its own billing schedule. Pending purchases stay locked until StoreKit confirms them. Finn only presents the two-week free trial to eligible customers when StoreKit offers that trial. Access and Restore Purchases check the same three Coach+ product IDs. Without Finn Coach+, one free workout is allowed every 14 days ([`WorkoutAccess.swift`](Finn/Finn/Workout/WorkoutAccess.swift)); demo input and tests are not limited. If StoreKit returns no eligible plans, the paywall offers Finn Free and a retry. App Store purchase behavior still needs production verification.

### Apple Watch

Before the phone connects, the Watch uses its own language. The companion mirrors the exercise, stage and coaching, and shows the live count with or without a rep target. The iPhone starts and stops sets. The Watch offers optional rhythm taps. For a set with a target, only a fresh live message can trigger a rep or target tap. Saved updates can refresh the display silently. Both apps retry failed activation when they return to the foreground. Physical Watch delivery still needs verification.

### Apple Health

If you turn off Fitness saving or delete a session before granting permission, Finn cancels that pending export. During onboarding, Connect Apple Health can fill in sex, height and weight. Finn keeps available details in the local profile when you finish setup. You can edit them or enter them yourself. Importing these details leaves workout saving and Health personalization off unless you enable them separately. With permission, personalization can use resting heart rate, heart rate variability, cardio fitness, workouts, active energy, steps, sleep, weight and height. HealthKit permission, workout appearance in Fitness, and personalized advice still need physical-device checks. Camera use does not require Health access. Deleting local data clears your saved profile, resets Try Finn and keeps the date of your last free workout for the 14-day limit. Workouts saved to Health remain there.

### Siri and Shortcuts

App Intents can start a selected set, report the last saved set, or open History. Unit and simulator checks exist; spoken use on a device remains unverified.

### Widgets and Live Activities

The widget updates relative dates at midnight. The embedded extension shows the last measured set and can open the camera on its exercise. A local Live Activity shows count and elapsed time during a set. Widget gallery examples and simulated Live Activities carry a demo label. In the smallest Dynamic Island view, this label takes the place of the simulated count. The widget receives a summary of the saved set. Video and Health data stay out of it. Unit tests and a simulator build exist; App Group provisioning and the experience on a physical iPhone remain unchecked.

<details>
<summary>Distribution and release notes</summary>

### Distribution setup

| Item | Detail |
|------|--------|
| Bundle ID | `ai.mwm.build.challenge.team.08` |
| Apple Developer team in the project | `ZUQ3ZP29N4` |
| Analytics SDK | None in the checked-in project |
| StoreKit catalog and paywall | Finn Coach+ offer, free-workout limit and local test catalog implemented; production verification pending |
| Privacy draft | [docs/release/app-privacy-answers.md](docs/release/app-privacy-answers.md) — review against the final signed archive before publication |

If the team adopts MWM signing or an SDK, update the code and privacy documents before submission.

---

</details>

## Evidence and Limits

Automated checks cover Swift logic, simulator flows, and generated video replays; the [16 October cleanup checks](docs/maintenance/project-cleanup-2026-10-16.md) recorded 562 unit-test passes and focused UI checks at that date (the suite has since grown). The [15 October report](docs/validation/automated-checks-2026-10-15.md) remains historical evidence for that build. A small public-video spot check has no independent rep or cue annotation. No consenting, varied-person test set or qualified trainer review has established:

- Rep-count accuracy
- Cue quality
- Lighting tolerance
- Battery cost
- Hands-free reliability on real devices

See the [validation protocol](docs/validation/squat-v1-protocol.md), [results](docs/validation/squat-v1-results.md), [exercise rules](docs/validation/exercise-rules-v1.md), and [form checks](docs/validation/form-checks-v1.md) — whose squat and push-up limits were checked against a labeled public set of good and bad side-view videos.

The app checks visibility, viewpoint, and which person it follows before giving advice. When there is no earlier accepted analysis or steady framing, Finn waits for the next review before announcing a single first rep. A live count can still precede a final retake when the end-of-set evidence gate rejects a set.

> **Important**
>
> - **Do not** present synthetic or recorded input as a live camera result. Presentation captures keep an example label on screen.
> - **Do not** claim that Finn diagnoses injury risk, proves safe form, or replaces a trainer.

---

## Product Direction

Next we want to test consecutive sets on iPhones and have trainers review the cues. Apple Watch timing and haptics can then be tested against camera-only analysis. Widgets and Live Activities need device and provisioning checks. AirPods head motion, iPhone Duo placement, Apple TV, running analysis, accounts, and a server-side model need separate evidence and design.

---

## Contributing

See [development and test instructions](AGENTS.md). Update this README when behaviour changes.

The [app icon](Finn/Finn/AppIcon.icon) opens in Xcode 27’s Icon Composer. Its layers also supply the launch mark, onboarding mark and website favicon.

---

## Presentation

[**Finn — Stronger Starts Together**](Design/Presentation/Finn-Keynote-2026-10-16/keynote/output/Finn%20%E2%80%94%20Stronger%20Starts%20Together.key) is our five-minute Build Challenge presentation.

## Open the Project

```bash
# 1. Open the project
open Finn/Finn.xcodeproj

# 2. Select the scheme and destination
# Scheme: Finn
# Destination: Simulator or connected iPhone

# 3. Build and run (⌘R)
```

The checked-in project signs with team `ZUQ3ZP29N4`; device builds require that team's provisioning for the app, Watch, widget, HealthKit, and App Group capabilities. A separate development-signed build under James's team has been installed and launched on an iPhone 16 Pro Max.

| Resource | Link |
|----------|------|
| Document map | [docs/README.md](docs/README.md) |
| Detailed plan | [planning.md](planning.md) |
| Git workflow | [Finn/GIT guide.md](Finn/GIT%20guide.md) |

---

Built for the October 2026 Build Challenge by James, Klaus, Theophile, and Guilhem.

### Hosted release checks

The GitHub workflow reuses one Xcode 27 runner. It checks the local StoreKit catalog in its own process before the app tests, then runs Release navigation and three UI groups. Each UI group starts with a reset hosted simulator. The backend sweep, video replay and validation scorer run on the same runner. Failures keep their result bundles for three days. The simulator reset script is for disposable GitHub-hosted devices only.
