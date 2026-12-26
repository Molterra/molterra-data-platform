# Molterra for iPhone

**Molterra Data** starts at [Consumer/ConsumerApp.swift](Consumer/ConsumerApp.swift). The two meeting schemes build `Molterra/MolterraApp.swift`. The original import came from [Molterra Core](https://github.com/akmathur1/molterra-Core-/tree/3e8f3645b35ffc72fd1cf70d9b866b42e49a535d/ios).

| Xcode scheme | What it builds | Bundle ID |
| --- | --- | --- |
| `MolterraConsumer` | Molterra Data, separate consumer app with an offline sample study | `co.molterra.consumer` |
| `Molterra` | Development app with sample workspace data on a Debug run | `dev.molterra.consumer.swiftui` |
| `MolterraStore` | Release build for the existing Molterra app and its internal TestFlight testers | `co.molterra.ios` |

## Make and test a change

Open `ios/Molterra.xcodeproj`, choose **MolterraConsumer**, select an iPhone simulator and press **Run**. For the offline sample, add `--offline-study` to the Debug launch arguments. Otherwise configure [consumer sign-in](../docs/ios/consumer-onboarding.md#connected-setup-synthetic-tests-only) first. [Apple registration and internal beta instructions](../docs/ios/consumer-testflight.md)

The consumer target uses `Consumer/`, its own property list and entitlement, Google Sign-In and the shared brand asset catalog. The five study illustrations come from [the participant design](https://github.com/Molterra/molterra-data-platform/tree/aaf89d5b9f79d7209e91c7f874156733d67559a5/design/participant-mvp/art). Keep the privacy manifest synchronized with any future SDKs or data processing.

If you add or rename files or change target settings, update `ios/project.yml` as needed. From the repository root, run `xcodegen generate --spec ios/project.yml` with XcodeGen 2.48.0 and commit the resulting project and shared schemes. Xcode Cloud reads these files directly from Git. [XcodeGen 2.48.0](https://github.com/yonaskolb/XcodeGen/releases/tag/2.48.0)

Run `swift test --package-path ios` for the Swift package tests, or select the desired development or consumer scheme and press **Command-U** for the UI tests. The [GitHub workflow](../.github/workflows/native-ios.yml) tests changes on pull requests and archives both **MolterraConsumer** and **MolterraStore** for iPhone. After a merge affecting the app, the workflow saves separate unsigned archives labeled with the full `main` commit SHA.

The meeting app’s development API defaults to `https://consumer.invalid`; the Debug scheme uses in-process fixtures. For a compatible development backend, set `MOLTERRA_API_URL` in the ignored `Config/Local.xcconfig` and disable the fixture launch argument. The [Expo app](../apps/mobile/) prototypes the consumer offer and consent flow. The consumer sample does not read the meeting configuration.

## Internal TestFlight for the existing app

The release target uses Apple team `HPCAZT5385` and [Molterra’s existing App Store record, 6810521901](https://apps.apple.com/us/app/molterra-meeting-notes/id6810521901). Its [release configuration](Config/Store.xcconfig) preserves the shipped API and website addresses. Existing sign-in, recording ownership and consent are scoped to the exact API address. Company marks use initials or icons by default. The consumer project can enable remote company logos with its own Logo.dev publishable key.

To configure automatic beta delivery, sign in to the app’s Apple team in Xcode and open **Integrate → Create Workflow** (or **Manage Workflows** for an existing workflow). Use the following settings:

| Xcode Cloud setting | Value |
| --- | --- |
| Product and primary repository | Existing Molterra app, `Molterra/molterra-data-platform` |
| Project and scheme | `ios/Molterra.xcodeproj`, shared scheme `MolterraStore` |
| Start condition | Branch changes on `main`, including changes under `ios/` |
| Action | Archive for iOS, Release, **TestFlight (Internal Testing Only)** |
| Post-action | **TestFlight Internal Testing**, using the existing internal tester group |

Grant Apple access to this private repository when prompted. Commit the Xcode Cloud manifest if Xcode creates one. After the first run, check that the Xcode Cloud build names this repository and the expected commit, and that the build has finished processing and appears for the intended internal group in App Store Connect. GitHub’s archive artifact and Apple’s TestFlight delivery have separate statuses. [Apple’s Xcode Cloud distribution guide](https://developer.apple.com/documentation/xcode/creating-a-workflow-that-builds-your-app-for-distribution)

For a local upload, archive **MolterraStore** for **Any iOS Device**, then use **Distribute App → TestFlight Internal Only** in Xcode Organizer under the same Apple team. Xcode can manage the upload build number. For a manually numbered build, choose an unused number for the marketing version in App Store Connect. Keep Apple signing material in Xcode or Apple’s managed signing service. [Apple’s build upload guide](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
