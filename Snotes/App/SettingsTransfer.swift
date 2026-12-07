import AppKit
import SnotesCore

extension Notification.Name {
    /// The filters were replaced from outside their list in Settings.
    static let filtersImported = Notification.Name("filtersImported")
}

/// Export Settings and Import Settings.
///
/// The window layout, the notes folder and anything about particular notes are
/// not settings, and stay where they are.
@MainActor
enum SettingsTransfer {
    private enum Kind { case flag, number, whole, text }

    private static let keys: [String: Kind] = [
        PreferenceKey.theme: .text,
        PreferenceKey.paneColor: .whole,
        PreferenceKey.showsStatusBar: .flag,
        PreferenceKey.fontFamily: .text,
        PreferenceKey.fontSize: .number,
        PreferenceKey.tabWidth: .whole,
        PreferenceKey.allFonts: .flag,
        PreferenceKey.highlightsCurrentLine: .flag,
        PreferenceKey.richFontFamily: .text,
        PreferenceKey.richFontSize: .number,
        PreferenceKey.richSystemFontsOnly: .flag,
        PreferenceKey.newNoteFormat: .text,
        PreferenceKey.newNotesAreRich: .flag,
        // Chosen in the View menu.
        PreferenceKey.showsLineNumbers: .flag,
        PreferenceKey.wrapsLines: .flag,
        PreferenceKey.showsFormatBar: .flag,
        PreferenceKey.markdownPanes: .text,
        NoteStore.sortDefaultsKey: .text,
    ]

    static func export(to folder: URL) async {
        if SettingsFile.exists(in: folder) {
            let old = try? await SettingsFile.read(in: folder)
            let alert = NSAlert()
            alert.messageText = "Replace the exported settings?"
            alert.informativeText = old.map { "The notes folder has settings exported \(origin(of: $0))." }
                ?? "The notes folder has a settings file that cannot be read."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let defaults = UserDefaults.standard
        var settings: [String: SettingsFile.Value] = [:]
        for (key, kind) in keys where defaults.object(forKey: key) != nil {
            settings[key] = switch kind {
            case .flag: .flag(defaults.bool(forKey: key))
            case .number, .whole: .number(defaults.double(forKey: key))
            case .text: defaults.string(forKey: key).map { .text($0) }
            }
        }
        let file = SettingsFile(
            exported: .now,
            computer: Host.current().localizedName ?? "a Mac",
            settings: settings,
            filters: FilterSettings.filters,
            swatches: ColorSwatches.read()
        )
        do {
            try file.write(in: folder)
        } catch {
            report("The settings could not be exported.", error.localizedDescription)
        }
    }

    static func `import`(from folder: URL, store: NoteStore) async {
        let file: SettingsFile
        do {
            guard let read = try await SettingsFile.read(in: folder) else {
                return report("There are no settings to import.", "Nothing has been exported to the notes folder.")
            }
            file = read
        } catch {
            return report("The settings could not be imported.", error.localizedDescription)
        }

        let alert = NSAlert()
        alert.messageText = "Import the settings exported \(origin(of: file))?"
        alert.informativeText = "They replace the settings on this Mac."
        // Filters are commands, so they are shown before they are taken.
        let changesFilters = file.filters.map(described) != FilterSettings.filters.map(described)
        if changesFilters {
            let missing = (try? await FilterRunner.missingPrograms(
                in: file.filters.map(\.command),
                path: FilterSettings.shellPath.value
            )) ?? []
            alert.informativeText += " These filters would replace yours; check the commands before you accept them."
            if !missing.isEmpty {
                alert.informativeText += " Some use programs that were not found here."
            }
            alert.accessoryView = list(of: file.filters, missing: missing)
            alert.addButton(withTitle: "Import All")
            alert.addButton(withTitle: "Keep My Filters")
        } else {
            alert.addButton(withTitle: "Import")
        }
        // Other apps share the swatches, so they are only replaced if asked.
        let swatches = file.swatches.flatMap {
            ColorSwatches.isRecognized($0) && $0 != ColorSwatches.read() ? $0 : nil
        }
        if swatches != nil {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Also replace the color picker’s swatches, in all apps"
        }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"

        let answer = alert.runModal()
        let cancel: NSApplication.ModalResponse = changesFilters ? .alertThirdButtonReturn : .alertSecondButtonReturn
        guard answer != cancel else { return }
        apply(file.settings, store: store)
        if changesFilters, answer == .alertFirstButtonReturn {
            FilterSettings.filters = file.filters
            NotificationCenter.default.post(name: .filtersImported, object: nil)
        }
        if let swatches, alert.suppressionButton?.state == .on {
            do {
                try ColorSwatches.write(swatches)
                report("Reopen Snotes to see the swatches.", "Other apps that are open also need to be reopened.")
            } catch {
                report("The swatches could not be replaced.", error.localizedDescription)
            }
        }
    }

    /// A filter without its id.
    private static func described(_ filter: Filter) -> [String] {
        [filter.name, filter.command, filter.inPreview == true ? "preview" : ""]
    }

    static func origin(of file: SettingsFile) -> String {
        "from “\(file.computer)” on \(file.exported.formatted(date: .abbreviated, time: .shortened))"
    }

    /// A setting the file does not have goes back to its default, as it was
    /// when exported.
    private static func apply(_ settings: [String: SettingsFile.Value], store: NoteStore) {
        let defaults = UserDefaults.standard
        for (key, kind) in keys {
            switch (kind, settings[key]) {
            case (.flag, .flag(let flag)): defaults.set(flag, forKey: key)
            case (.number, .number(let number)): defaults.set(number, forKey: key)
            case (.whole, .number(let number)) where Int(exactly: number) != nil:
                defaults.set(Int(number), forKey: key)
            case (.text, .text(let text)): defaults.set(text, forKey: key)
            default: defaults.removeObject(forKey: key)
            }
        }
        // These two are not watched for changes.
        store.sort = defaults.string(forKey: NoteStore.sortDefaultsKey).flatMap(NoteSort.init) ?? .title
        AppTheme.saved.apply()
    }

    /// Every command in full, scrolling if there are many.
    private static func list(of filters: [Filter], missing: Set<String>) -> NSView {
        let text = NSMutableAttributedString()
        func add(_ string: String, _ font: NSFont, _ color: NSColor = .textColor) {
            text.append(NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color]))
        }
        let size = NSFont.smallSystemFontSize
        for filter in filters {
            add("\(filter.name)\n", .boldSystemFont(ofSize: size))
            add("\(filter.command)\n", .monospacedSystemFont(ofSize: size, weight: .regular))
            if filter.inPreview == true {
                add("Runs in the Markdown preview\n", .systemFont(ofSize: size), .systemOrange)
            }
            let absent = FilterRunner.programs(in: filter.command).filter(missing.contains)
            if !absent.isEmpty {
                add("Not found: \(absent.joined(separator: ", "))\n", .systemFont(ofSize: size), .systemRed)
            }
            add("\n", .systemFont(ofSize: size / 2))
        }
        if filters.isEmpty { add("No filters.", .systemFont(ofSize: size)) }

        let scrollView = NSTextView.scrollableTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 360, height: 180)
        scrollView.borderType = .lineBorder
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.textContainerInset = NSSize(width: 4, height: 6)
            textView.textStorage?.setAttributedString(text)
        }
        return scrollView
    }

    private static func report(_ message: String, _ details: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = details
        alert.runModal()
    }
}
