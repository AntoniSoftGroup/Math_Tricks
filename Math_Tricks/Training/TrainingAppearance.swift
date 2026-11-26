import UIKit

/// The colors used by Android's custom-training controls.
struct TrainingAppearance {
    let settings: AppSettings
    var palette: ThemePalette { ThemePalette(settings: settings) }
    var text: UIColor {
        switch palette.theme {
        case .light: return ThemeColor.rgb(0x172B45)
        case .dark: return .white
        default: return palette.text
        }
    }
    var secondary: UIColor {
        switch palette.theme {
        case .light: return ThemeColor.rgb(0x64748B)
        case .dark: return ThemeColor.rgb(0x94A3B8)
        default: return palette.secondary
        }
    }
    var surface: UIColor {
        switch palette.theme {
        case .dark: return ThemeColor.rgb(0x1E293B)
        case .neon: return ThemeColor.rgb(0x030812, alpha: 163 / 255)
        default: return palette.surface
        }
    }
    var divider: UIColor {
        switch palette.theme {
        case .light: return ThemeColor.rgb(0xE2E8F0)
        case .dark: return ThemeColor.rgb(0x334155)
        case .neon: return ThemeColor.rgb(0x00F5FF, alpha: 64 / 255)
        default: return palette.divider
        }
    }
    var editorBackground: UIColor {
        switch palette.theme {
        case .light: return ThemeColor.rgb(0xF5F7FB)
        case .dark: return ThemeColor.rgb(0x101827)
        case .lightAurora: return ThemeColor.rgb(0xFAFCFF)
        case .darkAurora: return palette.background
        case .aurora, .neon: return .clear
        }
    }
    var accent: UIColor { palette.accent }

    func font(_ size: CGFloat, bold: Bool = false, traits: UITraitCollection = .current) -> UIFont {
        let base = AppTypography.font(.body, settings: settings, traits: traits, weight: bold ? 700 : 400)
        return base.withSize(base.pointSize * size / AppTextRole.body.size)
    }

    func caption(_ value: String, size: CGFloat = 14, bold: Bool = false, color: UIColor? = nil,
                 alignment: NSTextAlignment = .natural) -> UILabel {
        let label = UILabel()
        label.text = AppBidi.mixed(value)
        label.numberOfLines = 0
        label.font = font(size, bold: bold)
        label.textAlignment = alignment
        label.textColor = color ?? text
        return label
    }

    func formulaCaption(_ source: String, isTitle: Bool = false) -> TrainingFormulaField {
        let field = TrainingFormulaField.readOnly(size: isTitle ? 17 : 15, color: isTitle ? text : secondary,
                                                  fitsWidth: true, weight: isTitle ? .bold : .regular)
        field.textInsets = .zero
        field.textAlignment = .left
        field.setReadOnlyText(source)
        field.accessibilityLabel = TrainingFormula.displayNotation(source)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }

    func button(_ caption: String, size: CGFloat = 14, height: CGFloat = 48,
                icon: UIImage? = nil, bordered: Bool = true, color: UIColor? = nil,
                fill: UIColor? = nil, border: UIColor? = nil, action: @escaping () -> Void) -> TrainingControl {
        let button = TrainingControl(caption, font: font(size), color: color ?? text, icon: icon,
                                     fill: fill ?? (bordered ? surface : .clear),
                                     border: bordered ? (border ?? divider) : .clear, action: action)
        let minimum = button.heightAnchor.constraint(greaterThanOrEqualToConstant: height)
        minimum.priority = .init(999)
        minimum.isActive = true
        return button
    }

    func panel(_ content: UIView, padding: NSDirectionalEdgeInsets = .init(top: 8, leading: 10, bottom: 10, trailing: 10),
               corners: CACornerMask? = nil) -> UIStackView {
        let panel = trainingColumn([content], padding: padding)
        frame(panel, corners: corners)
        return panel
    }

    func frame(_ panel: UIView, corners: CACornerMask? = nil) {
        panel.backgroundColor = ThemeColor.rgb(0x808080, alpha: 21 / 255)
        panel.layer.borderColor = ThemeColor.rgb(0x808080, alpha: 160 / 255).cgColor
        panel.layer.borderWidth = 2
        panel.layer.cornerRadius = 8
        if let corners { panel.layer.maskedCorners = corners }
    }

    func configure(_ field: UITextField, key: String, value: String, size: CGFloat = 17, numeric: Bool = false) {
        field.text = value
        field.placeholder = TrainingText.text(key)
        field.borderStyle = .none
        field.layer.cornerRadius = 6
        field.layer.borderWidth = 1
        field.layer.borderColor = divider.cgColor
        field.backgroundColor = surface
        field.textColor = text
        field.tintColor = accent
        field.font = font(size)
        field.keyboardAppearance = palette.theme.isDark ? .dark : .light
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.keyboardType = numeric ? .numberPad : .default
        if numeric || ["ct_formula", "ct_score_formula", "ct_operand_min", "ct_operand_max", "ct_operand_step", "ct_transform"].contains(key) {
            AppBidi.math(field)
            if !numeric { field.keyboardType = .asciiCapable }
        }
        field.accessibilityLabel = TrainingText.text(key)
        field.accessibilityIdentifier = key
    }

