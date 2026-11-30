import SwiftUI
import ControlAppKit

/// Main window: dark-blue sidebar on the left, the selected pane on a pale-blue panel with large radius.
public struct MainWindow: View {
    public static let minimumSize = CGSize(width: 900, height: 620)

    private let coordinator: ControlAppCoordinator
    private let versionText: String
    @State private var selection: MainPane
    @State private var generalModel: GeneralSettingsModel
    private let updatesModel: UpdatesSettingsModel
    @State private var contextsModel: ContextOutlineModel
    @State private var rulesModel: RuleEditorModel
    @State private var actionsModel: ActionEditorModel
    @State private var sourcesModel: EvidenceSourcesModel
    @State private var advancedModel: AdvancedSettingsModel

    public init(
        coordinator: ControlAppCoordinator,
        loginItems: any LoginItemService,
        updates: UpdatesSettingsModel,
        selection: MainPane = .general,
        versionText: String = AppVersion.current
    ) {
        self.coordinator = coordinator
        self.versionText = versionText
        updatesModel = updates
        _selection = State(initialValue: selection)
        _generalModel = State(initialValue: GeneralSettingsModel(coordinator: coordinator, loginItems: loginItems))
        _contextsModel = State(initialValue: ContextOutlineModel(coordinator: coordinator))
        _rulesModel = State(initialValue: RuleEditorModel(coordinator: coordinator))
        _actionsModel = State(initialValue: ActionEditorModel(coordinator: coordinator))
        _sourcesModel = State(initialValue: EvidenceSourcesModel(coordinator: coordinator))
        _advancedModel = State(initialValue: AdvancedSettingsModel(coordinator: coordinator))
    }

    public var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $selection, coordinator: coordinator, versionText: versionText)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.caSecondarySurface)
                .clipShape(RoundedRectangle(cornerRadius: CARadius.xl.value, style: .continuous))
                .padding([.top, .bottom, .trailing], CASpacing.xs.value)
        }
        .background(Color.caBrandSurface)
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }

    @ViewBuilder
    private var content: some View {
        switch selection {
        case .general:
            GeneralPane(model: generalModel, updates: updatesModel)
        case .contexts:
            ContextsPane(model: contextsModel)
        case .rules:
            RulesPane(model: rulesModel)
        case .actions:
            ActionsPane(model: actionsModel)
        case .evidenceSources:
            EvidenceSourcesPane(model: sourcesModel)
        case .advanced:
            AdvancedPane(model: advancedModel)
        }
    }
}
