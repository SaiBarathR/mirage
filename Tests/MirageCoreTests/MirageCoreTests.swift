import CoreGraphics
import Foundation
import XCTest

@testable import MirageCore

final class ResolutionTests: XCTestCase {
    func testAspectLabels() {
        XCTAssertEqual(Resolution(width: 1920, height: 1080).aspectLabel, "16:9")
        XCTAssertEqual(Resolution(width: 1080, height: 1920).aspectLabel, "9:16")
        XCTAssertEqual(Resolution(width: 1920, height: 1200).aspectLabel, "16:10")
        XCTAssertEqual(Resolution(width: 3440, height: 1440).aspectLabel, "21:9")
        XCTAssertEqual(Resolution(width: 2560, height: 1080).aspectLabel, "21:9")
        XCTAssertEqual(Resolution(width: 1366, height: 768).aspectLabel, "16:9")
        XCTAssertEqual(Resolution(width: 5120, height: 1440).aspectLabel, "32:9")
        XCTAssertEqual(Resolution(width: 1024, height: 768).aspectLabel, "4:3")
        XCTAssertEqual(Resolution(width: 1440, height: 1440).aspectLabel, "1:1")
        XCTAssertEqual(Resolution(width: 834, height: 1194).aspectLabel, "1:1.43")
    }

    func testOrientation() {
        let landscape = Resolution(width: 1920, height: 1080)
        XCTAssertEqual(landscape.oriented(.portrait), Resolution(width: 1080, height: 1920))
        XCTAssertEqual(landscape.oriented(.landscape), landscape)
        XCTAssertEqual(landscape.swapped.oriented(.landscape), landscape)
    }

    func testOrientationSwapsEverySize() {
        var config = DisplayConfig(resolution: Resolution(width: 1920, height: 1080),
                                   additionalResolutions: [Resolution(width: 1280, height: 720)])
        config.orientation = .portrait
        XCTAssertEqual(config.resolution, Resolution(width: 1080, height: 1920))
        XCTAssertEqual(config.additionalResolutions, [Resolution(width: 720, height: 1280)])
        config.orientation = .portrait
        XCTAssertEqual(config.resolution, Resolution(width: 1080, height: 1920), "setting the same orientation is a no-op")
    }
}

final class ModePlanTests: XCTestCase {
    func testHiDPIPlanMatchesBetterDisplaysDefault() {
        // 1920 × 1080 HiDPI: macOS shows "looks like 1920 × 1080" backed by 3840 × 2160.
        let config = DisplayConfig(resolution: Resolution(width: 1920, height: 1080), hiDPI: true,
                                   includeScaledModes: false)
        let plan = ModePlan(config: config)
        XCTAssertEqual(plan.modes, [ModePlan.Mode(resolution: Resolution(width: 1920, height: 1080), refreshRate: 60)])
        XCTAssertEqual(plan.maxPixels, Resolution(width: 3840, height: 2160))
        XCTAssertEqual(plan.preferred.resolution, Resolution(width: 1920, height: 1080))
        XCTAssertEqual(plan.scale, 2)
    }

    func testPreferredModeIsFirstAndRatesMultiply() {
        let config = DisplayConfig(resolution: Resolution(width: 1600, height: 900), hiDPI: false, refreshRate: 60,
                                   additionalRefreshRates: [120, 30, 60],
                                   additionalResolutions: [Resolution(width: 2560, height: 1440)],
                                   includeScaledModes: false)
        let plan = ModePlan(config: config)
        XCTAssertEqual(plan.modes.first, ModePlan.Mode(resolution: Resolution(width: 1600, height: 900), refreshRate: 60))
        XCTAssertEqual(plan.sizes, [Resolution(width: 1600, height: 900), Resolution(width: 2560, height: 1440)])
        XCTAssertEqual(plan.modes.count, 6, "two sizes × three distinct rates")
        XCTAssertEqual(plan.maxPixels, Resolution(width: 2560, height: 1440))
    }

