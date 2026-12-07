import CoreTelephony
import Foundation
import SwiftUI

// MARK: - The honest limit (read this first)
/// Dual-SIM line selection — what iOS actually allows, and what it does not.
///
/// HARD LIMIT, iOS public API only: there is NO public API for a
/// third-party app to choose the SIM for a `tel:` call. The line is
/// decided by iOS itself: the Default Voice Line
/// （设置 → 蜂窝网络 → 默认语音号码） or the per-contact preferred
/// line set in the system Contacts app. Apple's DMA dual-SIM APIs are
/// in development and NOT released, so there is no supported way to
/// force a line from here.
///
/// What this file does instead — the best honest solution, and a
/// TEMPORARY one: the approach below exists only because iOS does
/// not let a third-party app choose the SIM for a `tel:` call and
/// Apple has not opened the relevant API (their DMA dual-SIM APIs
/// are still in development). If Apple ever ships a supported API,
/// this whole workaround should be replaced by a direct line choice.
///   1. Detect the lines present on the device (CoreTelephony).
///   2. Let the user map each detected line to 主号 / 副卡 once, and
///      store a global choice plus a per-contact override.
///   3. Show that choice wherever a call is made, and record it on
///      the Recents entry as the *selected* line — never as the line
///      actually used, which the app cannot know.
///   4. When the user picks a specific line for a contact, show a
///      one-time guidance sheet: it explains iOS decides the line,
///      and offers to open the system contact card so the user can set
///      that contact's preferred line once. After that, `tel:` calls
///      to that contact use the chosen line, because iOS respects the
///      system per-contact preferred line.
///
/// No private APIs, no entitlements, no undocumented URL schemes.
/// `serviceSubscriberCellularProviders` is deprecated in iOS 16 but
/// still functional on iOS 16/17/26/27; there is no replacement public
/// API for listing lines.

// MARK: - Shared copy

/// The one notice used everywhere the dual-SIM approach is explained
/// (guidance sheet, diagnostics 双卡 section, contact-detail line
/// row), so the wording stays identical. It states plainly that this
/// is a TEMPORARY workaround forced by iOS system limitations: no
/// public API lets a third-party app choose the SIM for a `tel:`
/// call, and Apple's DMA dual-SIM APIs are still in development.
enum DualSIMCopy {
    static let temporaryStrategyNotice = "受 iOS 系统限制，第三方 App 无法在拨号时直接指定 SIM 卡（苹果尚未开放相关接口，双卡管理 API 仍在开发中）。本 App 采用的只是临时方案：记下你想用的线路（主号/副卡），给某个联系人选了主号/副卡后，首次拨打时会提示你去系统名片里设首选线路，设一次之后，系统拨打该联系人时就会优先用这张卡。实际用哪张卡始终由 iOS 决定，本 App 无法强制。"
}

// MARK: - Types

/// Which line the user wants a call to use. `.auto` means: express no
/// preference — iOS uses the Default Voice Line.
enum LineChoice: String, Codable, Equatable, CaseIterable {
    case auto
    case primary    // 主号
    case secondary  // 副卡

    var label: String {
        switch self {
        case .auto: return "自动"
        case .primary: return "主号"
        case .secondary: return "副卡"
        }
    }
}

/// The slot a detected line is mapped to. The user assigns these once;
/// the app never sees plan labels or the system's default voice line,
/// so it cannot guess the mapping itself.
enum LineSlot: String, Codable, Equatable, Hashable {
    case primary
    case secondary

    var label: String {
        switch self {
        case .primary: return "主号"
        case .secondary: return "副卡"
        }
    }
}

/// One detected cellular line (a SIM / eSIM slot).
struct SIMLine: Identifiable, Equatable, Codable {
    /// CoreTelephony service identifier (e.g. "00000001"). Stable
    /// across launches for the same SIM; changes if the SIM is swapped.
    let id: String
    /// Carrier name as reported by the system (e.g. "中国移动").
    let carrierName: String
}

