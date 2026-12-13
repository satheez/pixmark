import AppKit
import ServiceManagement

/// The app's name and version, read from Info.plist so that renaming needs one edit.
enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Pixmark"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Toast.show("Login item: \(error.localizedDescription)", duration: 4)
        }
    }
}

/// A switch that calls a closure.
final class ActionSwitch: NSSwitch {
    private var handler: ((Bool) -> Void)?

    static func make(_ on: Bool, _ handler: @escaping (Bool) -> Void) -> ActionSwitch {
        let control = ActionSwitch(frame: .zero)
        control.controlSize = .small
        control.state = on ? .on : .off
        control.handler = handler
        control.target = control
        control.action = #selector(fire)
        return control
    }

    @objc private func fire() { handler?(state == .on) }
}

/// A pop-up menu that calls a closure with the chosen index.
final class ActionPopUp: NSPopUpButton {
    private var handler: ((Int) -> Void)?

    static func make(_ titles: [String], selected: Int, _ handler: @escaping (Int) -> Void) -> ActionPopUp {
        let control = ActionPopUp(frame: .zero, pullsDown: false)
        control.addItems(withTitles: titles)
        control.selectItem(at: selected)
        control.handler = handler
        control.target = control
        control.action = #selector(fire)
        return control
    }

    @objc private func fire() { handler?(indexOfSelectedItem) }
}

/// The rounded background behind a group of related rows.
private final class CardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}

/// Building blocks for the settings and welcome windows.
enum Form {
    static let width: CGFloat = 580

    static func caption(_ text: String, width: CGFloat = 500) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        return label
    }

    /// Title (with optional explanation) on the left, controls on the right.
    static func row(_ title: String, detail: String? = nil, live: NSTextField? = nil, controls: [NSView] = []) -> NSView {
        let text = NSStackView()
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.addArrangedSubview(NSTextField(labelWithString: title))
        if let detail = detail { text.addArrangedSubview(caption(detail, width: 300)) }
        if let live = live { text.addArrangedSubview(live) }

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        text.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(text)
        let compact = row.heightAnchor.constraint(equalToConstant: 40)
        compact.priority = .defaultLow
        NSLayoutConstraint.activate([
            compact,
            text.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            text.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 8),
            text.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -8),
            text.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -14)
        ])

        if !controls.isEmpty {
            let trailing = NSStackView(views: controls)
            trailing.spacing = 8
            trailing.setHuggingPriority(.required, for: .horizontal)
            trailing.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(trailing)
            NSLayoutConstraint.activate([
                trailing.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                trailing.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                trailing.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 6),
                trailing.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -6),
                trailing.leadingAnchor.constraint(greaterThanOrEqualTo: text.trailingAnchor, constant: 12)
            ])
        }
        return row
    }

    /// A heading, a card with one row per setting, and an optional footnote.
    static func section(_ title: String, _ rows: [NSView], note: String? = nil) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 13)

        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .centerX
        list.spacing = 0
        list.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let line = NSBox()
                line.boxType = .separator
                list.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: list.widthAnchor, constant: -28).isActive = true
            }
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }

        let card = CardView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(list)
        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: card.topAnchor),
            list.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: card.trailingAnchor)
        ])

        let section = NSStackView(views: [heading, card])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 6
        card.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        if let note = note { section.addArrangedSubview(caption(note)) }
        return section
    }

    /// Sections stacked down a window, all the same width.
    static func pane(_ sections: [NSView]) -> NSStackView {
        let stack = NSStackView(views: sections)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: width - 40).isActive = true
        for section in sections {
            section.translatesAutoresizingMaskIntoConstraints = false
            section.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }
}