    func testScaledSizesKeepTheShapeAndFitTheFramebuffer() {
        let config = DisplayConfig(resolution: Resolution(width: 1920, height: 1080), hiDPI: true)
        let plan = ModePlan(config: config)
        XCTAssertGreaterThan(plan.sizes.count, 4)
        for size in plan.sizes {
            XCTAssertEqual(size.aspectRatio, 16.0 / 9.0, accuracy: 0.002, "\(size)")
            XCTAssertEqual(size.width % 8, 0)
            XCTAssertLessThanOrEqual(size.width * 2, ModePlan.comfortablePixelDimension)
        }
        XCTAssertTrue(plan.sizes.contains(Resolution(width: 960, height: 540)))
        XCTAssertTrue(plan.sizes.contains(Resolution(width: 1200, height: 675)), "exact 16:9, matching macOS's own size")
        XCTAssertTrue(plan.sizes.contains(Resolution(width: 2160, height: 1215)))
        XCTAssertTrue(plan.sizes.contains(Resolution(width: 2880, height: 1620)))
        XCTAssertFalse(plan.sizes.contains(Resolution(width: 4800, height: 2700)), "would need 9600 px at 2x")
    }

    func testPortraitScaledSizes() {
        let config = DisplayConfig(resolution: Resolution(width: 1080, height: 1920), hiDPI: true)
        let plan = ModePlan(config: config)
        XCTAssertTrue(plan.sizes.allSatisfy(\.isPortrait))
        XCTAssertTrue(plan.sizes.contains(Resolution(width: 540, height: 960)))
    }

    func testLargeBaseIsAllowedEvenAboveTheComfortableLimit() {
        let config = DisplayConfig(resolution: Resolution(width: 5120, height: 2880), hiDPI: true)
        let plan = ModePlan(config: config)
        XCTAssertEqual(plan.maxPixels, Resolution(width: 10240, height: 5760))
        XCTAssertFalse(config.hasErrors)
        XCTAssertTrue(config.issues.contains { $0.severity == .warning && $0.field == .resolution })
    }
}

final class ValidationTests: XCTestCase {
    func testDefaultsAreValid() {
        XCTAssertEqual(DisplayConfig().issues, [])
    }

    func testErrors() {
        var config = DisplayConfig()
        config.name = "  "
        config.resolution = Resolution(width: 100, height: 1080)
        config.refreshRate = 0
        config.diagonalInches = 0
        let fields = Set(config.issues.filter { $0.severity == .error }.map(\.field))
        XCTAssertEqual(fields, [.name, .resolution, .refreshRate, .size])
    }

    func testTooLargeForHiDPI() {
        let config = DisplayConfig(resolution: Resolution(width: 10000, height: 5000), hiDPI: true)
        XCTAssertTrue(config.hasErrors)
        var oneX = config
        oneX.hiDPI = false
        XCTAssertFalse(oneX.hasErrors)
    }

    func testMirroringAnotherDisplayCantBeMain() {
        var config = DisplayConfig(mirror: MirrorSetting(kind: .mirrorsTarget, targetUUID: "X"), becomesMainDisplay: true)
        XCTAssertTrue(config.issues.contains { $0.severity == .error && $0.field == .mirror })
        config.mirror.kind = .targetMirrorsThis
        XCTAssertFalse(config.hasErrors, "showing this display elsewhere is fine as main")
    }

    func testCustomPrimaries() {
        var config = DisplayConfig(colorGamut: .custom)
        XCTAssertFalse(config.hasErrors, "custom starts from sRGB")
        config.customPrimaries.white = Chromaticity(0.05, 0.8)
        XCTAssertTrue(config.issues.contains { $0.field == .color })
    }

    func testNamedGamutsArePlausible() {
        for gamut in ColorGamut.allCases where gamut != .custom {
            XCTAssertTrue(gamut.primaries!.isPlausible, gamut.title)
        }
    }
}

final class ApplyKindTests: XCTestCase {
    func testKinds() {
        let base = DisplayConfig(resolution: Resolution(width: 1920, height: 1080), includeScaledModes: false)
        var edited = base
        XCTAssertEqual(edited.applyKind(comparedTo: base), .none)

        edited.connectAtLaunch.toggle()
        edited.keepsAwake.toggle()
        XCTAssertEqual(edited.applyKind(comparedTo: base), .none)

        edited.placement = .leftOfMain
        XCTAssertEqual(edited.applyKind(comparedTo: base), .arrangement)

        edited.refreshRate = 30
        XCTAssertEqual(edited.applyKind(comparedTo: base), .modes)

        edited = base
        edited.resolution = Resolution(width: 1280, height: 720)
        XCTAssertEqual(edited.applyKind(comparedTo: base), .modes, "smaller fits the existing framebuffer")

        edited.resolution = Resolution(width: 2560, height: 1440)
        XCTAssertEqual(edited.applyKind(comparedTo: base), .reconnect, "larger needs a bigger framebuffer")

        edited = base
        edited.name = "Other"
        XCTAssertEqual(edited.applyKind(comparedTo: base), .reconnect)

        edited = base
        edited.colorGamut = .displayP3
        XCTAssertEqual(edited.applyKind(comparedTo: base), .reconnect)
    }

