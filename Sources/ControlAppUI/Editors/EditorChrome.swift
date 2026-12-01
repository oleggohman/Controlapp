import SwiftUI
import ControlAppKit

/// Header of the editor sheets: 40 pt icon tile on accent-soft, bold title, "New …" / "Edit …" subtitle and an
/// optional trailing view (the rule editor's live match badge).
struct EditorHeader<Icon: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    let icon: Icon
    let trailing: Trailing

    init(title: String, subtitle: String, @ViewBuilder icon: () -> Icon, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: CAEditorSpec.columnSpacing) {
            icon
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: CAShapeSpec.panelRadius, style: .continuous)
                    .fill(Color.ca(.accentSoft)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Spacer(minLength: CASpacing.xs.value)
            trailing
        }
        .padding(.horizontal, CASpacing.m.value)
        .padding(.top, CAEditorSpec.headerTopPadding)
        .padding(.bottom, CASpacing.s.value)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension EditorHeader where Trailing == EmptyView {
    init(title: String, subtitle: String, @ViewBuilder icon: () -> Icon) {
        self.init(title: title, subtitle: subtitle, icon: icon) { EmptyView() }
    }
}

/// Button row of the editor sheets: Delete (saved items only) and optional extra buttons on the left,
/// Cancel (Escape) and the save button (Return) on the right.
struct EditorFooter<Extra: View>: View {
    /// Title of the destructive delete button; nil hides it (new items).
    let deleteTitle: String?
    let saveTitle: String
    let saveDisabled: Bool
    let onDelete: () -> Void
    let onCancel: () -> Void
    let onSave: () -> Void
    let extra: Extra

    init(deleteTitle: String?, saveTitle: String, saveDisabled: Bool = false,
         onDelete: @escaping () -> Void = {}, onCancel: @escaping () -> Void, onSave: @escaping () -> Void,
         @ViewBuilder extra: () -> Extra) {
        self.deleteTitle = deleteTitle
        self.saveTitle = saveTitle
        self.saveDisabled = saveDisabled
        self.onDelete = onDelete
        self.onCancel = onCancel
        self.onSave = onSave
        self.extra = extra()
    }

    var body: some View {
        HStack(spacing: CAEditorSpec.footerSpacing) {
            if let deleteTitle {
                Button(deleteTitle, action: onDelete)
                    .buttonStyle(.ca(.secondary, size: .small, destructive: true))
            }
            extra
            Spacer()
            Button("Cancel", action: onCancel)
                .buttonStyle(.ca(.secondary, size: .small))
                .keyboardShortcut(.cancelAction)
            Button(saveTitle, action: onSave)
                .buttonStyle(.ca(.primary, size: .small))
                .keyboardShortcut(.defaultAction)
                .disabled(saveDisabled)
        }
        .padding(.horizontal, CASpacing.m.value)
        .padding(.vertical, CAEditorSpec.footerVerticalPadding)
    }
}

extension EditorFooter where Extra == EmptyView {
    init(deleteTitle: String?, saveTitle: String, saveDisabled: Bool = false,
         onDelete: @escaping () -> Void = {}, onCancel: @escaping () -> Void, onSave: @escaping () -> Void) {
        self.init(deleteTitle: deleteTitle, saveTitle: saveTitle, saveDisabled: saveDisabled,
                  onDelete: onDelete, onCancel: onCancel, onSave: onSave) { EmptyView() }
    }
}

/// Frame of the editor sheets: header, separator, the content (padded; scrolling up to
/// `CAEditorSpec.maxContentHeight` unless `scrolls` is false), an optional part below it (banners),
/// separator and footer, on the sunken background.
struct EditorSheet<Header: View, Content: View, Below: View, Footer: View>: View {
    var width = CAEditorSpec.width
    var scrolls = true
    let header: Header
    let content: Content
    let below: Below
    let footer: Footer

    init(width: Double = CAEditorSpec.width, scrolls: Bool = true,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content,
         @ViewBuilder below: () -> Below, @ViewBuilder footer: () -> Footer) {
        self.width = width
        self.scrolls = scrolls
        self.header = header()
        self.content = content()
        self.below = below()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            if scrolls {
                ScrollView {
                    paddedContent
                }
                .frame(maxHeight: CAEditorSpec.maxContentHeight)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                paddedContent
            }
            below
            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            footer
        }
        .frame(width: width)
        .background(Color.ca(.panelSunken))
    }

    private var paddedContent: some View {
        content
            .padding(.horizontal, CASpacing.m.value)
            .padding(.vertical, CAEditorSpec.contentVerticalPadding)
    }
}

extension EditorSheet where Below == EmptyView {
    init(width: Double = CAEditorSpec.width, scrolls: Bool = true,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(width: width, scrolls: scrolls, header: header, content: content, below: { EmptyView() },
                  footer: footer)
    }
}

/// Uppercase caption over an editor control (and anything under it, such as a validation message).
struct LabeledField<Content: View>: View {
    let label: String
    let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CAEditorSpec.fieldLabelSpacing) {
            FieldLabel(label)
            content
        }
    }
}

/// The optional description of a rule or action; while empty, `placeholder` shows the summary used instead.
struct EditorDescriptionField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            CATextField("Description (optional)", text: $text)
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
        }
    }
}