// MARK: - Detection

/// Reads the lines present on the device via CoreTelephony.
enum SIMLineDetector {
    /// Lines sorted by service identifier, so the order is stable.
    /// Returns [] when there is no cellular service (e.g. simulator,
    /// iPad without cellular, or no SIM inserted).
    static func detectedLines() -> [SIMLine] {
        let info = CTTelephonyNetworkInfo()
        // Deprecated in iOS 16 but still functional; no replacement
        // public API exists for listing lines.
        guard let providers = info.serviceSubscriberCellularProviders else { return [] }
        return providers
            .sorted { $0.key < $1.key }
            .compactMap { (key, carrier) in
                guard let name = carrier.carrierName, !name.isEmpty else { return nil }
                return SIMLine(id: key, carrierName: name)
            }
    }
}

// MARK: - Pure logic (unit-testable, no CoreTelephony, no UserDefaults)

/// The line-selection rules, as pure functions so they can be tested
/// without a device, a SIM, or UserDefaults.
enum DualSIMLogic {
    /// The line selector is only useful with two or more lines. With
    /// 0–1 lines the whole line-selection UI stays hidden.
    static func shouldShowSelector(lineCount: Int) -> Bool { lineCount >= 2 }

    /// The effective choice for a call: a per-contact override wins
    /// when it is not `.auto`; otherwise the global choice applies.
    static func effectiveChoice(global: LineChoice, override: LineChoice) -> LineChoice {
        override == .auto ? global : override
    }

    /// Default mapping for a fresh set of lines: first line → 主号,
    /// every other line → 副卡.
    static func defaultMapping(lines: [SIMLine]) -> [String: LineSlot] {
        var result: [String: LineSlot] = [:]
        for (index, line) in lines.enumerated() {
            result[line.id] = index == 0 ? .primary : .secondary
        }
        return result
    }

    /// Resolve a stored mapping against the lines actually present:
    /// drop entries for lines that no longer exist, keep the user's
    /// slot assignments where they are still valid (one line per
    /// slot, first in line order wins), and fill any unmapped line
    /// with the free slot (or 副卡 when both slots are taken).
    static func resolvedMapping(_ mapping: [String: LineSlot], lines: [SIMLine]) -> [String: LineSlot] {
        let ids = Set(lines.map { $0.id })
        let valid = mapping.filter { ids.contains($0.key) }
        var result: [String: LineSlot] = [:]
        var used: Set<LineSlot> = []
        for line in lines {
            if let slot = valid[line.id], !used.contains(slot) {
                result[line.id] = slot
                used.insert(slot)
            }
        }
        for line in lines where result[line.id] == nil {
            let slot: LineSlot = used.contains(.primary) ? .secondary : .primary
            result[line.id] = slot
            used.insert(slot)
        }
        return result
    }

    /// Assign `slot` to line `id`, swapping the other line that held
    /// that slot to the opposite slot, so two lines never share a slot.
    static func mapping(afterSetting slot: LineSlot, for id: String, in mapping: [String: LineSlot]) -> [String: LineSlot] {
        var result = mapping
        for (key, value) in result where key != id && value == slot {
            result[key] = slot == .primary ? .secondary : .primary
        }
        result[id] = slot
        return result
    }

    /// Display name for a choice, e.g. "主号（中国移动）". Falls back
    /// to the bare slot label when the line is not currently detected.
    static func displayName(for choice: LineChoice, lines: [SIMLine], mapping: [String: LineSlot]) -> String {
        switch choice {
        case .auto:
            return "自动"
        case .primary, .secondary:
            let slot: LineSlot = choice == .primary ? .primary : .secondary
            if let line = lines.first(where: { mapping[$0.id] == slot }) {
                return "\(slot.label)（\(line.carrierName)）"
            }
            return slot.label
        }
    }
}

