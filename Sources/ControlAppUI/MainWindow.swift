import SwiftUI
import ControlAppKit

/// Main window: the 76 pt icon rail on the left, the selected pane on the window background. The
/// contexts model is shared through the environment so every pane header can show the active contexts.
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
        versionText: String = AppVersion.currentCompact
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
            IconRail(selection: $selection, versionText: versionText)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.ca(.windowBackground))
        .environment(contextsModel)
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
            RulesPane(model: rulesModel, outline: contextsModel) { selection = .contexts }
        case .actions:
            ActionsPane(model: actionsModel)
        case .evidenceSources:
            EvidenceSourcesPane(model: sourcesModel)
        case .advanced:
            AdvancedPane(model: advancedModel)
        }
    }
}
