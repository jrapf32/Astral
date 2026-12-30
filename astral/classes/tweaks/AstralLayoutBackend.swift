import Foundation
import SwiftUI
import UIKit

/// Saved Astral Studio layout data. Field names and defaults are kept stable so
/// existing `lara.appearance.preview.v1` data still decodes.
struct AppearanceDraft: Codable, Equatable {
    var columns = 4
    var rows = 6
    var dock = true
    var glass = true
    var tint = 0.59

    var valid: Bool {
        (3...6).contains(columns) && (4...8).contains(rows) && (0...1).contains(tint)
    }
}

struct AstralLayoutReport: Equatable {
    var applied: [String] = []
    var skipped: [String] = []
    var errors: [String] = []
    var notes: [String] = []

    var hasChanges: Bool { !applied.isEmpty }
    var succeeded: Bool { hasChanges && errors.isEmpty }

    var title: String {
        if hasChanges && errors.isEmpty && skipped.isEmpty { return "Layout Applied" }
        if hasChanges { return "Layout Partially Applied" }
        return "Layout Not Applied"
    }

    var message: String {
        var sections: [String] = []
        if !applied.isEmpty {
            sections.append("Applied:\n" + applied.map { "• \($0)" }.joined(separator: "\n"))
        }
        if !skipped.isEmpty {
            sections.append("Skipped:\n" + skipped.map { "• \($0)" }.joined(separator: "\n"))
        }
        if !errors.isEmpty {
            sections.append("Failed:\n" + errors.map { "• \($0)" }.joined(separator: "\n"))
        }
        sections.append(contentsOf: notes)
        return sections.joined(separator: "\n\n")
    }
}

/// Applies Astral Studio layouts through the active exploit session:
/// - Home Screen grid through SpringBoard RemoteCall (`ch_sbcustomizer_apply_grid`)
/// - Dock material and tint through VFS/SBX file writes
/// - Dock Liquid Glass switch through GlobalPreferences
@MainActor
enum AstralLayoutBackend {
    private static let globalPreferencesPath = "/var/Managed Preferences/mobile/.GlobalPreferences.plist"
    private static let dockDirectory = "/System/Library/PrivateFrameworks/CoreMaterial.framework/"
    private static let dockMaterialFiles = ["dockDark", "dockLight"]

    static func apply(_ layout: AppearanceDraft) async -> AstralLayoutReport {
        let mgr = laramgr.shared
        var report = AstralLayoutReport()

        // 1. Home Screen grid: needs SpringBoard RemoteCall.
        if let proc = mgr.sbProc, mgr.rcready, !proc.isBroken {
            do {
                try await applyGrid(columns: layout.columns, rows: layout.rows, mgr: mgr)
                report.applied.append("Home Screen grid \(layout.columns) × \(layout.rows)")
            } catch {
                report.errors.append("Home Screen grid: \(error.localizedDescription)")
            }
        } else {
            report.skipped.append("Home Screen grid: initialize SpringBoard RemoteCall first")
        }

        // 2. Dock material/tint and Glass switch: need VFS or sandbox escape.
        if mgr.vfsready || mgr.sbxready {
            do {
                try applyDockMaterial(visible: layout.dock, tint: layout.tint, mgr: mgr)
                report.applied.append(layout.dock ? "Dock background and tint" : "Dock background hidden")
            } catch {
                report.errors.append("Dock background: \(error.localizedDescription)")
            }

            if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 {
                do {
                    try applyDockGlass(layout.glass, mgr: mgr)
                    report.applied.append(layout.glass ? "Liquid Glass on Dock enabled" : "Liquid Glass on Dock disabled")
                    report.notes.append("Liquid Glass changes take effect after a respring or reboot.")
                } catch {
                    report.errors.append("Dock Liquid Glass: \(error.localizedDescription)")
                }
            } else if !layout.glass {
                report.notes.append("The Dock Liquid Glass option requires iOS 26 or later.")
            }
        } else {
            report.skipped.append("Dock style: initialize VFS or the sandbox escape first")
        }

        return report
    }

