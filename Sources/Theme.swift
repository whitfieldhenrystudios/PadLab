import SwiftUI

/// Dark look with green highlights, in the style of the classic Synapse app.
enum Theme {
    static let bg = Color(hex: 0x0A0A0A)          // window
    static let bar = Color(hex: 0x111111)         // top and bottom bars
    static let panel = Color(hex: 0x151515)       // side panel, device plate
    static let raised = Color(hex: 0x1E1E1E)      // keycaps, fields
    static let line = Color(hex: 0x2C2C2C)        // hairlines
    static let green = Color(hex: 0x44D62C)       // highlight
    static let text = Color(hex: 0xE8E8E8)
    static let dim = Color(hex: 0x8C8C8C)
    static let warn = Color(hex: 0xF5A623)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

/// Uppercase, letter-spaced label used for tabs and section headings.
struct CapsLabel: View {
    let text: String
    var size: CGFloat = 13
    var color: Color = Theme.dim

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .semibold))
            .kerning(1.6)
            .foregroundStyle(color)
    }
}

/// A tab with a green underline when selected.
struct UnderlineTab: View {
    let title: String
    let selected: Bool
    var size: CGFloat = 13
    var dot: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    if let dot = dot { Circle().fill(dot).frame(width: 7, height: 7) }
                    CapsLabel(text: title, size: size, color: selected ? Theme.text : Theme.dim)
                }
                Rectangle().fill(selected ? Theme.green : Color.clear).frame(height: 2)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Dark rounded panel.
struct Panel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t = title { CapsLabel(text: t, size: 11) }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line, lineWidth: 1))
    }
}

/// Green outlined button (used for "Record", "Apply" and similar).
struct GreenButtonStyle: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .kerning(1.0)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(filled ? Color.black : Theme.green)
            .background(RoundedRectangle(cornerRadius: 6).fill(filled ? Theme.green : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.green, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