    func field(_ key: String, _ value: String, size: CGFloat = 17, numeric: Bool = false) -> UITextField {
        let field = TrainingTextField()
        configure(field, key: key, value: value, size: size, numeric: numeric)
        let height = field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        height.priority = .init(999)
        height.isActive = true
        return field
    }
}

final class TrainingControl: UIButton {
    private let captionFont: UIFont
    private var pointerOverRow = false
    private var listFeedback: UIColor?

    init(_ caption: String, font: UIFont, color: UIColor, icon: UIImage?,
         fill: UIColor, border: UIColor, action: @escaping () -> Void) {
        captionFont = font
        super.init(frame: .zero)
        var style = UIButton.Configuration.plain()
        style.contentInsets = .init(top: 4, leading: 6, bottom: 4, trailing: 6)
        style.titleAlignment = .center
        style.titleLineBreakMode = .byWordWrapping
        style.imagePadding = 4
        style.image = icon?.withRenderingMode(.alwaysTemplate)
        style.baseForegroundColor = color
        style.background.backgroundColor = fill
        style.background.cornerRadius = 8
        style.background.strokeColor = border
        style.background.strokeWidth = border == .clear ? 0 : 1
        configuration = style
        setCaption(caption)
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyListFeedback(_ color: UIColor) {
        if listFeedback == nil {
            let restingFill = configuration?.background.backgroundColor ?? .clear
            addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleListHover(_:))))
            configurationUpdateHandler = { [weak self] button in
                guard let self else { return }
                button.configuration?.background.backgroundColor = button.isHighlighted || pointerOverRow ? listFeedback : restingFill
            }
        }
        listFeedback = color
        setNeedsUpdateConfiguration()
    }

    @objc private func handleListHover(_ gesture: UIHoverGestureRecognizer) {
        pointerOverRow = gesture.state == .began || gesture.state == .changed
        setNeedsUpdateConfiguration()
    }

    func setCaption(_ value: String) {
        var style = configuration
        var attributes = AttributeContainer()
        attributes.font = captionFont
        style?.attributedTitle = AttributedString(AppBidi.mixed(value), attributes: attributes)
        configuration = style
        accessibilityLabel = value
    }

    func setColors(text: UIColor, fill: UIColor) {
        var style = configuration
        style?.baseForegroundColor = text
        style?.background.backgroundColor = fill
        configuration = style
    }
}

class TrainingTextField: UITextField {
    var textInsets = CGSize(width: 10, height: 5)

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: textInsets.width, dy: textInsets.height)
    }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
}

func trainingColumn(_ views: [UIView] = [], spacing: CGFloat = 0,
                    padding: NSDirectionalEdgeInsets = .zero) -> UIStackView {
    let stack = UIStackView(arrangedSubviews: views)
    stack.axis = .vertical
    stack.spacing = spacing
    stack.insetsLayoutMarginsFromSafeArea = false
    stack.directionalLayoutMargins = padding
    stack.isLayoutMarginsRelativeArrangement = padding != .zero
    return stack
}

func trainingRow(_ views: [UIView], spacing: CGFloat = 0, equal: Bool = false,
                 alignment: UIStackView.Alignment = .center) -> UIStackView {
    let stack = UIStackView(arrangedSubviews: views)
    stack.axis = .horizontal
    stack.spacing = spacing
    stack.alignment = alignment
    if equal { stack.distribution = .fillEqually }
    return stack
}

func trainingScroll(_ content: UIView, horizontal: Bool = false) -> AppScrollView {
    let scroll = AppScrollView()
    scroll.showsHorizontalScrollIndicator = false
    scroll.showsVerticalScrollIndicator = false
    scroll.contentInsetAdjustmentBehavior = .never
    if !horizontal { scroll.keyboardDismissMode = .onDrag }
    content.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(content)
    let bounds = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: bounds.leadingAnchor),
        content.trailingAnchor.constraint(equalTo: bounds.trailingAnchor),
        content.topAnchor.constraint(equalTo: bounds.topAnchor),
        content.bottomAnchor.constraint(equalTo: bounds.bottomAnchor),
        horizontal ? content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            : content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
    ])
    return scroll
}

func pinTrainingContent(_ content: UIView, in host: UIView) {
    content.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(content)
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        content.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        content.topAnchor.constraint(equalTo: host.topAnchor),
        content.bottomAnchor.constraint(equalTo: host.bottomAnchor)
    ])
}

func trainingIcon(_ icon: AppIcon, size: CGFloat = 22) -> UIImage? {
    guard let source = icon.image else { return nil }
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
        let scale = min(size / source.size.width, size / source.size.height)
        let fit = CGSize(width: scale * source.size.width, height: scale * source.size.height)
        source.draw(in: CGRect(x: (size - fit.width) / 2, y: (size - fit.height) / 2, width: fit.width, height: fit.height))
    }.withRenderingMode(.alwaysTemplate)
}
