"""Fail the build if the offline consumer archive gains meeting or data capabilities."""

import plistlib
import sys
from pathlib import Path


def read(path):
    with path.open("rb") as stream:
        return plistlib.load(stream)


def require(label, actual, expected):
    if actual != expected:
        raise SystemExit(f"Unexpected {label} in the consumer archive")


app = Path(sys.argv[1]) / "Products/Applications/MolterraConsumer.app"
info = read(app / "Info.plist")
require("identity", info["CFBundleIdentifier"], "co.molterra.consumer")
require("name", info["CFBundleDisplayName"], "Molterra Data")
require("platform", info["CFBundleSupportedPlatforms"], ["iPhoneOS"])
require("icon", info["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"], "AppIcon")
# Onboarding shows the When In Use location prompt. No other permission text is allowed.
require("location purpose", "ZIP code" in info["NSLocationWhenInUseUsageDescription"], True)
for key in info:
    if (key.endswith("UsageDescription") and key != "NSLocationWhenInUseUsageDescription") or key.startswith("Molterra") or key in {
        "UIBackgroundModes", "CFBundleDocumentTypes", "CFBundleURLTypes", "NSAppTransportSecurity"
    }:
        raise SystemExit(f"Unexpected {key} in the offline build")

require("privacy manifest", read(app / "PrivacyInfo.xcprivacy"), {
    "NSPrivacyTracking": False,
    "NSPrivacyTrackingDomains": [],
    "NSPrivacyCollectedDataTypes": [],
    "NSPrivacyAccessedAPITypes": [],
})
print("Verified Molterra Data identity and offline privacy settings.")
