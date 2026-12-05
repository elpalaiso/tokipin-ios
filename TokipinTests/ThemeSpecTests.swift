import SwiftUI
import UIKit
import XCTest
@testable import Tokipin

/// UX v0.10–v0.11 theme groups, against `ThemeKey`, `ThemeRules` and `RabbitStyle` (the port of
/// ../tokipin/native-spec/v0.11/theme.cjs), and the app's colour table against the JSON's
/// `theme.themes`. The file is the one `NativeUXSpecTests` pins.
@MainActor
final class ThemeSpecTests: XCTestCase {
    static let groups: Set<String> = ["themeStored", "themePick", "themeContrast", "themePicker", "rabbitStyle",
                                       "startThemeDots", "startThemePick", "startThemeStart"]

    private static var cached: [String: Any]?
    private func spec() throws -> [String: Any] {
        if let cached = Self.cached { return cached }
        let data = try Data(contentsOf: NativeUXSpecTests.specURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        Self.cached = json
        return json
    }

    private func theme() throws -> [String: Any] { try XCTUnwrap(spec()["theme"] as? [String: Any]) }

    private func cases(_ group: String) throws -> [(id: String, given: [String: Any], expected: [String: Any])] {
        let tests = try XCTUnwrap(spec()["tests"] as? [[String: Any]])
        let found = tests.filter { $0["group"] as? String == group }.map {
            ($0["id"] as? String ?? "?", $0["given"] as? [String: Any] ?? [:], $0["expected"] as? [String: Any] ?? [:])
        }
        XCTAssertFalse(found.isEmpty, "No cases for \(group)")
        return found
    }

    private func number(_ value: Any?) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }
    private func key(_ value: Any?) throws -> ThemeKey { try XCTUnwrap(ThemeKey(rawValue: value as? String ?? "")) }

