import AppKit
import SwiftUI

// Small building blocks shared by every section. Plain look: the system accent color,
// the system text styles, no gradients.

let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    return formatter
}()

func ago(_ date: Date) -> String {
    if date == .distantPast { return "" }
    if Date().timeIntervalSince(date) < 60 { return "just now" }
    return relativeFormatter.localizedString(for: date, relativeTo: Date())
}

/// How long something has run: "4m", "2h", "3d".
func duration(since date: Date) -> String {
    let seconds = max(Date().timeIntervalSince(date), 0)
    if seconds < 60 { return "under a minute" }
    if seconds < 3600 { return "\(Int(seconds / 60))m" }
    if seconds < 86400 { return "\(Int(seconds / 3600))h" }
    return "\(Int(seconds / 86400))d"
}

/// "/Users/you/Code/site" becomes "~/Code/site".
func tildePath(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
}

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.06)))
    }
}

struct GroupTitle: View {
    let title: String
    var detail: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
        }
    }
}

/// Lays its views out in a row and wraps onto the next line when the row is full, so a
/// long app or command name never pushes the rest of the window out of view.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                let fitted = CGSize(width: min(size.width, bounds.width), height: size.height)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - fitted.height) / 2), proposal: ProposedViewSize(fitted))
                x += fitted.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let item = min(size.width, width)
            if !row.items.isEmpty && row.width + spacing + item > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + item
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

struct ActionButton: View {
    let title: String
    let symbol: String
    var prominent = false
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundColor(prominent ? .white : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(prominent ? Color.accentColor.opacity(hovering ? 0.85 : 1) : Color.primary.opacity(hovering ? 0.12 : 0.07))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help.isEmpty ? title : help)
    }
}

/// A small round button used at the end of list rows.
struct IconButton: View {
    let symbol: String
    let help: String
    var tint: Color = .primary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering ? 0.12 : 0.0)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(.medium))
                .foregroundColor(selected ? .white : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(hovering ? 0.12 : 0.06)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

struct Badge: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// A labelled red Stop button for the end of a row, so it never reads as a mere red square.
struct StopButton: View {
    var help = "Stop it"
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label("Stop", systemImage: "stop.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundColor(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.red.opacity(hovering ? 0.18 : 0.1)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// A list row that highlights under the pointer. With a `hint`, the row shows it at its end
/// while hovered or selected, such as "Run", so a clickable row says what a click does.
struct HoverRow<Content: View>: View {
    var selected = false
    var hint: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            content
            if let hint = hint {
                Label(hint, systemImage: "play.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.accentColor)
                    .opacity(hovering || selected ? 1 : 0)
            }
        }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovering ? 0.06 : 0))
            )
            .contentShape(Rectangle())
            .onTapGesture { action?() }
            .onHover { hovering = $0 }
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var button: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30, weight: .medium)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            if let button = button, let action = action {
                ActionButton(title: button, symbol: "plus", action: action).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

/// A square icon with a symbol, used for projects and commands.
struct SymbolTile: View {
    let symbol: String
    var tint: Color = .accentColor
    var size: CGFloat = 28
    var active = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(tint.opacity(0.14))
            Image(systemName: symbol).font(.system(size: size * 0.48, weight: .semibold)).foregroundColor(tint)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if active {
                Circle().fill(Color.green).frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    .offset(x: 3, y: -3)
            }
        }
    }
}

let sourceSymbols: [String: String] = [
    "npm": "shippingbox", "pnpm": "shippingbox", "yarn": "shippingbox", "bun": "shippingbox",
    "make": "hammer.fill", "just": "hammer", "script": "scroll.fill", "procfile": "list.bullet.rectangle",
    "compose": "square.stack.3d.up.fill"
]

/// Records the open-MacBolt shortcut: a combination such as ⌥Space, or one key pressed
/// twice, such as = =. Esc cancels. The current shortcut is paused while recording.
struct ShortcutRecorder: View {
    let value: String
    let onPause: (Bool) -> Void
    let onChange: (String) -> Void
    @State private var recording = false
    @State private var monitor: Any?
    @State private var firstTap: (character: String, time: Date)?
    @State private var message = ""

    var body: some View {
        HStack(spacing: 10) {
            Button(action: { recording ? stop() : start() }) {
                Text(recording ? "Type the shortcut…" : hotkeyDisplay(value))
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .frame(minWidth: 150)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 10)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(recording ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(recording ? Color.accentColor : Color.clear, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .help("Click, then press a combination such as ⌥Space, or the same key twice")
            if recording {
                Text(message.isEmpty ? "A combination with ⌘, ⌥ or ⌃, or one key twice. Esc cancels." : message)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        message = ""
        firstTap = nil
        onPause(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { onPause(false) }
        recording = false
    }

    private func handle(_ event: NSEvent) {
        if event.keyCode == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            stop()
            return
        }
        var modifiers: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.command) { modifiers |= HotkeyModifier.command }
        if flags.contains(.shift) { modifiers |= HotkeyModifier.shift }
        if flags.contains(.option) { modifiers |= HotkeyModifier.option }
        if flags.contains(.control) { modifiers |= HotkeyModifier.control }
        let strong = flags.intersection([.command, .option, .control]).isEmpty == false
        if strong || (event.specialKey != nil && modifiers != 0) {
            if let text = hotkeyString(keyCode: UInt32(event.keyCode), modifiers: modifiers) {
                finish(text)
            } else {
                message = "That key cannot be used. Try a letter, a number or Space."
            }
            return
        }
        // No modifier: the same key twice makes a double tap.
        guard let character = event.charactersIgnoringModifiers, character.count == 1,
              let first = character.first, !first.isWhitespace, event.specialKey == nil else {
            message = "Add ⌘, ⌥ or ⌃, or press one character key twice."
            return
        }
        if let tap = firstTap, tap.character == character, Date().timeIntervalSince(tap.time) < 0.6 {
            finish(character + character)
        } else {
            firstTap = (character, Date())
            message = "Press " + character + " again for a double tap, or add a modifier."
        }
    }

    private func finish(_ text: String) {
        stop()
        onChange(text)
    }
}
