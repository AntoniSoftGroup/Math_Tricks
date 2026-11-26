import UIKit

final class BooleanInputPanel: UIStackView {
    private let correctionScroll = AppScrollView()
    private let falseButton: AppButton
    private let trueButton: AppButton

    init(correction: UIView, scrollsWideCorrection: Bool = false, onAnswer: @escaping (Bool) -> Void) {
        falseButton = AppButton(title: CatalogText.ui("false"), icon: .incorrect,
                                kind: .keypadIcon, balancesIcon: false) { onAnswer(false) }
        trueButton = AppButton(title: CatalogText.ui("true"), icon: .correct,
                               kind: .keypadIcon, balancesIcon: false) { onAnswer(true) }
        super.init(frame: .zero)
        axis = .vertical
        distribution = .fillEqually
        isHidden = true

        correction.isHidden = true
        correction.translatesAutoresizingMaskIntoConstraints = false
        correctionScroll.addSubview(correction)
        let content = correctionScroll.contentLayoutGuide
        let viewportWidth = correctionScroll.frameLayoutGuide.widthAnchor
        let width = scrollsWideCorrection
            ? correction.widthAnchor.constraint(greaterThanOrEqualTo: viewportWidth, constant: -16)
            : correction.widthAnchor.constraint(equalTo: viewportWidth, constant: -16)
        NSLayoutConstraint.activate([
            correction.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            correction.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            correction.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            correction.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            width
        ])
        addArrangedSubview(correctionScroll)

        let row = UIStackView(arrangedSubviews: [falseButton, trueButton])
        row.axis = .horizontal
        row.distribution = .fillEqually
        AppBidi.math(row)
        for button in [falseButton, trueButton] {
            button.setContentInsets(UIEdgeInsets(top: 2, left: 4, bottom: 2, right: 4), minimumHeight: 24)
        }
        addArrangedSubview(row)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func apply(settings: AppSettings) {
        falseButton.apply(settings: settings)
        trueButton.apply(settings: settings)
    }

    func setButtonsEnabled(_ enabled: Bool, rejected: Bool?, acceptsInput: Bool = true) {
        for (value, button) in [(false, falseButton), (true, trueButton)] {
            button.isEnabled = enabled && rejected != value
            button.isUserInteractionEnabled = button.isEnabled && acceptsInput
        }
    }

    func resetCorrectionScroll() {
        correctionScroll.setContentOffset(.zero, animated: false)
    }
}

enum BooleanCorrectionAppearance {
    private static let entranceAnimationKey = "booleanSolutionEntrance"

    static func font(settings: AppSettings, traits: UITraitCollection, multiplayer: Bool, scale: CGFloat = 1) -> UIFont {
        let base = AppTypography.font(.body, settings: settings, traits: traits)
        let size = AndroidDimensions.value(multiplayer ? "player_tv_trick_name" : "theme_alert_dialog_timer_end_tv_score_max",
                                           traits: traits, fallback: multiplayer ? 15 : 20)
        return base.withSize(base.pointSize * size * 1.25 * scale / AppTextRole.body.size)
    }

    @discardableResult
    static func updateVisibility(of correction: UIView, showing: Bool, contentChanged: Bool = false) -> Bool {
        guard showing else {
            correction.isHidden = true
            correction.layer.removeAnimation(forKey: entranceAnimationKey)
            return false
        }
        let entering = correction.isHidden || contentChanged
        correction.isHidden = false
        if entering, correction.window != nil {
            let animation = CABasicAnimation(keyPath: "transform.translation.x")
            animation.fromValue = correction.superview?.bounds.width ?? correction.bounds.width
            animation.toValue = 0
            animation.duration = 0.1
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            correction.layer.add(animation, forKey: entranceAnimationKey)
        }
        return entering
    }
}

/// The same coloured, operand-dependent explanation shown by Android after a wrong Boolean choice.
final class BooleanSolutionLabel: UILabel {
    private let multiplayer: Bool
    private var renderedExample: MathExample?
    private var renderedSettings: AppSettings?
    private var renderedFont: UIFont?

