"""Check the consumer sign-in configuration, disclosures and separation from Meeting Notes."""

import json
import plistlib
import sys
from urllib.parse import urlsplit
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
# Camera access is requested only when the participant chooses to scan a store pass.
require("camera purpose", info["NSCameraUsageDescription"], "Scan your store’s pairing code to receive checkout offers.")
require("location purpose", "Apple Maps" in info["NSLocationWhenInUseUsageDescription"], True)
require("background visit purpose", "app is closed" in info["NSLocationAlwaysAndWhenInUseUsageDescription"], True)
client = info.get("ConsumerGoogleClientID", "")
if client and not client.endswith(".apps.googleusercontent.com"):
    raise SystemExit("Unexpected consumer Google client ID")
scheme = ".".join(reversed(client.split("."))) if client else "co.molterra.consumer.unconfigured"
require("Google callback", info["CFBundleURLTypes"], [{"CFBundleURLSchemes": [scheme]}])
origin = info.get("ConsumerAPIOrigin", "")
if origin:
    url = urlsplit(origin)
    if url.scheme != "https" or not url.hostname or url.username or url.password or url.query or url.fragment or url.path not in ("", "/"):
        raise SystemExit("Consumer API must be an HTTPS origin")
for key in info:
    if (key.endswith("UsageDescription") and key not in {"NSCameraUsageDescription", "NSLocationWhenInUseUsageDescription", "NSLocationAlwaysAndWhenInUseUsageDescription"}) or key.startswith("Molterra") or key in {
        "UIBackgroundModes", "CFBundleDocumentTypes", "NSAppTransportSecurity"
    }:
        raise SystemExit(f"Unexpected {key} in the consumer build")

# The iPhone action must remain callable without receiving any assistant content.
actions = json.loads((app / "Metadata.appintents/extract.actionsdata").read_bytes())
require("check-in parameters", actions["actions"]["RemindAfterAI"]["parameters"], [])
require("check-in shortcut", any(a["actionIdentifier"] == "RemindAfterAI" for a in actions["autoShortcuts"]), True)
require("purchase parameters", actions["actions"]["ReviewPurchase"]["parameters"], [])
require("purchase shortcut", any(a["actionIdentifier"] == "ReviewPurchase" for a in actions["autoShortcuts"]), True)
require("rule shortcut", any(a["actionIdentifier"] == "RemindFromRule" for a in actions["autoShortcuts"]), True)
presets = {"ChatGPTReminder", "GeminiReminder", "ClaudeReminder", "ReservationReminder",
           "MailReceiptReminder", "CardTapReminder", "OrderTextReminder"}
published = {item["actionIdentifier"] for item in actions["autoShortcuts"]}
require("published presets", presets.intersection(published), presets)
for action in presets:
    require(action + " input", actions["actions"][action]["parameters"], [])
params = actions["actions"]["RemindFromRule"]["parameters"]
require("exactly one rule parameter", len(params), 1)
require("closed rule", params[0]["valueType"], {"linkEnumeration": {"wrapper": {"identifier": "ShortcutRule"}}})
require("no incoming content", params[0]["isInput"], False)
require("no input conversion", params[0]["resolvableInputTypes"], [])
rules = next(e for e in actions["enums"] if e["identifier"] == "ShortcutRule")
require("rule options", {item["identifier"] for item in rules["cases"]}, {
    "chatGPT", "gemini", "claude", "chatGPTStep", "geminiStep", "claudeStep",
    "bookingEmail", "receiptEmail", "message", "wallet", "shoppingApp",
    "chatGPTAlert", "geminiAlert", "claudeAlert", "hotelAlert", "rideAlert",
    "flightAlert", "renewalAlert", "orderAlert", "otherAlert", "screenshot",
})
require("privacy manifest", read(app / "PrivacyInfo.xcprivacy"), {
    "NSPrivacyTracking": False,
    "NSPrivacyTrackingDomains": [],
    "NSPrivacyCollectedDataTypes": [
        {
            "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataType" + kind,
            "NSPrivacyCollectedDataTypeLinked": True,
            "NSPrivacyCollectedDataTypeTracking": False,
            "NSPrivacyCollectedDataTypePurposes": [
                "NSPrivacyCollectedDataTypePurposeOther" if kind == "PurchaseHistory"
                else "NSPrivacyCollectedDataTypePurposeAppFunctionality"
            ],
        }
        for kind in ("Name", "EmailAddress", "UserID", "DeviceID", "CoarseLocation", "OtherDataTypes", "PurchaseHistory")
    ],
    "NSPrivacyAccessedAPITypes": [{
        "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
        "NSPrivacyAccessedAPITypeReasons": ["CA92.1"],
    }],
})
print("Verified Molterra Data identity, callback and account privacy settings.")
