# Molterra for iPhone

Edit the SwiftUI app in `ios/Molterra/`. It starts at `MolterraApp.swift`. This repo owns its copy of the native source, assets, Swift package tests and UI tests from [Molterra Core at 3e8f3645](https://github.com/akmathur1/molterra-Core-/tree/3e8f3645b35ffc72fd1cf70d9b866b42e49a535d/ios). Future app changes can be reviewed and committed here.

## Run in Xcode

Install Xcode with an iOS Simulator runtime and XcodeGen (`brew install xcodegen`). From the repo root, run:

```sh
cd ios
xcodegen generate
open Molterra.xcodeproj
```

Select the **Molterra** scheme and an iPhone simulator, then press **Run**. The Debug scheme passes `--ui-testing` to launch with the app's sample account, meetings and memory screens. Edit project settings in `project.yml` and regenerate the Xcode project after changing settings or adding files.

The development bundle ID is `dev.molterra.consumer.swiftui`, so the build can be installed alongside the published Molterra app. The API setting defaults to `https://consumer.invalid`, and logo downloads are disabled by default. For future testing against a compatible consumer backend, set its HTTPS URL in the ignored `Config/Local.xcconfig` using `MOLTERRA_API_URL` and disable the fixture argument. The native screens currently use the original meeting and memory API contract. The [Expo prototype](../apps/mobile/) exercises the consumer offer and consent flow against the [demo API](../apps/api/).

## Run the tests

From the repo root, run `swift test --package-path ios` for the Swift package tests. For the native UI tests select an iPhone simulator in Xcode and press **Command-U**. The [native iPhone workflow](../.github/workflows/native-ios.yml) runs both suites on pull requests that change the app. Release signing and the existing App Store listing are managed in [Molterra Core](https://github.com/akmathur1/molterra-Core-/tree/3e8f3645b35ffc72fd1cf70d9b866b42e49a535d/ios).
