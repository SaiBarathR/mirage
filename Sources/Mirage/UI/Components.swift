import MirageCore
import SwiftUI

/// A small drawing of a display with the config's shape, filled when connected.
struct DisplayGlyph: View {
    let resolution: Resolution
    let isConnected: Bool
    var size: CGFloat = 28

    var body: some View {
        let aspect = max(0.4, min(3.6, resolution.aspectRatio))
        let box = CGSize(width: size, height: size * 0.78)
        let fitted = aspect >= box.width / box.height
            ? CGSize(width: box.width, height: box.width / aspect)
            : CGSize(width: box.height * aspect, height: box.height)
        let corner = max(2, size * 0.09)
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(isConnected ? Color.mirageAccent : Color.clear)
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(isConnected ? Color.mirageAccent : Color.secondary.opacity(0.7),
                              style: StrokeStyle(lineWidth: max(1.2, size * 0.05), dash: isConnected ? [] : [size * 0.1, size * 0.07]))
        }
        .frame(width: fitted.width, height: fitted.height)
        .frame(width: box.width, height: box.height)
        .accessibilityHidden(true)
    }
}

/// "● Connected" style status line.
struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
}

/// Lays children out left to right, wrapping onto new rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var rowSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews: subviews, width: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let usedWidth = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? usedWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews: subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + rowSpacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.indices.append(index)
            current.height = max(current.height, size.height)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// A capsule that toggles, for picking several refresh rates.
struct ChipToggle: View {
    let title: String
    @Binding var isOn: Bool
    var isDisabled = false

    // A Button with its own style: keyboard-focusable, and unlike the plain
    // style it gets no bezel caps inside a grouped Form.
    var body: some View {
        Button {
            if !isDisabled { isOn.toggle() }
        } label: {
            Text(title)
                .font(.callout.monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minWidth: 54)
        }
        .buttonStyle(ChipButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(isDisabled ? "Default rate, always offered" : (isOn ? "Offered" : "Not offered"))
    }
}

private struct ChipButtonStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .foregroundStyle(isOn ? Color.mirageAccentText : Color.primary)
            .background(shape.fill(isOn ? Color.mirageAccentWash : Color.secondary.opacity(0.08)))
            .overlay(shape.strokeBorder(isOn ? Color.mirageAccent : Color.secondary.opacity(0.25), lineWidth: 1))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// An integer field that only commits a value when editing ends.
struct NumberField: View {
    let title: String
    @Binding var value: Int
    var width: CGFloat = 72

    var body: some View {
        TextField(title, value: $value, format: .number.grouping(.never))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
            .accessibilityLabel(title)
    }
}

/// An integer field that starts empty, with a placeholder.
struct OptionalNumberField: View {
    let title: String
    @Binding var value: Int?
    var width: CGFloat = 72

    var body: some View {
        TextField(title, value: $value, format: .number.grouping(.never), prompt: Text(title))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
            .accessibilityLabel(title)
    }
}

struct DecimalField: View {
    let title: String
    @Binding var value: Double
    var width: CGFloat = 72
    var fractionDigits = 1

    var body: some View {
        TextField(title, value: $value, format: .number.precision(.fractionLength(0...fractionDigits)).grouping(.never))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
            .accessibilityLabel(title)
    }
}

/// A 32-bit value edited as hexadecimal.
struct HexField: View {
    let title: String
    @Binding var value: UInt32
    var digits = 8
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text)
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .font(.body.monospaced())
            .frame(width: 112)
            .focused($focused)
            .onAppear { text = Self.format(value, digits: digits) }
            .onChange(of: value) { _, newValue in
                if !focused { text = Self.format(newValue, digits: digits) }
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onSubmit(commit)
            .accessibilityLabel(title)
    }

    private func commit() {
        let cleaned = text.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "0x", with: "")
        if let parsed = UInt32(cleaned, radix: 16) {
            value = parsed
        }
        text = Self.format(value, digits: digits)
    }

    static func format(_ value: UInt32, digits: Int) -> String {
        "0x" + String(format: "%0\(digits)X", value)
    }
}

/// Inline message under a field.
struct IssueText: View {
    let issue: ConfigIssue

    var body: some View {
        Label {
            Text(issue.message).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: issue.severity == .error ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
        }
        .font(.callout)
        .foregroundStyle(issue.severity == .error ? Color.red : Color.mirageAccentText)
    }
}

/// Secondary explanatory text inside a form row.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
