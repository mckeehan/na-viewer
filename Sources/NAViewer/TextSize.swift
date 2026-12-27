import SwiftUI

/// The size the user chose for the text of actions. Everything else in the window keeps its proportion to it.
enum TextSize {
    static let setting = "fontSize"
    static let usual = 14.0
    static let range = 9.0...28.0

    static func scale(_ size: Double) -> Double { size / usual }
    /// How much wider the panels get. Less than their text, to leave room for the list.
    static func panels(_ scale: Double) -> Double { 1 + max(0, scale - 1) / 2 }

    /// The sizes macOS gives these styles, which it doesn't change by itself.
    fileprivate static func points(_ style: Font.TextStyle) -> Double {
        switch style {
        case .title2: 17
        case .title3: 15
        case .callout: 12
        case .caption: 10
        default: 13
        }
    }
}

extension EnvironmentValues {
    /// The chosen size as a multiple of the usual one. Stays 1 outside the main window.
    @Entry var textScale = 1.0
}

private struct ScaledFont: ViewModifier {
    let size: Double
    let weight: Font.Weight
    let design: Font.Design
    /// Leaves the font to macOS at the usual size, for controls and list headings, which have their own.
    let isNative: Bool
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.font(isNative && scale == 1 ? nil : .system(size: size * scale, weight: weight, design: design))
    }
}

private struct PanelWidth: ViewModifier {
    let width: Double
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View { content.frame(width: width * TextSize.panels(scale)) }
}

extension View {
    /// A side panel's width, given as it is at the usual text size.
    func panelWidth(_ width: Double) -> some View { modifier(PanelWidth(width: width)) }

    func textFont(_ style: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design = .default) -> some View {
        textFont(size: TextSize.points(style), weight: weight ?? (style == .headline ? .bold : .regular), design: design)
    }

    /// `size` is what it is at the usual text size.
    func textFont(size: Double, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design, isNative: false))
    }

    func nativeFont(size: Double, weight: Font.Weight = .regular) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: .default, isNative: true))
    }

    /// A small button or checkbox whose text follows the chosen size.
    func smallControl() -> some View { controlSize(.small).nativeFont(size: 11) }

    /// Sizes all the text inside for the main window.
    func textScaled(_ scale: Double) -> some View { nativeFont(size: 13).environment(\.textScale, scale) }
}

/// A drop-down whose text follows the chosen size. macOS draws its own in one size only, so that is used just for the usual one.
struct ScaledPicker<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    /// The words for what is chosen.
    let current: String
    /// Whether it takes all the width there is.
    var fills = true
    @ViewBuilder let options: Options
    @Environment(\.textScale) private var scale
    @Environment(\.theme) private var theme

    var body: some View {
        if scale == 1 {
            Picker(title, selection: $selection) { options }.labelsHidden().fixedSize(horizontal: !fills, vertical: false)
        } else {
            Menu {
                Picker(title, selection: $selection) { options }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6 * scale) {
                    Text(current).lineLimit(1).truncationMode(.middle)
                    if fills { Spacer(minLength: 0) }
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(theme.tint)
                }
                .textFont(.body)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(theme.background, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize(horizontal: !fills, vertical: false)
            .accessibilityLabel(title).accessibilityValue(current)
        }
    }
}

/// Leaves room for the icon, which macOS only does for its own size.
private struct ScaledLabel: LabelStyle {
    let scale: Double

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6 * scale) {
            configuration.icon.frame(width: 20 * scale)
            configuration.title
        }
    }
}

private struct ListRowFont: ViewModifier {
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        if scale == 1 { content } else { content.labelStyle(ScaledLabel(scale: scale)).font(.system(size: 14 * scale)) }
    }
}

extension View {
    /// The text of a row in a side list, which doesn't take its font from the window.
    func listRowFont() -> some View { modifier(ListRowFont()) }
}
