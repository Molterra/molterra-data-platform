# Molterra for iPhone

Edit the native iPhone app in `ios/Molterra/` in this repository. Both schemes build that source, starting at `MolterraApp.swift`. The original import came from [Molterra Core](https://github.com/akmathur1/molterra-Core-/tree/3e8f3645b35ffc72fd1cf70d9b866b42e49a535d/ios).

| Xcode scheme | What it builds | Bundle ID |
| --- | --- | --- |
| `Molterra` | Development app with sample workspace data on a Debug run | `dev.molterra.consumer.swiftui` |
| `MolterraStore` | Release build for the existing Molterra app and its internal TestFlight testers | `co.molterra.ios` |

## Make and test a change

Open `ios/Molterra.xcodeproj`, choose **Molterra**, select an iPhone simulator, and press **Run**. Edit a view in `ios/Molterra/` to change the same view in both builds. If you add or rename files or change target settings, update `ios/project.yml` as needed. From the repository root, run `xcodegen generate --spec ios/project.yml` with XcodeGen 2.48.0 and commit the resulting project and shared schemes. Xcode Cloud reads these files directly from Git. [XcodeGen 2.48.0](https://github.com/yonaskolb/XcodeGen/releases/tag/2.48.0)

Run `swift test --package-path ios` for the Swift package tests, or select the development scheme and press **Command-U** for the UI tests. The [GitHub workflow](../.github/workflows/native-ios.yml) tests changes on pull requests and archives **MolterraStore** for iPhone. After a merge affecting the app, the workflow saves an unsigned archive labeled with the full `main` commit SHA.

The development API defaults to `https://consumer.invalid`; the Debug scheme uses in-process fixtures. For a compatible development backend, set `MOLTERRA_API_URL` in the ignored `Config/Local.xcconfig` and disable the fixture launch argument. The [Expo app](../apps/mobile/) prototypes the consumer offer and consent flow. Implement the screens to be delivered in the native app in SwiftUI.

## Public App Store submission

For a candidate intended for public distribution, start with the [submission runbook](../docs/ios/app-store-submission.md), resolve the [review risks](../docs/ios/app-review-risk-register.md) and record the results in the [release evidence packet](../docs/ios/app-review-evidence.md). The internal-only distribution workflow below serves the internal tester group.

## Internal TestFlight for the existing app

The release target uses Apple team `HPCAZT5385` and the intended App Store Connect record `6810521901`. Its [release configuration](Config/Store.xcconfig) preserves the shipped API and website addresses. Existing sign-in, recording ownership and consent are scoped to the exact API address. Company marks use initials or icons by default. The consumer project can enable remote company logos with its own Logo.dev publishable key.

To configure automatic beta delivery, sign in to the app’s Apple team in Xcode and open **Integrate → Create Workflow** (or **Manage Workflows** for an existing workflow). Use the following settings:

| Xcode Cloud setting | Value |
| --- | --- |
| Product and primary repository | Existing Molterra app, [Molterra/molterra-data-platform](https://github.com/Molterra/molterra-data-platform) |
| Project and scheme | `ios/Molterra.xcodeproj`, shared scheme `MolterraStore` |
| Start condition | Branch changes on `main`, including changes under `ios/` |
| Action | Archive for iOS, Release, **TestFlight (Internal Testing Only)** |
| Post-action | **TestFlight Internal Testing**, using the existing internal tester group |

Grant Apple access to this private repository when prompted. Commit the Xcode Cloud manifest if Xcode creates one. After the first run, check that the Xcode Cloud build names this repository and the expected commit, and that the build has finished processing and appears for the intended internal group in App Store Connect. GitHub’s archive artifact and Apple’s TestFlight delivery have separate statuses. [Apple’s Xcode Cloud distribution guide](https://developer.apple.com/documentation/xcode/creating-a-workflow-that-builds-your-app-for-distribution)

For a local upload, archive **MolterraStore** for **Any iOS Device**, then use **Distribute App → TestFlight Internal Only** in Xcode Organizer under the same Apple team. Xcode can manage the upload build number. For a manually numbered build, choose an unused number for the marketing version in App Store Connect. Keep Apple signing material in Xcode or Apple’s managed signing service. [Apple’s build upload guide](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