    static func present(_ report: AstralLayoutReport, mgr: laramgr) {
        guard report.hasChanges else {
            Alertinator.shared.alert(title: report.title, body: report.message)
            return
        }
        if report.errors.isEmpty {
            Alertinator.shared.alert(
                title: report.title,
                body: report.message + "\n\nRespring to refresh the Home Screen.",
                actionLabel: "Respring",
                action: { mgr.respring() }
            )
        } else {
            Alertinator.shared.alert(title: report.title, body: report.message)
        }
    }

    private static func applyGrid(columns: Int, rows: Int, mgr: laramgr) async throws {
        guard mgr.rcready, let proc = mgr.sbProc, !proc.isBroken else {
            throw LoaderError("SpringBoard RemoteCall is unavailable.")
        }
        let ok: Bool = await withCheckedContinuation { continuation in
            CyanideHomeRuntime.runSpringBoardWithSession(
                mgr,
                name: "Astral Studio · Grid \(columns)×\(rows)",
                work: { _ in
                    ch_sbcustomizer_apply_grid(Int32(columns), Int32(rows))
                },
                completion: { success in
                    continuation.resume(returning: success)
                }
            )
        }
        guard ok else {
            throw LoaderError("SpringBoard did not confirm the grid change.")
        }
    }

    private static func applyDockMaterial(visible: Bool, tint: Double, mgr: laramgr) throws {
        let ciColor: CIColor
        let blur: Int
        if visible {
            let color = UIColor(hue: CGFloat(tint), saturation: 0.75, brightness: 0.9, alpha: 1)
            ciColor = CIColor(color: color)
            blur = 30
        } else {
            ciColor = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            blur = 0
        }

        do {
            try SpringboardColorManager.createColor(forType: .dock, color: ciColor, blur: blur, asTemp: false)
        } catch {
            throw LoaderError("Could not build dock material: \(error)")
        }
        guard let staging = SpringboardColorManager.getBackgroundDirectory() else {
            throw LoaderError("Could not access the dock staging directory.")
        }

        var failures: [String] = []
        for file in dockMaterialFiles {
            let source = staging.appendingPathComponent(file + ".materialrecipe")
            let data: Data
            do {
                data = try Data(contentsOf: source)
            } catch {
                failures.append("\(file): \(error.localizedDescription)")
                continue
            }
            let result = mgr.lara_overwritefile(target: dockDirectory + file + ".materialrecipe", data: data)
            if !result.ok {
                failures.append("\(file): \(result.message)")
            }
        }
        guard failures.isEmpty else {
            throw LoaderError(failures.joined(separator: "; "))
        }
    }

    private static func applyDockGlass(_ enabled: Bool, mgr: laramgr) throws {
        let url = URL(fileURLWithPath: globalPreferencesPath)
        let data = try Data(contentsOf: url)
        var format = PropertyListSerialization.PropertyListFormat.binary
        let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [.mutableContainersAndLeaves],
            format: &format
        )
        guard let dictionary = plist as? NSMutableDictionary else {
            throw LoaderError("Global Preferences is not a dictionary.")
        }
        if enabled {
            dictionary.removeObject(forKey: "SBDisableGlassDock")
        } else {
            dictionary["SBDisableGlassDock"] = true
        }
        guard PropertyListSerialization.propertyList(dictionary, isValidFor: .binary) else {
            throw LoaderError("Global Preferences is not a valid property list.")
        }
        let output = try PropertyListSerialization.data(
            fromPropertyList: dictionary,
            format: .binary,
            options: 0
        )
        guard !output.isEmpty else {
            throw LoaderError("Refusing to write an empty Global Preferences file.")
        }
        let result = mgr.lara_overwritefile(target: globalPreferencesPath, data: output)
        guard result.ok else {
            throw LoaderError(result.message)
        }
    }
}