    /// sRGB components of a role colour, 0–255 and alpha.
    private func rgba(_ color: Color) -> (r: Int, g: Int, b: Int, a: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()), Double(a))
    }

    private func role(_ colors: ThemeColors, _ name: String) throws -> Color {
        let property = name.split(separator: ".").enumerated()
            .map { $0.offset == 0 ? String($0.element) : $0.element.prefix(1).uppercased() + $0.element.dropFirst() }
            .joined()
        let mirror = Mirror(reflecting: colors)
        return try XCTUnwrap(mirror.children.first { $0.label == property }?.value as? Color, name)
    }

    // MARK: Values

    func testOrderDefaultAndNamesMatchTheDocument() throws {
        let t = try theme()
        XCTAssertEqual(t["order"] as? [String], ThemeKey.allCases.map(\.rawValue))
        XCTAssertEqual(t["default"] as? String, ThemeKey.fallback.rawValue)
        XCTAssertEqual(ThemeState.storageKey, (t["storage"] as? [String: Any])?["key"] as? String)
        XCTAssertEqual(number(t["crossfadeMs"]), CGFloat(ThemeRules.crossfadeMs))
        XCTAssertEqual(number((t["rabbit"] as? [String: Any])?["silhouetteMax"]), RabbitStyle.silhouetteMax)
    }

    func testEveryRoleOfEveryThemeIsTheDocumentsValue() throws {
        let t = try theme()
        let roles = try XCTUnwrap(t["roles"] as? [String])
        XCTAssertEqual(roles.count, 22)
        XCTAssertEqual(Mirror(reflecting: ThemeColors.cocoa).children.count, roles.count)
        let themes = try XCTUnwrap(t["themes"] as? [String: [String: Any]])
        for key in ThemeKey.allCases {
            let values = try XCTUnwrap(themes[key.rawValue])
            for name in roles {
                let value = values[name]
                let hex: String, alpha: Double
                if let plain = value as? String {
                    (hex, alpha) = (plain, 1)
                } else {
                    let object = try XCTUnwrap(value as? [String: Any])
                    (hex, alpha) = (try XCTUnwrap(object["color"] as? String), Double(number(object["alpha"])))
                }
                let n = try XCTUnwrap(Int(hex.dropFirst(), radix: 16))
                let got = rgba(try role(key.colors, name))
                XCTAssertEqual([got.r, got.g, got.b], [(n >> 16) & 255, (n >> 8) & 255, n & 255], "\(key) \(name)")
                XCTAssertEqual(got.a, alpha, accuracy: 0.001, "\(key) \(name)")
            }
        }
    }

    func testPickerConstantsMatchTheDocument() throws {
        let p = try XCTUnwrap(theme()["picker"] as? [String: Any])
        typealias P = ThemeRules.Picker
        let pairs: [(String, CGFloat)] = [
            ("sidePadding", P.sidePadding), ("columnGap", P.columnGap), ("rowGap", P.rowGap),
            ("tileHeight", P.tileHeight), ("tileRadius", P.tileRadius), ("border", P.border),
            ("selectedBorder", P.selectedBorder), ("nameGap", P.nameGap), ("nameInset", P.nameInset),
            ("checkSize", P.checkSize), ("checkGap", P.checkGap)
        ]
        XCTAssertEqual(p.count, pairs.count)
        for (name, value) in pairs { XCTAssertEqual(number(p[name]), value, name) }
    }

    // MARK: Groups

    func testThemeStored() throws {
        for c in try cases("themeStored") {
            let stored = c.given["stored"].flatMap { $0 is NSNull ? nil : $0 }
            XCTAssertEqual(ThemeKey.stored(stored).rawValue, c.expected["theme"] as? String, c.id)
        }
    }

    func testThemeStoredReadsTheDevicesSettings() {
        let defaults = UserDefaults(suiteName: "ThemeSpecTests")!
        defaults.removePersistentDomain(forName: "ThemeSpecTests")
        XCTAssertEqual(ThemeState(defaults: defaults).key, .moon)
        XCTAssertNil(defaults.object(forKey: ThemeState.storageKey), "reading the default saves nothing")
        let state = ThemeState(defaults: defaults)
        XCTAssertFalse(state.apply(.moon), "the default is already applied")
        XCTAssertTrue(state.apply(.sage))
        XCTAssertFalse(state.apply(.sage))
        XCTAssertEqual(ThemeState(defaults: defaults).key, .sage)
        defaults.set("dawn", forKey: ThemeState.storageKey)
        XCTAssertEqual(ThemeState(defaults: defaults).key, .moon)
        defaults.set("cocoa", forKey: ThemeState.storageKey)
        XCTAssertEqual(ThemeState(defaults: defaults).key, .cocoa, "a saved cocoa stays after the default moved to moon")
        defaults.removePersistentDomain(forName: "ThemeSpecTests")
    }

    func testThemePick() throws {
        for c in try cases("themePick") {
            let pick = ThemeRules.pick(current: try key(c.given["current"]), tapped: try key(c.given["tapped"]),
                                       haptics: c.given["haptics"] as? Bool ?? false,
                                       reduceMotion: c.given["reduceMotion"] as? Bool ?? false)
            XCTAssertEqual(pick.theme.rawValue, c.expected["theme"] as? String, c.id)
            XCTAssertEqual(pick.changed, c.expected["changed"] as? Bool, c.id)
            XCTAssertEqual(pick.haptic, (c.expected["haptic"] as? String) == "selection", c.id)
            XCTAssertEqual(CGFloat(pick.crossfadeMs), number(c.expected["crossfadeMs"]), c.id)
        }
    }

    /// The ratios from the app's own colours, so a wrong table value would show here too.
    func testThemeContrast() throws {
        func channel(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        func luminance(_ color: Color) -> Double {
            let c = rgba(color)
            return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
        }
        for c in try cases("themeContrast") {
            let colors = try key(c.given["theme"]).colors
            let a = luminance(try role(colors, c.given["foreground"] as? String ?? ""))
            let b = luminance(try role(colors, c.given["background"] as? String ?? ""))
            let ratio = ((max(a, b) + 0.05) / (min(a, b) + 0.05) * 100).rounded() / 100
            XCTAssertEqual(ratio, Double(number(c.expected["ratio"])), accuracy: 0.001, c.id)
            XCTAssertEqual(ratio >= Double(number(c.given["minimum"])), c.expected["passes"] as? Bool, c.id)
        }
    }

    func testThemePicker() throws {
        for c in try cases("themePicker") {
            let layout = ThemeRules.pickerLayout(sheetWidth: number(c.given["sheetWidth"]), widestName: number(c.given["widestName"]))
            XCTAssertEqual(CGFloat(layout.columns), number(c.expected["columns"]), c.id)
            XCTAssertEqual(layout.tileWidth, number(c.expected["tileWidth"]), accuracy: 0.001, c.id)
        }
    }

    func testRabbitStyle() throws {
        for c in try cases("rabbitStyle") {
            let style = RabbitStyle.isSilhouette(height: number(c.given["height"])) ? "silhouette" : "glass"
            XCTAssertEqual(style, c.expected["style"] as? String, c.id)
        }
    }

    // MARK: Start sheet (v0.11)

    func testStartSheetConstantsMatchTheDocument() throws {
        let p = try XCTUnwrap(theme()["startSheet"] as? [String: Any])
        typealias S = ThemeRules.StartSheet
        let pairs: [(String, CGFloat)] = [
            ("dotSize", S.dotSize), ("dotGap", S.dotGap), ("accentDot", S.accentDot), ("dotBorder", S.dotBorder),
            ("ringSize", S.ringSize), ("ringWidth", S.ringWidth), ("titleToDots", S.titleToDots),
            ("dotsToHint", S.dotsToHint), ("hintToStart", S.hintToStart)
        ]
        for (name, value) in pairs { XCTAssertEqual(number(p[name]), value, name) }
        XCTAssertEqual(p["hintRole"] as? String, "text.secondary")
    }

    func testStartThemeDots() throws {
        for c in try cases("startThemeDots") {
            let stored = c.given["stored"].flatMap { $0 is NSNull ? nil : $0 }
            let dots = ThemeRules.startDots(stored: stored)
            XCTAssertEqual(dots.dots.map(\.rawValue), c.expected["dots"] as? [String], c.id)
            XCTAssertEqual(dots.ringed.rawValue, c.expected["ringed"] as? String, c.id)
        }
    }

    func testStartThemePick() throws {
        for c in try cases("startThemePick") {
            let result = ThemeRules.startPick(current: try key(c.given["current"]), tapped: try key(c.given["tapped"]),
                                              haptics: c.given["haptics"] as? Bool ?? false,
                                              reduceMotion: c.given["reduceMotion"] as? Bool ?? false)
            XCTAssertEqual(result.pick.theme.rawValue, c.expected["theme"] as? String, c.id)
            XCTAssertEqual(result.pick.changed, c.expected["changed"] as? Bool, c.id)
            XCTAssertEqual(result.pick.haptic, (c.expected["haptic"] as? String) == "selection", c.id)
            XCTAssertEqual(CGFloat(result.pick.crossfadeMs), number(c.expected["crossfadeMs"]), c.id)
            XCTAssertEqual(result.saved?.rawValue, c.expected["saved"] as? String, c.id)
            XCTAssertEqual(result.sheetOpen, c.expected["sheetOpen"] as? Bool, c.id)
        }
    }

    func testStartThemeStart() throws {
        for c in try cases("startThemeStart") {
            let result = ThemeRules.start(current: try key(c.given["current"]))
            XCTAssertEqual(result.theme.rawValue, c.expected["theme"] as? String, c.id)
            XCTAssertEqual(result.sheetOpen, c.expected["sheetOpen"] as? Bool, c.id)
        }
    }
}