    func testChangingTheShapeChangesThePhysicalSizeSoReconnects() {
        let applied = DisplayConfig(resolution: Resolution(width: 2560, height: 1440), includeScaledModes: false,
                                    diagonalInches: 27)
        var edited = applied
        edited.resolution = Resolution(width: 1920, height: 1200)
        XCTAssertEqual(edited.applyKind(comparedTo: applied), .reconnect, "16:10 millimetres differ from 16:9")
        edited.resolution = Resolution(width: 1920, height: 1080)
        XCTAssertEqual(edited.applyKind(comparedTo: applied), .modes, "same shape, same millimetres")
    }

    func testRealFramebufferDecidesReconnects() {
        // Running with a 5760 × 3240 framebuffer, but the applied config was
        // rewritten (Make Default) to something that plans only 2560 × 1440.
        let applied = DisplayConfig(resolution: Resolution(width: 1280, height: 720), includeScaledModes: false)
        var edited = applied
        edited.resolution = Resolution(width: 1920, height: 1080)
        XCTAssertEqual(edited.applyKind(comparedTo: applied), .reconnect)
        XCTAssertEqual(edited.applyKind(comparedTo: applied, framebuffer: Resolution(width: 5760, height: 3240)), .modes)
        edited.resolution = Resolution(width: 3840, height: 2160)
        XCTAssertEqual(edited.applyKind(comparedTo: applied, framebuffer: Resolution(width: 5760, height: 3240)), .reconnect)
    }
}

final class IdentityTests: XCTestCase {
    func testPNPCode() {
        XCTAssertEqual(DisplayIdentity.pnpCode("AAA"), 0x0421)
        XCTAssertEqual(DisplayIdentity.pnpCode("APP"), 0x0610, "Apple's code")
        XCTAssertEqual(DisplayIdentity.pnpLetters(DisplayIdentity.mirageVendorID), "MRG")
        XCTAssertNil(DisplayIdentity.pnpCode("AB"))
        XCTAssertNil(DisplayIdentity.pnpCode("A1B"))
        XCTAssertNil(DisplayIdentity.pnpLetters(0))
    }

    func testRandomIdentitiesDiffer() {
        let a = DisplayIdentity.random(), b = DisplayIdentity.random()
        XCTAssertEqual(a.vendorID, DisplayIdentity.mirageVendorID)
        XCTAssertNotEqual(a, b)
    }

    func testDuplicateGetsNewIdentity() {
        let config = DisplayConfig(name: "Studio", becomesMainDisplay: true)
        let copy = config.duplicated()
        XCTAssertNotEqual(copy.id, config.id)
        XCTAssertNotEqual(copy.identity, config.identity)
        XCTAssertEqual(copy.name, "Studio Copy")
        XCTAssertFalse(copy.becomesMainDisplay)
    }
}

final class PhysicalSizeTests: XCTestCase {
    func testTypicalDiagonal() {
        XCTAssertEqual(PhysicalSize.typicalDiagonal(for: Resolution(width: 2560, height: 1440)), 26.9, accuracy: 0.05)
        XCTAssertEqual(PhysicalSize.typicalDiagonal(for: Resolution(width: 1920, height: 1080)), 20.2, accuracy: 0.05)
    }

    func testMillimeters() {
        let mm = PhysicalSize.millimeters(diagonalInches: 27, resolution: Resolution(width: 2560, height: 1440))
        XCTAssertEqual(mm.width, 597.7, accuracy: 0.5)
        XCTAssertEqual(mm.height, 336.2, accuracy: 0.5)
        XCTAssertEqual(PhysicalSize.millimeters(diagonalInches: 0, resolution: Resolution(width: 1, height: 1)), .zero)
    }

    func testPPI() {
        let ppi = PhysicalSize.pixelsPerInch(pixels: Resolution(width: 5120, height: 2880), diagonalInches: 27)
        XCTAssertEqual(ppi, 217.6, accuracy: 0.5)
    }
}

