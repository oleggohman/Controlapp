import SwiftUI
import ControlAppKit

/// Adaptive grid of the rule and action cards (300 pt minimum column width); keyboard focus on a card selects it.
struct CardGrid<Content: View>: View {
    /// The focused card's ID; a new value is passed to `onFocus`.
    let focused: UUID?
    let onFocus: (UUID) -> Void
    let content: Content

    init(focused: UUID?, onFocus: @escaping (UUID) -> Void, @ViewBuilder content: () -> Content) {
        self.focused = focused
        self.onFocus = onFocus
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: CASpacing.s.value, alignment: .top)],
                  alignment: .leading, spacing: CASpacing.s.value) {
            content
        }
        .onChange(of: focused) { _, id in
            if let id { onFocus(id) }
        }
    }
}

/// 32 pt type tile at the leading edge of a card header: the symbol on a tinted tile, or secondary text on the
/// separator colour when `tint` is nil (not matching, disabled).
struct CardIconTile: View {
    let systemImage: String
    let tint: Color?

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint ?? Color.ca(.secondaryText))
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: CAShapeSpec.iconTileRadius, style: .continuous)
                .fill(tint.map { $0.opacity(0.18) } ?? Color.ca(.separator)))
            .accessibilityHidden(true)
    }
}

/// Header row of a rule or action card: type tile, title over subtitle filling the width, then trailing badges.
struct CardHeader<Title: View, Subtitle: View, Trailing: View>: View {
    let systemImage: String
    /// Tile tint; nil draws the neutral tile.
    let tint: Color?
    let title: Title
    let subtitle: Subtitle
    let trailing: Trailing

    init(systemImage: String, tint: Color?, @ViewBuilder title: () -> Title, @ViewBuilder subtitle: () -> Subtitle,
         @ViewBuilder trailing: () -> Trailing) {
        self.systemImage = systemImage
        self.tint = tint
        self.title = title()
        self.subtitle = subtitle()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            CardIconTile(systemImage: systemImage, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
                title
                subtitle
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }
}

/// Card title: 14 pt semibold, secondary text while the item is disabled.
struct CardTitle: View {
    let text: String
    let enabled: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.ca(enabled ? .text : .secondaryText))
            .lineLimit(1)
    }
}

extension View {
    /// Mouse and keyboard handling of a selectable card or row: click selects, double-click or Return edits,
    /// Delete removes. The view takes keyboard focus as `id`; the system focus ring is off, so the caller must draw
    /// its own focus indication (`cardChrome`'s 2 pt accent outline).
    func cardInteractions<ID: Hashable>(
        id: ID,
        focus: FocusState<ID?>.Binding,
        onSelect: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onRemove: @escaping () -> Void
    ) -> some View {
        onTapGesture(count: 2) { onEdit() }
            .simultaneousGesture(TapGesture().onEnded { onSelect() })
            .focusable()
            .focused(focus, equals: id)
            .focusEffectDisabled()
            .onKeyPress(.return) { onEdit(); return .handled }
            .onKeyPress(.delete) { onRemove(); return .handled }
    }
}

extension View {
    /// Panel fill and 1 pt border on a continuous rounded rectangle (fields, filters, tiles, editor panels);
    /// `highlighted` switches both to accent-soft (the active context's ring card or tile).
    func caPanelChrome(radius: Double, highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(Color.ca(highlighted ? .accentSoft : .panel)))
            .overlay(shape.strokeBorder(Color.ca(highlighted ? .accentSoftBorder : .border), lineWidth: 1))
    }

    /// Card look shared by the rule and action cards: panel fill (panelSunken and a dashed border when
    /// disabled), 1 pt accent outline when selected, 2 pt when focused.
    func cardChrome(enabled: Bool, isSelected: Bool, isFocused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: CAShapeSpec.cardRadius, style: .continuous)
        return padding(.horizontal, 15)
            .padding(.vertical, 13)
            .background(shape.fill(Color.ca(enabled ? .panel : .panelSunken)))
            .overlay(
                shape.strokeBorder(
                    isFocused || isSelected ? Color.ca(.accent) : Color.ca(.border),
                    style: StrokeStyle(lineWidth: isFocused ? 2 : 1,
                                       dash: enabled || isSelected || isFocused ? [] : CAShapeSpec.dash)
                )
            )
            .contentShape(shape)
    }
}
