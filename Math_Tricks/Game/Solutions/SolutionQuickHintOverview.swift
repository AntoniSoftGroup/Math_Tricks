import UIKit

/// A second Solution mode with one scroll view and the standard back-button geometry.
final class SolutionQuickHintOverview: UIView {
    private let surface = ThemeSurfaceView(.card)
    private let controls = AppDuoAvoidingView()
    private let scroll = AppScrollView(), content = UIStackView()
    private let explanation = BooleanSolutionLabel()
    private let scheme = SolutionSchemeView()
    private let rows = UIStackView()
    private let back: AppButton
    private let switchMode: AppCaptionIconButton
    private var leading: NSLayoutConstraint!
    private var example: MathExample?
    private var steps: [SolutionStep] = []
    private var settings = AppSettings()
    private var lastWidth: CGFloat = 0
    private var dirty = true
    private var signature = ""
    init(back action: @escaping () -> Void, stepByStep: @escaping () -> Void) {
        back = AppButton(title: CatalogText.ui("back"), icon: .back, kind: .icon, action: action)
        switchMode = AppCaptionIconButton(imageName: "ic_tree_structure", iconSize: 24, captionSize: 9, bold: true, padding: 2, action: stepByStep)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false; backgroundColor = .clear
        surface.translatesAutoresizingMaskIntoConstraints = false; addSubview(surface)
        controls.translatesAutoresizingMaskIntoConstraints = false; controls.extendsAcrossTopCamera = true; addSubview(controls)
        back.setContentInsets(.init(top: 8, left: 8, bottom: 8, right: 8), minimumHeight: AppMetrics.headerHeight)
        back.accessibilityIdentifier = "solution.quickHint.back"
        controls.addSubview(back); controls.addSubview(switchMode)
        leading = back.leadingAnchor.constraint(equalTo: controls.unobscuredLayoutGuide.leadingAnchor)
        switchMode.translatesAutoresizingMaskIntoConstraints = false; switchMode.label.text = CatalogText.ui("solution_step_by_step")
        scroll.translatesAutoresizingMaskIntoConstraints = false; scroll.alwaysBounceVertical = false; addSubview(scroll)
        content.axis = .vertical; content.spacing = 16; content.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(content)
        content.addArrangedSubview(explanation); content.addArrangedSubview(scheme)
        rows.axis = .vertical; rows.spacing = 16; content.addArrangedSubview(rows)
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor), surface.bottomAnchor.constraint(equalTo: bottomAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor), surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            controls.topAnchor.constraint(equalTo: topAnchor), controls.leadingAnchor.constraint(equalTo: leadingAnchor), controls.trailingAnchor.constraint(equalTo: trailingAnchor),
            controls.heightAnchor.constraint(equalToConstant: AppMetrics.headerHeight), leading,
            back.centerYAnchor.constraint(equalTo: controls.unobscuredLayoutGuide.centerYAnchor),
            back.widthAnchor.constraint(equalToConstant: AppMetrics.headerBackWidth), back.heightAnchor.constraint(equalToConstant: AppMetrics.headerHeight),
            switchMode.trailingAnchor.constraint(equalTo: controls.unobscuredLayoutGuide.trailingAnchor, constant: -10),
            switchMode.centerYAnchor.constraint(equalTo: controls.unobscuredLayoutGuide.centerYAnchor), switchMode.widthAnchor.constraint(equalToConstant: 60),
            scroll.topAnchor.constraint(equalTo: controls.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16), content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func alignBack(to anchor: NSLayoutXAxisAnchor) {
        leading.isActive = false
        leading = back.leadingAnchor.constraint(equalTo: anchor); leading.isActive = true
    }
    func configure(example: MathExample, steps: [SolutionStep], settings: AppSettings) {
        let nextSignature = steps.map { $0.equation + $0.description + $0.hintExpr }.joined(separator: "\n")
        let changed = self.example != example || self.settings != settings || signature != nextSignature
        self.example = example; self.steps = steps; self.settings = settings; signature = nextSignature
        let palette = ThemePalette(settings: settings)
        surface.apply(settings: settings); back.apply(settings: settings, tint: palette.text)
        switchMode.apply(color: palette.text)
        explanation.configure(example: example, settings: settings, showing: true, fontScale: 1.1)
        if changed {
            for row in rows.arrangedSubviews { rows.removeArrangedSubview(row); row.removeFromSuperview() }
            for (index, step) in steps.enumerated() {
                let row = UIStackView(); row.axis = .vertical; row.spacing = 6
                let title = UILabel(); title.numberOfLines = 0; title.textColor = palette.text
                title.font = .systemFont(ofSize: 16, weight: .bold)
                title.text = CatalogText.ui("rule_step_title").replacingOccurrences(of: "%d", with: String(index + (steps.first?.isIntro == true ? 0 : 1)))
                let description = UILabel(); description.numberOfLines = 0
                description.attributedText = AndroidRichText.attributed(step.description, font: .systemFont(ofSize: 16), color: palette.text)
                row.addArrangedSubview(title); row.addArrangedSubview(description)
                if !step.hintExpr.isEmpty {
                    let hint = UILabel(); hint.numberOfLines = 0; hint.font = .italicSystemFont(ofSize: 18); hint.textColor = palette.secondary
                    hint.text = "(" + step.hintExpr + ")"; AppBidi.math(hint); row.addArrangedSubview(hint)
                }
                rows.addArrangedSubview(row)
            }
            dirty = true; scroll.setContentOffset(.zero, animated: false)
        }
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let example, let final = steps.last(where: \.isFinal) ?? steps.last, content.bounds.width > 1 else { return }
        if dirty || abs(lastWidth - content.bounds.width) > 0.5 {
            lastWidth = content.bounds.width; dirty = false
            let style = SolutionSchemeView.RuleStyle(width: lastWidth, texts: [final.processedEquation(input: "", trickID: example.trickID).text], settings: settings, traits: traitCollection, zoom: 1, isSolution: true)
            scheme.apply(step: final, input: "", example: example, settings: settings, ruleStyle: style)
        }
    }
}
