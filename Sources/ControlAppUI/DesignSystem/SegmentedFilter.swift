import SwiftUI
import ControlAppKit

/// One option of a `SegmentedFilter`; `tint` draws a colour dot before the title.
struct SegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let tint: Color?
    var id: Value { value }

    init(_ value: Value, _ title: String, tint: Color?) {
        self.value = value
        self.title = title
        self.tint = tint
    }
}

/// Pill-shaped segmented control on the panel colour; the selected segment is raised (border colour) and bold.
/// Each segment is a button with the selected trait, so keyboard and VoiceOver work like any button.
struct SegmentedFilter<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [SegmentOption<Value>]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    HStack(spacing: 6) {
                        if let tint = option.tint {
                            Circle().fill(tint).frame(width: 8, height: 8)
                        }
                        Text(option.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.ca(selected ? .text : .secondaryText))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.ca(.border) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.ca(.panel)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.ca(.border), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
