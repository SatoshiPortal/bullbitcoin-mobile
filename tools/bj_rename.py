#!/usr/bin/env python3
"""Puts the fork's app name in the translation strings that name the app.

Only the keys listed in RENAME change, in every language of their catalogue. Strings about the Bull Bitcoin exchange, Bull's servers, devices' menus and RecoverBull stay as they are (KEEP).

  python3 tools/bj_rename.py          apply (safe to rerun, for example after a pull from develop)
  python3 tools/bj_rename.py --check  list English strings that mention Bull but are in neither list
"""

import glob
import json
import re
import sys

APP_NAME = "Bitcoin Jungle"

# Catalogue: (glob of its ARB files, its English file).
CATALOGUES = {
    "announcements": "features/announcements/lib/l10n/announcements_{}.arb",
    "backup_metadata": "features/backup_metadata/lib/l10n/backup_metadata_{}.arb",
    "network": "features/network/lib/l10n/network_{}.arb",
    "recoverbull": "features/recoverbull/lib/l10n/recoverbull_{}.arb",
    "settings": "features/settings/lib/l10n/settings_{}.arb",
    "signers": "features/signers/lib/l10n/signers_{}.arb",
    "import": "features/wallet_import/lib/l10n/import_{}.arb",
    "wizard": "features/wizard/lib/l10n/wizard_{}.arb",
    "app": "localization/app_{}.arb",
    "novlang": "packages/novlang/lib/l10n/novlang_{}.arb",
    "exchange": "features/bull_exchange/lib/l10n/exchange_{}.arb",
    "receive": "features/receive/lib/l10n/receive_{}.arb",
}

_SIGNER_STEPS = [
    "psbtFlowColdcardQStep6", "psbtFlowColdcardQStep18", "psbtFlowColdcardQStep19", "psbtFlowColdcardQStep22",
    "psbtFlowColdcardMk4Step9", "psbtFlowColdcardMk4Step11", "psbtFlowColdcardMk4Step12",
    "psbtFlowScanQrShown", "psbtFlowClickDone", "psbtFlowScanDeviceQr", "psbtFlowTransactionImported",
    "kruxStep5", "kruxStep13", "kruxStep14", "kruxStep15",
    "keystoneStep3", "keystoneStep11", "keystoneStep12", "keystoneStep13",
    "passportStep3", "passportStep11", "passportStep12", "passportStep13",
    "seedsignerStep3", "seedsignerStep11", "seedsignerStep12", "seedsignerStep13",
    "jadeStep4", "jadeStep12", "jadeStep13", "jadeStep14",
]

RENAME = {
    "announcements": ["announcementAppUpdateRequiredTitle", "announcementAppUpdateRequiredDescription"],
    "backup_metadata": [
        "failureNotReady", "iCloudDescription", "restorePromptMessage", "confirmRemember", "savesWhileOpen",
        "firstBackupProgressText", "barWaiting", "barBackingUp", "barUnavailable", "barAccessRemoved",
        "turnOffKept", "turnOffDeleted", "alsoDeleteFiles", "restoreNone", "failureAccessLost",
        "failurePickBusy", "failureBusy", "metadataBackupAlertBody",
    ],
    "network": [
        "torSettingsDescTorCantStart", "torSettingsEmbeddedDescription", "torSettingsExternalProxyCheckingDescription",
        "torSettingsExternalProxyUnavailableDescription", "torSettingsExternalProxyNotCheckedDescription",
        "torSettingsLocalProxyDescription",
    ],
    "recoverbull": ["recoverbullTorStorage", "torSettingsExternalProxyUnavailableDescription"],
    "settings": ["errorReportingProgramDescriptionP1"],
    "signers": _SIGNER_STEPS,
    "import": ["importQrDeviceKeystoneStep8", "importQrDeviceKeystoneStep10"],
    "wizard": ["wizardCustomizeBody", "wizardMissionTitle", "wizardJourneyBody"],
    "app": [
        "backupInstruction2", "backupWalletInstructionLosePhone", "importQrDevicePassportStep10",
        "torSettingsExternalProxyDescription", "torSettingsExternalProxyUnavailableDescription",
    ],
    "novlang": ["announcements__announcementAppUpdateRequiredDescription_apple"],
}