// MARK: - Store

/// Holds the detected lines, the user's 主号/副卡 mapping, the global
/// choice and the per-contact overrides. Everything is persisted in
/// UserDefaults; nothing leaves the device.
@MainActor
final class DualSIMStore: ObservableObject {
    @Published private(set) var detectedLines: [SIMLine] = []
    /// Service identifier → slot. Always resolved against the
    /// currently detected lines (see `DualSIMLogic.resolvedMapping`).
    @Published private(set) var mapping: [String: LineSlot] = [:]
    /// Global default choice, used when a contact has no override.
    @Published var globalChoice: LineChoice = .auto {
        didSet { Self.saveGlobalChoice(globalChoice, to: userDefaults) }
    }
    /// Per-contact overrides, keyed by CNContact.identifier. Only
    /// non-`.auto` choices are stored; `.auto` means "follow global".
    @Published private(set) var overrides: [String: LineChoice] = [:]

    private let userDefaults: UserDefaults
    /// Contact ids for which the one-time line guidance sheet was
    /// already shown. Persisted, so it stays one-time across launches.
    private var guidanceShownIDs: Set<String>

    private enum Keys {
        static let mapping = "t9-sim-line-mapping"
        static let globalChoice = "t9-sim-global-choice"
        static let overrides = "t9-sim-contact-overrides"
        static let guidanceShown = "t9-sim-guidance-shown"
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.mapping = Self.loadMapping(from: userDefaults)
        self.globalChoice = Self.loadGlobalChoice(from: userDefaults)
        self.overrides = Self.loadOverrides(from: userDefaults)
        self.guidanceShownIDs = Self.loadGuidanceShown(from: userDefaults)
        refresh()
    }

    /// True only when two or more lines are detected. All
    /// line-selection UI is gated on this.
    var hasDualSIM: Bool { DualSIMLogic.shouldShowSelector(lineCount: detectedLines.count) }

    /// Re-detect lines and re-resolve the mapping against them. Safe
    /// to call on every appear: it only republishes when something
    /// actually changed.
    func refresh() {
        let lines = SIMLineDetector.detectedLines()
        let resolved = DualSIMLogic.resolvedMapping(mapping, lines: lines)
        if lines != detectedLines || resolved != mapping {
            detectedLines = lines
            mapping = resolved
            Self.saveMapping(resolved, to: userDefaults)
        }
    }

    /// The stored per-contact setting (`.auto` = follow the global
    /// choice). Use this for the picker's binding.
    func override(forContactID id: String) -> LineChoice {
        overrides[id] ?? .auto
    }

    /// The choice that actually applies to a call to this contact.
    func choice(forContactID id: String) -> LineChoice {
        DualSIMLogic.effectiveChoice(global: globalChoice, override: override(forContactID: id))
    }

    func setChoice(_ choice: LineChoice, forContactID id: String) {
        if choice == .auto {
            overrides.removeValue(forKey: id)
        } else {
            overrides[id] = choice
        }
        Self.saveOverrides(overrides, to: userDefaults)
    }

    /// Assign a slot to a detected line (swaps the other line if it
    /// held that slot). Called from the diagnostics mapping editor.
    func setSlot(_ slot: LineSlot, forLineID id: String) {
        mapping = DualSIMLogic.mapping(afterSetting: slot, for: id, in: mapping)
        Self.saveMapping(mapping, to: userDefaults)
    }

    /// Display name for a choice, e.g. "主号（中国移动）".
    func displayName(for choice: LineChoice) -> String {
        DualSIMLogic.displayName(for: choice, lines: detectedLines, mapping: mapping)
    }

    /// One-time guidance: returns true exactly once per contact, only
    /// when the contact has a specific (non-自动) line chosen. Call it
    /// when a call is placed; when it returns true, show
    /// `LineGuidanceSheet` for that contact.
    func consumeGuidance(forContactID id: String, choice: LineChoice) -> Bool {
        guard choice != .auto, !guidanceShownIDs.contains(id) else { return false }
        guidanceShownIDs.insert(id)
        Self.saveGuidanceShown(guidanceShownIDs, to: userDefaults)
        return true
    }

