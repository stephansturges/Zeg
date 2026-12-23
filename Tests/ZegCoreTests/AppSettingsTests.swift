import Foundation
import Testing
@testable import ZegCore

@Test func appSettingsUsePrivacyPreservingDefaults() {
    let settings = AppSettings.default

    #expect(settings.hotkey == .optionSpace)
    #expect(!settings.hotkey.holdToTalk)
    #expect(settings.pointerButton == nil)
    #expect(settings.inputDeviceUID == nil)
    #expect(settings.transcriptionModel == .multilingual)
    #expect(settings.language == .automatic)
    #expect(settings.launchAtLogin == false)
    #expect(settings.liveTranscriptOverlayEnabled == false)
    #expect(settings.previewPercent == 100)
    #expect(settings.clipboardCompatibilityEnabled == false)
    #expect(settings.cleanup == CleanupSettings())
    #expect(settings.cleanup.isEnabled)
    #expect(settings.cleanup.styling == .semiFormal)
    #expect(settings.cleanup.listDirectiveEnabled)
    #expect(settings.cleanup.emailDirectiveEnabled)
    #expect(settings.hotkey.displayName == "Option-Space")
}

@Test func appSettingsRoundTripWithoutLosingHotkeyModifiers() throws {
    let settings = AppSettings(
        hotkey: HotkeyConfiguration(
            keyCode: 36,
            modifiers: [.control, .shift, .command],
            holdToTalk: true
        ),
        pointerButton: 4,
        inputDeviceUID: "local-device-uid",
        transcriptionModel: .multilingual,
        language: .ukrainian,
        launchAtLogin: true,
        liveTranscriptOverlayEnabled: true,
        previewPercent: 160,
        clipboardCompatibilityEnabled: true,
        cleanup: CleanupSettings(
            isEnabled: false,
            styling: .formal,
            listDirectiveEnabled: false,
            emailDirectiveEnabled: true
        )
    )

    let encoded = try JSONEncoder().encode(settings)
    let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
    #expect(decoded == settings)
    #expect(decoded.pointerButton == 4)
    #expect(decoded.liveTranscriptOverlayEnabled)
}

@Test func legacySettingsWithoutModelRetainMultilingualBehavior() throws {
    let legacy = #"{"hotkey":{"keyCode":49,"modifiers":3},"language":"fr","launchAtLogin":false,"clipboardCompatibilityEnabled":false}"#
    let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacy.utf8))
    #expect(decoded.transcriptionModel == .multilingual)
    #expect(decoded.previewPercent == 100)
    #expect(decoded.language == .french)
    #expect(decoded.hotkey == .controlOptionSpace)
    #expect(!decoded.hotkey.holdToTalk)
    #expect(!decoded.liveTranscriptOverlayEnabled)
    #expect(decoded.cleanup == CleanupSettings())
}

@Test func partiallyWrittenCleanupSettingsReceiveOnlyMissingDefaults() throws {
    let payload = #"{"cleanup":{"isEnabled":false,"listDirectiveEnabled":false},"language":"fr","launchAtLogin":true}"#
    let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(payload.utf8))
    #expect(!decoded.cleanup.isEnabled)
    #expect(!decoded.cleanup.listDirectiveEnabled)
    #expect(decoded.cleanup.emailDirectiveEnabled)
    #expect(decoded.cleanup.styling == .semiFormal)
    #expect(decoded.language == .french)
    #expect(decoded.launchAtLogin)
}

@Test func cleanupEnablementRequiresEveryStaticCondition() {
    let available = CleanupEnablement.resolve(
        settings: .default,
        disclosureVersion: CleanupDisclosure.requiredVersion,
        modelAssetVerified: true
    )
    #expect(available.isEffective)
    #expect(available.listDirectiveEnabled)
    #expect(available.emailDirectiveEnabled)
    #expect(available.ineffectiveReason == nil)

    var disabled = AppSettings.default
    disabled.cleanup.isEnabled = false
    #expect(CleanupEnablement.resolve(
        settings: disabled,
        disclosureVersion: 1,
        modelAssetVerified: true
    ).ineffectiveReason == .disabled)

    #expect(CleanupEnablement.resolve(
        settings: .default,
        disclosureVersion: 0,
        modelAssetVerified: true
    ).ineffectiveReason == .disclosureRequired)

    var nonEnglish = AppSettings.default
    nonEnglish.language = .french
    let localEdits = CleanupEnablement.resolve(
        settings: nonEnglish,
        disclosureVersion: 1,
        modelAssetVerified: true
    )
    #expect(localEdits.isEffective)
    #expect(!localEdits.listDirectiveEnabled && !localEdits.emailDirectiveEnabled)

    #expect(CleanupEnablement.resolve(
        settings: .default,
        disclosureVersion: 1,
        modelAssetVerified: false
    ).ineffectiveReason == .modelUnavailable)
}

@Test func disabledDirectiveTogglesStayDisabledWhenCleanupBecomesEffective() {
    var settings = AppSettings.default
    settings.cleanup.listDirectiveEnabled = false
    settings.cleanup.emailDirectiveEnabled = false
    let resolved = CleanupEnablement.resolve(
        settings: settings,
        disclosureVersion: 1,
        modelAssetVerified: true
    )
    #expect(resolved.isEffective)
    #expect(!resolved.listDirectiveEnabled)
    #expect(!resolved.emailDirectiveEnabled)
}

@Test func s1MiniAssetContractIsPinnedWithoutPerSessionHashing() {
    #expect(S1MiniModelAsset.bundleRoot == "s1-mini-gguf")
    #expect(S1MiniModelAsset.fileName == "s1-mini-q4_k_m.gguf")
    #expect(S1MiniModelAsset.byteCount == 484_219_808)
    #expect(S1MiniModelAsset.sha256 == "3b41ebe2502cbd03e811d5d16b022f5ab551eda58d62597d152f89535003c634")
    #expect(S1MiniModelAsset.verifiedBundledURL(resourceURL: nil) == nil)
}

@Test func upgradeKeepsModelSizeAndSupportedLanguages() throws {
    let decoder = JSONDecoder()
    let old = Data(#"{"transcriptionModel":"parakeet-tdt-ctc-110m-coreml","language":"fr"}"#.utf8)
    let settings = try decoder.decode(AppSettings.self, from: old)
    #expect(settings.transcriptionModel == .compact)
    #expect(settings.language == .french)
    #expect(TranscriptionModel.compact.supportedLanguages.count == 8)
    #expect(AppSettings(transcriptionModel: .compact, language: .greek).language == .automatic)
    let full = Data(#""parakeet-tdt-0.6b-v3-coreml""#.utf8)
    #expect(try decoder.decode(TranscriptionModel.self, from: full) == .multilingual)
    #expect(try decoder.decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
}

@Test func languageCatalogMatchesBundledModelContract() {
    let languages = TranscriptionModel.multilingual.supportedLanguages
    #expect(languages.count == 25)
    #expect(Set(languages.map(\.rawValue)).count == 25)
    #expect(!languages.contains(.automatic))
    #expect(languages.allSatisfy { !$0.displayName.isEmpty })
    #expect(TranscriptionModel.compact.supportedLanguages.allSatisfy(languages.contains))
}

@Test func carbonModifierMappingCoversEveryPublicModifier() {
    let mapped = CarbonGlobalHotkeyService.carbonModifiers(
        for: [.control, .option, .shift, .command]
    )
    #expect(mapped != 0)
    #expect(CarbonGlobalHotkeyService.carbonModifiers(for: []) == 0)
}