# Mentions of Bull that stay: the exchange, Bull's services, what a device shows.
KEEP = {
    "settings": [
        "errorReportingProgramDescriptionP2", "errorReportingProgramDescriptionP4",
        "errorReportingProgramDescriptionP5", "settingsPayjoinExchangeSection",
    ],
    "network": ["electrumDeletePrivacyNotice", "electrumPrivacyNoticeContent2"],
    "import": ["importQrDeviceKeystoneStep5"],
    "receive": ["liquidRiskDisclosureBody"],
    "app": [
        "liquidRiskDisclosureBody", "sharedWithBullBitcoin", "confirmLogoutMessage", "notLoggedInMessage",
        "backupWalletGoogleDrivePrivacyMessage5", "testBackupGoogleDrivePrivacyPart5", "exchangeAccessSettingsTitle",
    ],
    "novlang": [
        "app__confirmLogoutMessage_apple", "app__notLoggedInMessage_apple",
        "bull_exchange__exchangeLandingConnectAccount_apple", "bull_exchange__exchangeGoToWebsiteButton_apple",
        "settings__settingsPayjoinExchangeSection_apple",
    ],
    "exchange": "*",  # the whole exchange catalogue names the Bull Bitcoin exchange
}

# "Bull", "BULL", "Bull Bitcoin" in Latin letters; RecoverBull and BullBitcoin never match. Korean endings (Bull이) follow directly.
NAME = re.compile(r"(?<![A-Za-z])(?:Bull Bitcoin|BULL|Bull)(?![A-Za-z])")

# How some translations write the name instead.
LOCAL_NAMES = {
    "ar": [(r"بول بيتكوين|بول بيتكين|بول", APP_NAME)],
    "fa": [(r"Bitcoin بول|بیتکوین بول|بول", APP_NAME)],
    "hi": [(r"बुल बिटकॉइन|बुल", APP_NAME)],
    "uk": [(r"булл-гаманці", f"гаманці {APP_NAME}")],
    "fi": [(r"Bullin", f"{APP_NAME}n")],
    "zh": [(r"推土墙|土木板|BUL(?= )", APP_NAME)],
}


def rename_line(line, locale):
    head, sep, value = line.partition(":")
    value = NAME.sub(APP_NAME, value)
    for pattern, replacement in LOCAL_NAMES.get(locale, []):
        value = re.sub(pattern, replacement, value)
    return head + sep + value


def apply():
    for catalogue, keys in RENAME.items():
        missing_en = []
        for path in sorted(glob.glob(CATALOGUES[catalogue].format("*"))):
            locale = path[len(CATALOGUES[catalogue].split("{}")[0]) : -len(".arb")]
            lines = open(path, encoding="utf-8").read().split("\n")
            found = set()
            for i, line in enumerate(lines):
                m = re.match(r'\s*"([^"@][^"]*)"\s*:', line)
                if m and m.group(1) in keys:
                    found.add(m.group(1))
                    lines[i] = rename_line(line, locale)
            open(path, "w", encoding="utf-8").write("\n".join(lines))
            if path.endswith("_en.arb"):
                missing_en = [k for k in keys if k not in found]
        if missing_en:
            print(f"{catalogue}: not in the English catalogue any more: {', '.join(missing_en)}")


def check():
    unknown = []
    for catalogue, pattern in CATALOGUES.items():
        keep = KEEP.get(catalogue, [])
        if keep == "*":
            continue
        listed = set(RENAME.get(catalogue, [])) | set(keep)
        messages = json.load(open(pattern.format("en"), encoding="utf-8"))
        for key, value in messages.items():
            if key.startswith("@") or not isinstance(value, str) or key in listed:
                continue
            if NAME.search(value) or "BullBitcoin" in value:
                unknown.append(f"{catalogue}: {key}: {value[:80]}")
    for path in glob.glob("**/lib/l10n/*_en.arb", recursive=True) + glob.glob("localization/*_en.arb"):
        if not any(path == p.format("en") for p in CATALOGUES.values()):
            text = open(path, encoding="utf-8").read()
            if NAME.search(re.sub(r'"[^"]*"\s*:', "", text)):
                unknown.append(f"{path}: a catalogue this script does not know mentions Bull")
    print("\n".join(unknown) if unknown else "Every mention of Bull is listed.")
    return 1 if unknown else 0


if __name__ == "__main__":
    sys.exit(check() if "--check" in sys.argv else apply())