    // MARK: - Persistence (static so tests can drive them directly)

    static func loadMapping(from defaults: UserDefaults) -> [String: LineSlot] {
        guard let data = defaults.data(forKey: Keys.mapping),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        var result: [String: LineSlot] = [:]
        for (key, value) in raw {
            if let slot = LineSlot(rawValue: value) { result[key] = slot }
        }
        return result
    }

    static func saveMapping(_ mapping: [String: LineSlot], to defaults: UserDefaults) {
        let raw = Dictionary(uniqueKeysWithValues: mapping.map { ($0.key, $0.value.rawValue) })
        if let data = try? JSONEncoder().encode(raw) {
            defaults.set(data, forKey: Keys.mapping)
        }
    }

    static func loadGlobalChoice(from defaults: UserDefaults) -> LineChoice {
        guard let raw = defaults.string(forKey: Keys.globalChoice),
              let choice = LineChoice(rawValue: raw) else { return .auto }
        return choice
    }

    static func saveGlobalChoice(_ choice: LineChoice, to defaults: UserDefaults) {
        defaults.set(choice.rawValue, forKey: Keys.globalChoice)
    }

    static func loadOverrides(from defaults: UserDefaults) -> [String: LineChoice] {
        guard let data = defaults.data(forKey: Keys.overrides),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        var result: [String: LineChoice] = [:]
        for (key, value) in raw {
            if let choice = LineChoice(rawValue: value) { result[key] = choice }
        }
        return result
    }

    static func saveOverrides(_ overrides: [String: LineChoice], to defaults: UserDefaults) {
        let raw = Dictionary(uniqueKeysWithValues: overrides.map { ($0.key, $0.value.rawValue) })
        if let data = try? JSONEncoder().encode(raw) {
            defaults.set(data, forKey: Keys.overrides)
        }
    }

    static func loadGuidanceShown(from defaults: UserDefaults) -> Set<String> {
        guard let data = defaults.data(forKey: Keys.guidanceShown),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids)
    }

    static func saveGuidanceShown(_ ids: Set<String>, to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(Array(ids)) {
            defaults.set(data, forKey: Keys.guidanceShown)
        }
    }
}

// MARK: - Guidance sheet

/// One-time sheet shown when the user dials a contact with a specific
/// （非自动） line chosen. It states plainly that iOS decides the
/// line, explains the two system settings that actually control it,
/// and offers to open the system contact card so the user can set
/// that contact's preferred line once.
struct LineGuidanceSheet: View {
    let contact: AppContact
    let choice: LineChoice
    /// Called when the user taps "打开系统联系人名片": the parent
    /// dismisses this sheet and opens the system card.
    let onOpenContactCard: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("你为 \(contact.displayName) 选择了用「\(choice.label)」拨打。")
                        .font(.headline)
                    Text(DualSIMCopy.temporaryStrategyNotice)
                }
                Section("怎么做（只需设一次）") {
                    Text("1. 点下面的按钮，打开系统联系人名片。")
                    Text("2. 在名片里找到这个联系人的电话号码，按系统提示把「\(choice.label)」设为该联系人的首选线路。")
                    Text("3. 设好之后，以后从本 App 打给 \(contact.displayName)，系统都会优先用这张卡。")
                }
                Section("全局默认线路") {
                    Text("不针对某个联系人时，系统用的是默认语音号码，改它请去「设置 → 蜂窝网络 → 默认语音号码」。")
                }
                Section {
                    Button("打开系统联系人名片") {
                        onOpenContactCard()
                    }
                    Button("知道了", role: .cancel) { dismiss() }
                }
            }
            .navigationTitle("选卡说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
