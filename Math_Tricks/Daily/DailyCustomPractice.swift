import UIKit

/// Daily selection is independent of the custom training checkboxes and scoped to its owner.
@MainActor enum DailyCustomPractice {
    private static var prefix: String { "daily.custom." + TrainingStore.shared.owner + "." }
    static var selected: Bool {
        get { UserDefaults.standard.bool(forKey: prefix + "selected") }
        set { UserDefaults.standard.set(newValue, forKey: prefix + "selected") }
    }
    static var exampleIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: prefix + "examples") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: prefix + "examples") }
    }
    static func showEmpty(from source: UIViewController, router: AppRouter, data: AppDataStore) {
        source.present(AppDialogViewController(title: TrainingText.text("ct_custom"), message: TrainingText.text("ct_daily_create_examples"), actions: [
            .init(title: CatalogText.ui("cancel"), handler: {}),
            .init(title: TrainingText.text("ct_go_custom"), handler: {
                UserDefaults.standard.set(1, forKey: "training.tab"); router.show(.tricks)
            })], data: data, contentPadding: 24), animated: false)
    }
    static func examples() throws -> [TrainingExample] {
        try TrainingStore.shared.checkLoaded()
        return TrainingStore.shared.content.examples.filter { exampleIDs.contains($0.persistentID) }
    }
}

/// An explicit themed radio indicator with a 12 pt gap before its caption.
final class DailyPracticeChoice: UIControl {
    private let ring = UIView(), dot = UIView(), badge = UILabel()
    private let caption = AppLabel(.body)
    private var palette = ThemePalette(settings: AppSettings())
    init(title: String, action: @escaping () -> Void) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        caption.text = title; caption.numberOfLines = 0
        badge.text = " PRO "; badge.font = .systemFont(ofSize: 12, weight: .bold)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        ring.translatesAutoresizingMaskIntoConstraints = false; dot.translatesAutoresizingMaskIntoConstraints = false
        ring.layer.cornerRadius = 12; ring.layer.borderWidth = 2; dot.layer.cornerRadius = 5
        ring.addSubview(dot)
        let row = UIStackView(arrangedSubviews: [ring, caption, badge]); row.spacing = 12; row.alignment = .center
        row.isUserInteractionEnabled = false; row.translatesAutoresizingMaskIntoConstraints = false; addSubview(row)
        NSLayoutConstraint.activate([
            ring.widthAnchor.constraint(equalToConstant: 24), ring.heightAnchor.constraint(equalToConstant: 24),
            dot.widthAnchor.constraint(equalToConstant: 10), dot.heightAnchor.constraint(equalToConstant: 10),
            dot.centerXAnchor.constraint(equalTo: ring.centerXAnchor), dot.centerYAnchor.constraint(equalTo: ring.centerYAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 10), row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 52)
        ])
        isAccessibilityElement = true; accessibilityLabel = title
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? palette.text.withAlphaComponent(0.08) : .clear }
    }
    func apply(settings: AppSettings, selected: Bool, locked: Bool = false) {
        palette = ThemePalette(settings: settings)
        caption.apply(settings: settings)
        caption.textColor = locked ? palette.secondary : palette.text
        ring.layer.borderColor = (selected ? palette.accent : palette.secondary).cgColor
        dot.backgroundColor = palette.accent; dot.isHidden = !selected
        layer.cornerRadius = palette.theme.isClassic ? 0 : 12
        badge.isHidden = !locked; badge.backgroundColor = palette.accent
        badge.textColor = ThemeColor.luminance(palette.accent) > 0.5 ? .black : .white
        accessibilityTraits = selected ? [.button, .selected] : .button
        accessibilityValue = locked ? "PRO" : nil
    }
}

final class DailyCustomExamplesViewController: TrainingScreen {
    private var selected = DailyCustomPractice.exampleIDs
    private struct Choice {
        let example: TrainingExample
        let button: TrainingControl
        let check: AndroidCheckBox
        let title: UILabel?
        let formula: TrainingFormulaField
    }
    private var choices: [Choice] = []
    override func buildContent() {
        let column = scrollStack(padding: 24)
        header.setAccessoryView(button(TrainingText.text("ct_save")) { [weak self] in self?.saveSelection() })
        do {
            try TrainingStore.shared.checkLoaded()
            let examples = TrainingStore.shared.content.examples
            if examples.isEmpty { column.addArrangedSubview(label(TrainingText.text("ct_no_examples"))) }
            let look = trainingAppearance
            for example in examples {
                let source = example.definition.formula
                let hasName = !example.name.isEmpty && example.name != source
                let title = hasName ? look.caption(example.name, size: 17, bold: true) : nil
                let formula = look.formulaCaption(source, isTitle: !hasName)
                title?.setContentCompressionResistancePriority(.required, for: .vertical)
                let check = AndroidCheckBox()
                check.isAccessibilityElement = false
                check.widthAnchor.constraint(equalToConstant: 48).isActive = true
                let button = look.button("", bordered: false) { [weak self] in
                    guard let self else { return }
                    if selected.contains(example.persistentID) { selected.remove(example.persistentID) }
                    else { selected.insert(example.persistentID) }
                    styleChoices()
                }
                var views: [UIView] = []
                if let title { views.append(title) }
                views.append(formula)
                let labels = trainingColumn(views, spacing: 4, padding: .init(top: 8, leading: 0, bottom: 8, trailing: 12))
                let row = trainingRow([check, labels], spacing: 8)
                row.isUserInteractionEnabled = false
                pinTrainingContent(row, in: button)
                button.accessibilityLabel = hasName ? example.name : formula.accessibilityLabel
                button.accessibilityValue = hasName ? formula.accessibilityLabel : nil
                choices.append(Choice(example: example, button: button, check: check, title: title, formula: formula))
                column.addArrangedSubview(button)
            }
        } catch { showError(error, reading: true) }
        styleChoices()
    }
    override func applyAppearance() { super.applyAppearance(); styleChoices() }
    private func styleChoices() {
        let look = trainingAppearance
        for choice in choices {
            let checked = selected.contains(choice.example.persistentID)
            choice.check.isOn = checked
            choice.check.onTintColor = checked ? look.accent : look.secondary
            choice.title?.textColor = look.text
            choice.formula.setReadOnlyColor(choice.title == nil ? look.text : look.secondary)
            choice.button.applyListFeedback(look.accent.withAlphaComponent(0.18))
            choice.button.accessibilityTraits = checked ? [.button, .selected] : .button
        }
    }
    private func saveSelection() {
        guard AppPurchases.shared.hasPremium else { AppPurchases.shared.present(from: self, data: data); return }
        let examples = choices.map(\.example).filter { selected.contains($0.persistentID) }
        guard !examples.isEmpty else { message(TrainingText.text("ct_no_selection")); return }
        let level = (settings.dailyReminder ?? DailyReminderSettings()).difficulty
        let owner = TrainingStore.shared.owner
        Task { [weak self] in
            do {
                try await Task.detached { for example in examples { _ = try example.definition.generate(level: level) } }.value
                guard let self, owner == TrainingStore.shared.owner else { return }
                DailyCustomPractice.exampleIDs = Set(examples.map(\.persistentID))
                router?.goBack(confirmed: true)
            } catch { self?.message(TrainingText.text("ct_generation_error") + "\n" + error.localizedDescription) }
        }
    }
}