final class PlacementTests: XCTestCase {
    func testOrigins() {
        let main = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let size = CGSize(width: 1920, height: 1080)
        XCTAssertNil(Placement.automatic.origin(size: size, main: main))
        XCTAssertEqual(Placement.rightOfMain.origin(size: size, main: main), CGPoint(x: 1728, y: 0))
        XCTAssertEqual(Placement.leftOfMain.origin(size: size, main: main), CGPoint(x: -1920, y: 0))
        XCTAssertEqual(Placement.aboveMain.origin(size: size, main: main), CGPoint(x: 0, y: -1080))
        XCTAssertEqual(Placement.belowMain.origin(size: size, main: main), CGPoint(x: 0, y: 1117))
    }
}

final class KeepAwakePolicyTests: XCTestCase {
    let studio = KeepAwakePolicy.ActiveDisplay(name: "Studio", keepsAwake: true)
    let test = KeepAwakePolicy.ActiveDisplay(name: "Test", keepsAwake: false)

    func testOffAndIdle() {
        var settings = KeepAwakeSettings()
        settings.enabled = false
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [studio], onBattery: false).state, .off)
        settings.enabled = true
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [], onBattery: false).state, .idle)
    }

    func testHoldsForAnyDisplay() {
        let decision = KeepAwakePolicy.decide(settings: KeepAwakeSettings(), connected: [studio, test], onBattery: false)
        XCTAssertEqual(decision.state, .holding(.display))
        XCTAssertEqual(decision.displays, ["Studio", "Test"])
        XCTAssertEqual(decision.level, .display)
        XCTAssertEqual(decision.assertionName, "Mirage is keeping displays awake while Studio and Test are connected")
        let single = KeepAwakePolicy.decide(settings: KeepAwakeSettings(), connected: [studio], onBattery: false)
        XCTAssertEqual(single.assertionName, "Mirage is keeping displays awake while Studio is connected")
    }

    func testChosenDisplaysOnly() {
        var settings = KeepAwakeSettings()
        settings.scope = .chosenDisplays
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [test], onBattery: false).state, .idle)
        let decision = KeepAwakePolicy.decide(settings: settings, connected: [studio, test], onBattery: false)
        XCTAssertEqual(decision.displays, ["Studio"])
    }

    func testBatteryAndLevel() {
        var settings = KeepAwakeSettings(level: .system)
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [studio], onBattery: true).state,
                       .holding(.system), "battery doesn't matter unless pausing is on")
        settings.pauseOnBattery = true
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [studio], onBattery: true).state,
                       .pausedOnBattery)
        XCTAssertEqual(KeepAwakePolicy.decide(settings: settings, connected: [studio], onBattery: false).state,
                       .holding(.system))
    }

    func testAssertionTypes() {
        XCTAssertEqual(KeepAwakeLevel.display.assertionType, "PreventUserIdleDisplaySleep")
        XCTAssertEqual(KeepAwakeLevel.system.assertionType, "PreventUserIdleSystemSleep")
    }
}

final class ConfigStoreTests: XCTestCase {
    var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mirage-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testRoundTrip() throws {
        let store = ConfigStore(fileURL: directory.appendingPathComponent("configuration.json"))
        guard case .fresh = store.load() else { return XCTFail("expected a fresh start") }
        var configuration = MirageConfiguration(displays: [DisplayConfig(name: "Studio"), DisplayConfig(name: "4K", colorGamut: .displayP3)])
        configuration.keepAwake.scope = .chosenDisplays
        configuration.hasLaunchedBefore = true
        try store.save(configuration)
        XCTAssertEqual(store.load(), .loaded(configuration))
    }

    func testMissingKeysUseDefaults() throws {
        let json = #"{"displays":[{"name":"Old","resolution":{"width":2560,"height":1440}}]}"#
        let configuration = try JSONDecoder().decode(MirageConfiguration.self, from: Data(json.utf8))
        let display = try XCTUnwrap(configuration.displays.first)
        XCTAssertEqual(display.name, "Old")
        XCTAssertEqual(display.resolution, Resolution(width: 2560, height: 1440))
        XCTAssertTrue(display.hiDPI)
        XCTAssertEqual(display.refreshRate, 60)
        XCTAssertEqual(display.diagonalInches, 26.9, accuracy: 0.05)
        XCTAssertEqual(configuration.keepAwake, KeepAwakeSettings())
        XCTAssertTrue(configuration.hasLaunchedBefore, "an existing file means Mirage ran before")
    }