    init(multiplayer: Bool = false) {
        self.multiplayer = multiplayer
        super.init(frame: .zero)
        numberOfLines = 0
        textAlignment = .left
        AppBidi.math(self)
        isHidden = true
        adjustsFontForContentSizeCategory = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Returns true when a new explanation enters, so its scroll view can return to the top.
    @discardableResult
    func configure(example: MathExample, settings: AppSettings, showing: Bool, fontScale: CGFloat = 1) -> Bool {
        guard showing else {
            return BooleanCorrectionAppearance.updateVisibility(of: self, showing: false)
        }
        let contentChanged = renderedExample != example
        let font = BooleanCorrectionAppearance.font(settings: settings, traits: traitCollection,
                                                    multiplayer: multiplayer, scale: fontScale)
        if contentChanged || renderedSettings != settings || renderedFont != font {
            renderedExample = example; renderedSettings = settings; renderedFont = font
            let html: String
            if let pointer = MTCreateBooleanSolution(Int32(example.trickID), example.operand1, example.operand2, example.answer) {
                html = String(cString: pointer)
                MTFreeBooleanSolution(pointer)
            } else {
                html = MathExpressionFormatter.text(example) + " = \(example.answer)"
            }
            attributedText = AndroidRichText.attributed(html, font: font, color: ThemePalette(settings: settings).text, direction: .leftToRight)
        }
        return BooleanCorrectionAppearance.updateVisibility(of: self, showing: true, contentChanged: contentChanged)
    }
}

/// Reuses the Boolean correction renderer without coupling the two saved expansion choices.
final class CollapsibleTrickHintView: UIView {
    private let title = UIButton(type: .system)
    private let explanation = BooleanSolutionLabel()
    private let preference: String
    private var compact = ""
    var onToggle: (() -> Void)?
    private var expanded: Bool {
        UserDefaults.standard.object(forKey: preference) as? Bool ?? true
    }
    init(preference: String) {
        self.preference = preference
        super.init(frame: .zero)
        addSubview(title); addSubview(explanation)
        title.titleLabel?.numberOfLines = 0
        title.contentHorizontalAlignment = .leading
        title.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UserDefaults.standard.set(!expanded, forKey: preference)
            refresh(); onToggle?()
        }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func configure(example: MathExample, settings: AppSettings) {
        compact = preference == "timer_result_expanded"
            ? MathExpressionFormatter.text(example) + " = \(example.answer)" : CatalogText.ui("quick_hint")
        explanation.configure(example: example, settings: settings, showing: true)
        title.titleLabel?.font = AppTypography.font(.body, settings: settings, traits: traitCollection)
        title.setTitleColor(ThemePalette(settings: settings).text, for: .normal)
        refresh()
    }
    private func refresh() {
        let caption = preference == "timer_result_expanded" && expanded ? CatalogText.ui("quick_hint") : compact
        title.setTitle((expanded ? "▾ " : "▸ ") + caption, for: .normal)
        explanation.isHidden = !expanded
        invalidateIntrinsicContentSize(); setNeedsLayout()
    }
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = max(1, size.width - 16)
        let header = max(44, title.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height + 12)
        let detail = expanded ? explanation.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height + 8 : 0
        return CGSize(width: size.width, height: header + detail + 8)
    }
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: sizeThatFits(CGSize(width: max(100, bounds.width), height: .greatestFiniteMagnitude)).height)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(1, bounds.width - 16)
        let header = max(44, title.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height + 12)
        title.frame = CGRect(x:8, y:0, width:width, height:header)
        explanation.frame = CGRect(x:8, y:header, width:width, height:max(0, bounds.height-header-8))
        if abs(intrinsicContentSize.height - bounds.height) > 0.5 { invalidateIntrinsicContentSize() }
    }
}