    func testUnknownEnumValuesFallBack() throws {
        let json = #"{"displays":[{"name":"X","placement":"diagonal","colorGamut":"cmyk"}],"keepAwake":{"level":"nap"}}"#
        let configuration = try JSONDecoder().decode(MirageConfiguration.self, from: Data(json.utf8))
        XCTAssertEqual(configuration.displays.first?.placement, .automatic)
        XCTAssertEqual(configuration.displays.first?.colorGamut, .sRGB)
        XCTAssertEqual(configuration.keepAwake.level, .display)
    }

    func testCorruptFileIsMovedAside() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("configuration.json")
        try Data("{not json".utf8).write(to: url)
        let store = ConfigStore(fileURL: url)
        guard case .recovered(let configuration, let movedTo) = store.load() else { return XCTFail("expected recovery") }
        let backup = try XCTUnwrap(movedTo)
        XCTAssertEqual(configuration.displays, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertFalse(store.isSaveBlocked)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOneBadValueDoesntLoseTheOtherDisplays() throws {
        let json = #"""
        {"displays":[
          {"name":"Good","resolution":{"width":2560,"height":1440}},
          {"name":"Bad","resolution":{"width":1920},"refreshRate":"60","customPrimaries":{"red":{"x":0.6}},"connectAtLaunch":"yes"},
          42
        ],"keepAwake":{"enabled":"on","level":"system"}}
        """#
        let configuration = try JSONDecoder().decode(MirageConfiguration.self, from: Data(json.utf8))
        XCTAssertEqual(configuration.displays.map(\.name), ["Good", "Bad"])
        XCTAssertEqual(configuration.displays[0].resolution, Resolution(width: 2560, height: 1440))
        let bad = configuration.displays[1]
        XCTAssertEqual(bad.resolution, Resolution(width: 1920, height: 1080), "falls back to the default size")
        XCTAssertEqual(bad.refreshRate, 60)
        XCTAssertTrue(bad.connectAtLaunch)
        XCTAssertEqual(configuration.keepAwake.level, .system, "the readable keep-awake fields survive")
        XCTAssertTrue(configuration.keepAwake.enabled)
    }

    func testHugeHandEditedSizesAreClampedInsteadOfCrashing() throws {
        let json = #"{"displays":[{"name":"Huge","resolution":{"width":5000000000000000000,"height":-3},"additionalResolutions":[{"width":9000000000000000000,"height":2}]}]}"#
        let configuration = try JSONDecoder().decode(MirageConfiguration.self, from: Data(json.utf8))
        let display = try XCTUnwrap(configuration.displays.first)
        XCTAssertEqual(display.resolution, Resolution(width: Resolution.maxDimension, height: 0))
        XCTAssertTrue(display.hasErrors, "still reported as invalid")
        _ = ModePlan(config: display)
        var edited = DisplayConfig()
        edited.resolution.width = Int.max
        XCTAssertEqual(edited.sanitized.resolution.width, Resolution.maxDimension)
        _ = ModePlan(config: edited.sanitized)
    }

    func testEnvironmentOverride() {
        let store = ConfigStore.defaultStore(environment: ["MIRAGE_CONFIG_DIR": "/tmp/mirage-x"])
        XCTAssertEqual(store.fileURL.path, "/tmp/mirage-x/configuration.json")
    }
}

final class BetterDisplayImportTests: XCTestCase {
    func testImportsTheShapeOfEachVirtualScreen() {
        // Mirrors the keys BetterDisplay 4 writes for a 16:9 virtual screen.
        let prefs: [String: Any] = [
            "virtualScreenTagIDs": "[3]",
            "aspectWidth@VirtualScreen:3": 16,
            "aspectHeight@VirtualScreen:3": 9,
            "resolutionList@VirtualScreen:3": "[[1920,1080,0]]",
            "refreshRates@VirtualScreen:3": "[60]",
            "connected@VirtualScreen:3": 1,
            "displayTagID@VirtualScreen:3": 4,
            "name@Display:4": "Virtual 16:9",
            "hasHiDPI@Display:4": 1,
            "serial@VirtualScreen:3": 3_697_861_827,
        ]
        let configs = BetterDisplayImport.configs(fromPreferences: prefs)
        XCTAssertEqual(configs.count, 1)
        let config = configs[0]
        XCTAssertEqual(config.name, "Virtual 16:9")
        XCTAssertEqual(config.resolution, Resolution(width: 1920, height: 1080))
        XCTAssertTrue(config.hiDPI)
        XCTAssertEqual(config.refreshRate, 60)
        XCTAssertTrue(config.connectAtLaunch)
        XCTAssertEqual(config.vendorID, DisplayIdentity.mirageVendorID, "gets its own identity")
        XCTAssertNotEqual(config.serialNumber, 3_697_861_827)
    }

    func testFallsBackToTheAspectAndHandlesSeveralScreens() {
        let prefs: [String: Any] = [
            "virtualScreenTagIDs": "[1,2]",
            "aspectWidth@VirtualScreen:1": 16,
            "aspectHeight@VirtualScreen:1": 10,
            "resolutionList@VirtualScreen:2": "[[2560,1440,0],[1920,1080,0]]",
            "refreshRates@VirtualScreen:2": "[60,120]",
            "wasLastConnectAspectFlipped@VirtualScreen:2": 1,
        ]
        let configs = BetterDisplayImport.configs(fromPreferences: prefs)
        XCTAssertEqual(configs.count, 2)
        XCTAssertEqual(configs[0].resolution, Resolution(width: 1920, height: 1200))
        XCTAssertEqual(configs[0].name, "Virtual 16:10")
        XCTAssertEqual(configs[1].resolution, Resolution(width: 1440, height: 2560), "flipped to portrait")
        XCTAssertEqual(configs[1].additionalResolutions, [Resolution(width: 1080, height: 1920)])
        XCTAssertEqual(configs[1].refreshRate, 120)
        XCTAssertEqual(configs[1].additionalRefreshRates, [60])
    }

    func testNothingToImport() {
        XCTAssertEqual(BetterDisplayImport.configs(fromPreferences: [:]), [])
        XCTAssertEqual(BetterDisplayImport.configs(fromPreferences: ["virtualScreenTagIDs": "garbage"]), [])
    }
}

final class RetryPolicyTests: XCTestCase {
    func testFastThenSlowOrGiveUp() {
        XCTAssertEqual(RetryPolicy.delay(attempt: 0, keepsTrying: false), 1)
        XCTAssertEqual(RetryPolicy.delay(attempt: 4, keepsTrying: false), 16)
        let last = RetryPolicy.fastDelays.count - 1
        XCTAssertEqual(RetryPolicy.delay(attempt: last, keepsTrying: false), 30)
        XCTAssertNil(RetryPolicy.delay(attempt: last + 1, keepsTrying: false), "an ordinary display gives up")
        XCTAssertEqual(RetryPolicy.delay(attempt: last + 1, keepsTrying: true), RetryPolicy.slowDelay)
        XCTAssertEqual(RetryPolicy.delay(attempt: 10_000, keepsTrying: true), RetryPolicy.slowDelay,
                       "a connect-at-launch display is never given up on")
    }
}

final class ReleaseVersionTests: XCTestCase {
    func testParsingAndOrdering() {
        XCTAssertEqual(ReleaseVersion("v0.1.0")?.components, [0, 1, 0])
        XCTAssertEqual(ReleaseVersion(" 1.2 ")?.components, [1, 2])
        XCTAssertNil(ReleaseVersion("1.2.x"))
        XCTAssertNil(ReleaseVersion("1..2"))
        XCTAssertNil(ReleaseVersion("v1.2.3-beta"))
        XCTAssertNil(ReleaseVersion("1.2.3.4.5"))
        XCTAssertLessThan(ReleaseVersion("0.1.0")!, ReleaseVersion("0.1.1")!)
        XCTAssertLessThan(ReleaseVersion("0.9.9")!, ReleaseVersion("0.10.0")!)
        XCTAssertEqual(ReleaseVersion("1.0")!, ReleaseVersion("1.0.0")!)
    }

    func testOnlyThisRepositorysReleasePagesAreTrusted() throws {
        let good = GitHubRelease(tagName: "v0.2.0", htmlURL: URL(string: "https://github.com/SaiBarathR/mirage/releases/tag/v0.2.0")!)
        XCTAssertNotNil(good.trustedURL)
        for bad in ["http://github.com/SaiBarathR/mirage/releases/tag/v1", "https://evil.com/SaiBarathR/mirage/releases/x",
                    "https://github.com/someone/mirage/releases/tag/v1", "https://github.com/SaiBarathR/mirage/archive/x"] {
            XCTAssertNil(GitHubRelease(tagName: "v1", htmlURL: URL(string: bad)!).trustedURL, bad)
        }
        let json = #"{"tag_name":"v0.3.0","html_url":"https://github.com/SaiBarathR/mirage/releases/tag/v0.3.0","name":"x"}"#
        let decoded = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.tagName, "v0.3.0")
    }
}
