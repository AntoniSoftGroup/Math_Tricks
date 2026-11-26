import UIKit
import StoreKit
import Combine

/// Shared purchase screen for the main PRO button and custom games.
final class PremiumViewController: AppDuoViewController {
    private let data: AppDataStore
    private let granted: (() -> Void)?
    private let store = AppPurchases.shared
    private let initialPremium: Bool
    private let initialPermanent: Bool
    private let initialLifetime: Bool
    private var purchaseObservation: AnyCancellable?
    private var selectedID = AppPurchases.monthlyID
    private var working = false
    private var completed = false
    private var message: String?
    private var separatesPlans = false

    private let body = AppDuoSplitView()
    private let heroColumn = UIStackView()
    private let scrollingColumn = UIStackView()
    private let hero = UIStackView()
    private let benefits = UIStackView()
    private let plans = UIStackView()
    private let heroScroll = AppScrollView()
    private let planScroll = AppScrollView()
    private lazy var headline = label("", size: 30, bold: true)
    private lazy var subtitle = label("", size: 15, color: colors.secondary)
    private lazy var status = label("", size: 13, color: colors.secondary)
    private lazy var terms = label("", size: 12, color: colors.secondary)
    private lazy var details = label("", size: 13, alignment: .center)
    private lazy var removeAdsPrice = label("", size: 12, color: colors.accent, alignment: .center)
    private lazy var removeAdsCard = makeRemoveAdsCard()
    private lazy var purchaseTitle = label("", size: 16, bold: true, alignment: .center)
    private lazy var purchase = PaywallControl(purchaseTitle, padding: .init(top: 6, leading: 10, bottom: 6, trailing: 10),
                                               highlight: colors.highlight) { [weak self] in self?.buySelected() }
    private lazy var restore = link(TrainingText.text("pw_restore")) { [weak self] in self?.restorePurchases() }
    private var settings: AppSettings { data.snapshot?.settings ?? data.launchSettings }
    private var colors: PaywallColors { PaywallColors(theme: ThemePalette(settings: settings)) }
    private var isRTL: Bool { view.effectiveUserInterfaceLayoutDirection == .rightToLeft }

    init(data: AppDataStore, granted: (() -> Void)?) {
        self.data = data
        self.granted = granted
        initialPremium = AppPurchases.shared.hasPremium
        initialPermanent = AppPurchases.shared.hasPermanentFullVersion
        initialLifetime = AppPurchases.shared.hasLifetime
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        let colors = colors
        let top = PaywallColors.composite(colors.topBar, over: colors.background)
        return ThemeColor.luminance(top) > 0.179 ? .darkContent : .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "screen.premium"
        view.backgroundColor = colors.background
        buildContent()
        purchaseObservation = NotificationCenter.default.publisher(for: AppPurchases.changed).sink { [weak self] _ in
            self?.render()
        }
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let wide = view.bounds.width > view.bounds.height
        body.axis = wide ? .horizontal : .vertical
        let separate = wide || AppDuoGameArrangement.canUse(in: body)
        guard separatesPlans != separate else { return }
        separatesPlans = separate
        hero.removeFromSuperview()
        if separate {
            heroColumn.addArrangedSubview(hero)
        } else {
            scrollingColumn.insertArrangedSubview(hero, at: 0)
        }
        heroScroll.isHidden = !separate
    }

    private func buildContent() {
        let header = makeHeader()
        let footer = column([details, purchase], padding: .init(top: 10, leading: 24, bottom: 12, trailing: 24))
        footer.backgroundColor = colors.surface
        footer.setCustomSpacing(8, after: details)
        let purchaseHeight = purchase.heightAnchor.constraint(greaterThanOrEqualToConstant: 54)
        purchaseHeight.priority = .defaultHigh
        purchaseHeight.isActive = true

        hero.axis = .vertical
        setPadding(.init(top: 4, leading: 24, bottom: 16, trailing: 24), on: hero)
        let eyebrow = label("", size: 12, bold: true, color: colors.accent)
        eyebrow.attributedText = NSAttributedString(string: "PREMIUM", attributes: [.kern: 12 * 0.18])
        let art = PaywallArt(colors: colors, font: font(size: 20, bold: true))
        art.heightAnchor.constraint(equalToConstant: 126).isActive = true
        let subtitleRow = padded(subtitle)
        [padded(eyebrow), art, padded(headline), subtitleRow, benefits].forEach(hero.addArrangedSubview)
        hero.setCustomSpacing(10, after: subtitleRow)
        benefits.axis = .vertical

        let selection = makeSelectionPanel()
        [heroColumn, scrollingColumn, plans].forEach { $0.axis = .vertical }
        scrollingColumn.addArrangedSubview(hero)
        scrollingColumn.addArrangedSubview(selection)
        configureScroll(heroScroll, content: heroColumn)
        configureScroll(planScroll, content: scrollingColumn)

        body.axis = .horizontal
        body.distribution = .fillEqually
        body.addArrangedSubview(heroScroll)
        body.addArrangedSubview(planScroll)
        heroScroll.isHidden = true

        let content = column([header, body, footer])
        view.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        layoutSystemBars(content)
    }

    private func layoutSystemBars(_ content: UIView) {
        let safe = view.appContentLayoutGuide
        let top = UIView()
        let bottom = UIView()
        top.backgroundColor = colors.topBar
        bottom.backgroundColor = colors.bottomBar
        [top, bottom].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.insertSubview($0, belowSubview: content)
        }
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: safe.topAnchor),
            content.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            top.topAnchor.constraint(equalTo: view.topAnchor),
            top.bottomAnchor.constraint(equalTo: safe.topAnchor),
            bottom.topAnchor.constraint(equalTo: safe.bottomAnchor),
            bottom.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func makeHeader() -> UIView {
        let brand = padded(label("Math Tricks", size: 17, bold: true))
        let image = icon(AppIcon.close.rawValue, color: colors.text, size: 22)
        let close = PaywallControl(image, padding: .init(top: 13, leading: 13, bottom: 13, trailing: 13),
                                   highlight: colors.highlight) { [weak self] in self?.dismiss(animated: false) }
        close.layer.cornerRadius = 24
        close.accessibilityLabel = TrainingText.text("pw_close")
        let header = UIStackView(arrangedSubviews: [brand, close])
        header.alignment = .center
        setPadding(.init(top: 0, leading: 24, bottom: 0, trailing: 12), on: header)
        header.heightAnchor.constraint(equalToConstant: 56).isActive = true
        let wrapper = AppDuoAvoidingView()
        wrapper.extendsAcrossTopCamera = true
        let area = wrapper.unobscuredLayoutGuide
        header.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: area.topAnchor),
            header.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            header.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: area.trailingAnchor)
        ])
        return wrapper
    }

    private func makeSelectionPanel() -> UIStackView {
        let choice = padded(label(TrainingText.text("pw_choose_plan"), size: 18, bold: true))
        let manage = link(TrainingText.text("pw_manage")) { [weak self] in
            guard let scene = self?.view.window?.windowScene else { return }
            Task { try? await AppStore.showManageSubscriptions(in: scene) }
        }
        let links = UIStackView(arrangedSubviews: [restore, manage])
        links.distribution = .fillEqually
        let free = padded(label(TrainingText.text("pw_free_editor"), size: 12, color: colors.secondary))
        let license = link("Terms of Use (EULA)") {
            guard let url = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") else { return }
            UIApplication.shared.open(url)
        }
        let statusRow = padded(status)
        let termsRow = padded(terms)
        let panel = column([choice, plans, removeAdsCard, statusRow, termsRow, links, free, license],
                           padding: .init(top: 10, leading: 24, bottom: 20, trailing: 24))
        panel.setCustomSpacing(10, after: choice)
        panel.setCustomSpacing(22, after: plans)
        panel.setCustomSpacing(8, after: removeAdsCard)
        panel.setCustomSpacing(12, after: statusRow)
        panel.setCustomSpacing(10, after: termsRow)
        panel.setCustomSpacing(4, after: links)
        return panel
    }

    private func makeRemoveAdsCard() -> PaywallControl {
        let title = padded(label(TrainingText.text("pw_remove_ads_only"), size: 16, bold: true))
        let note = padded(label(TrainingText.text("pw_remove_ads_note"), size: 12, color: colors.secondary))
        let action = padded(removeAdsPrice, top: 14, bottom: 14)
        let card = column([title, note, action])
        card.setCustomSpacing(6, after: title)
        card.setCustomSpacing(8, after: note)
        let control = PaywallControl(card, padding: .init(top: 14, leading: 16, bottom: 14, trailing: 16),
                                     highlight: colors.highlight) { [weak self] in
            guard let self, let product = self.removeAdsProduct else { return }
            self.buy(product)
        }
        style(control, fill: colors.surface, border: colors.divider)
        return control
    }

    private var removeAdsProduct: Product? {
        store.products.first { $0.id == AppPurchases.fullVersionID }
    }

    private var availablePlans: [Product] {
        guard !store.hasLifetime else { return [] }
        let ids = store.hasPremium ? [AppPurchases.lifetimeID] :
            [AppPurchases.weeklyID, AppPurchases.monthlyID, AppPurchases.lifetimeID]
        return ids.compactMap { id in store.products.first { $0.id == id } }
    }

    private func load(message: String? = nil) {
        working = true
        self.message = TrainingText.text("premium_loading")
        render()
        Task { [weak self] in
            guard let self else { return }
            do {
                await store.refreshEntitlements(reason: "paywall")
                _ = try await store.loadFullVersionProduct()
                self.message = message
            } catch {
                self.message = TrainingText.text("premium_unavailable")
            }
            working = false
            render()
        }
    }

    private func render() {
        guard isViewLoaded, !completed else { return }
        let newPremium = store.hasPremium && (!initialPremium || granted != nil || (!initialLifetime && store.hasLifetime))
        let newPermanent = !initialPermanent && store.hasPermanentFullVersion
        if newPremium || newPermanent {
            completed = true
            dismiss(animated: false, completion: store.hasPremium ? granted : nil)
            return
        }

        renderBenefits()
        let available = availablePlans
        if !available.contains(where: { $0.id == selectedID }), let first = available.first {
            selectedID = available.first { $0.id == AppPurchases.monthlyID }?.id ?? first.id
        }
        plans.arrangedSubviews.forEach { $0.removeFromSuperview() }
        available.forEach(addPlanCard)
        plans.spacing = 10

        let adsPrice = removeAdsProduct.map { TrainingText.format("pw_remove_ads_buy", displayPrice($0)) }
        removeAdsCard.isHidden = store.hasPermanentFullVersion
        removeAdsCard.isEnabled = adsPrice != nil && !working
        removeAdsPrice.text = adsPrice ?? TrainingText.text(working ? "premium_loading" : "premium_unavailable")
        removeAdsCard.accessibilityLabel = ["pw_remove_ads_only", "pw_remove_ads_note"].map(TrainingText.text).joined(separator: ", ")
        removeAdsCard.accessibilityValue = removeAdsPrice.text
        status.text = message ?? statusText(available: available)
        status.superview?.isHidden = status.text?.isEmpty != false
        restore.isEnabled = !working
        renderFooter(for: available.first { $0.id == selectedID })
    }

    private func statusText(available: [Product]) -> String {
        if store.hasPremium {
            return TrainingText.text(store.hasLifetime ? "pw_active_lifetime" : "pw_active")
        }
        return available.isEmpty ? TrainingText.text("premium_unavailable") : ""
    }

    private func renderBenefits() {
        let permanent = store.hasPermanentFullVersion
        headline.text = TrainingText.text(permanent ? "pw_generator_headline" : "pw_headline")
        subtitle.text = TrainingText.text(permanent ? "pw_generator_subtitle" : "pw_subtitle")
        benefits.arrangedSubviews.forEach { $0.removeFromSuperview() }
        addBenefit("pw_feature_formulas", image: AppIcon.trainingEdit.rawValue)
        if !permanent {
            addBenefit("pw_feature_operands", image: "ic_premium_operands")
            addBenefit("pw_feature_all_tricks", image: "ic_premium_lock_open")
            addBenefit("pw_feature_ads", image: "ic_premium_ads_off")
        }
    }

    private func addBenefit(_ key: String, image: String) {
        let row = UIStackView(arrangedSubviews: [
            icon(image, color: colors.accent, size: 28),
            padded(label(TrainingText.text(key), size: 15))
        ])
        row.alignment = .center
        row.spacing = 12
        setPadding(.init(top: 7, leading: 0, bottom: 7, trailing: 0), on: row)
        benefits.addArrangedSubview(row)
    }

    private func addPlanCard(_ product: Product) {
        let active = product.id == selectedID
        let lifetime = product.id == AppPurchases.lifetimeID
        let weekly = product.id == AppPurchases.weeklyID
        let trial = store.trialProductIDs.contains(product.id)
        let name = TrainingText.text(lifetime ? "pw_lifetime" : weekly ? "pw_week" : "pw_month")
        let period = TrainingText.text(lifetime ? "pw_one_payment" : weekly ? "pw_per_week" : "pw_per_month")
        let radio = label(active ? "●" : "○", size: 24, color: active ? colors.accent : colors.secondary)
        radio.widthAnchor.constraint(equalToConstant: 30).isActive = true
        let title = column([padded(label(name, size: 17, bold: true))])
        let badgeText = trial ? TrainingText.text("pw_trial_badge") : lifetime ? period : nil
        if let badgeText {
            let badge = padded(label(badgeText, size: 11, bold: true, color: colors.accent), top: 3, side: 7, bottom: 3)
            badge.backgroundColor = colors.accent.withAlphaComponent(18 / 255)
            badge.layer.cornerRadius = 6
            let badgeRow = UIStackView(arrangedSubviews: [badge, UIView()])
            title.addArrangedSubview(badgeRow)
            title.setCustomSpacing(4, after: title.arrangedSubviews[0])
        }
        let amount = displayPrice(product)
        let trailing: NSTextAlignment = isRTL ? .left : .right
        let amountLabel = label(amount, size: amount.count > 10 ? 17 : 21, bold: true, alignment: trailing)
        let price = column([padded(amountLabel), padded(label(period, size: 12, color: colors.secondary, alignment: trailing))])
        price.widthAnchor.constraint(lessThanOrEqualToConstant: 144).isActive = true
        price.setContentHuggingPriority(.required, for: .horizontal)
        amountLabel.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [radio, title, price])
        row.alignment = .center
        price.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.46).isActive = true
        let control = PaywallControl(row, padding: .init(top: 12, leading: 14, bottom: 12, trailing: 14),
                                     highlight: colors.highlight) { [weak self] in
            guard let self else { return }
            selectedID = product.id
            render()
        }
        control.isSelected = active
        control.isEnabled = !working
        control.accessibilityIdentifier = "premium.plan." + product.id
        control.accessibilityLabel = [name, priceLine(product), trial ? badgeText : nil].compactMap { $0 }.joined(separator: ", ")
        style(control, fill: active ? PaywallColors.composite(colors.accent.withAlphaComponent(20 / 255), over: colors.surface) : colors.surface,
              border: active ? colors.accent : colors.divider, width: active ? 2 : 1)
        plans.addArrangedSubview(control)
    }

    private func renderFooter(for product: Product?) {
        var action = TrainingText.text("pw_continue")
        var detail = store.hasLifetime ? TrainingText.text("pw_active_lifetime") : ""
        var conditions = store.hasLifetime ? "" : TrainingText.text("premium_renewal")
        if let product {
            if product.id == AppPurchases.lifetimeID {
                action = TrainingText.format("pw_buy_lifetime", displayPrice(product))
                detail = TrainingText.text("pw_one_payment")
                conditions = TrainingText.text(store.hasPermanentFullVersion ? "pw_generator_lifetime_terms" : "pw_lifetime_terms")
                if store.hasSubscription {
                    conditions += "\n" + TrainingText.text("premium_lifetime_subscription_note")
                }
            } else if store.trialProductIDs.contains(product.id) {
                action = TrainingText.text("pw_start_trial")
                detail = TrainingText.format("premium_trial_then", priceLine(product))
            } else {
                action = TrainingText.text("pw_subscribe")
                detail = priceLine(product)
            }
        }
        purchase.isEnabled = product != nil && !working
        purchase.isHidden = store.hasLifetime
        purchaseTitle.text = action
        purchase.accessibilityLabel = action
        details.text = detail
        details.isHidden = detail.isEmpty
        terms.text = conditions
        terms.superview?.isHidden = conditions.isEmpty
        let fill = purchase.isEnabled ? colors.accent : PaywallColors.composite(colors.divider, over: colors.background)
        purchaseTitle.textColor = PaywallColors.buttonText(on: fill)
        style(purchase, fill: fill)
    }

    private func buySelected() {
        if let product = availablePlans.first(where: { $0.id == selectedID }) { buy(product) }
    }

    private func buy(_ product: Product) {
        guard !working else { return }
        working = true
        render()
        Task { [weak self] in
            guard let self else { return }
            let key = await store.purchase(product)
            working = false
            if let key { message = AppPurchases.text(key) }
            render()
        }
    }

    private func restorePurchases() {
        guard !working else { return }
        working = true
        render()
        Task { [weak self] in
            guard let self else { return }
            let key = await store.restorePurchases()
            load(message: AppPurchases.text(key))
        }
    }

    private func displayPrice(_ product: Product) -> String {
        AppNumberNotation.digits(product.displayPrice)
    }

    private func priceLine(_ product: Product) -> String {
        let key = product.id == AppPurchases.weeklyID ? "premium_weekly" :
            product.id == AppPurchases.monthlyID ? "premium_monthly" : "premium_lifetime"
        return TrainingText.format(key, displayPrice(product))
    }

    private func configureScroll(_ scroll: UIScrollView, content: UIView) {
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        let area = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: area.topAnchor),
            content.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
    }

    private func font(size: CGFloat, bold: Bool) -> UIFont {
        let base = AppTypography.font(.body, settings: settings, traits: traitCollection, weight: bold ? 700 : 400)
        return base.withSize(base.pointSize * size / AppTextRole.body.size)
    }

    private func label(_ text: String, size: CGFloat, bold: Bool = false,
                       color: UIColor? = nil, alignment: NSTextAlignment? = nil) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.font = font(size: size, bold: bold)
        label.text = text
        label.textColor = color ?? colors.text
        label.textAlignment = alignment ?? (isRTL ? .right : .left)
        return label
    }

    private func link(_ title: String, action: @escaping () -> Void) -> PaywallControl {
        let caption = label(title, size: 12, color: colors.accent, alignment: .center)
        let button = PaywallControl(caption, padding: .init(top: 6, leading: 4, bottom: 6, trailing: 4),
                                    highlight: colors.highlight, action: action)
        button.layer.cornerRadius = 10
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        button.accessibilityLabel = title
        return button
    }

    private func icon(_ name: String, color: UIColor, size: CGFloat) -> UIImageView {
        let image = UIImageView(image: UIImage(named: name)?.withRenderingMode(.alwaysTemplate))
        image.tintColor = color
        image.contentMode = .scaleAspectFit
        image.widthAnchor.constraint(equalToConstant: size).isActive = true
        image.heightAnchor.constraint(equalToConstant: size).isActive = true
        return image
    }

    private func column(_ views: [UIView], padding: NSDirectionalEdgeInsets = .zero) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        if padding != .zero { setPadding(padding, on: stack) }
        return stack
    }

    private func padded(_ content: UIView, top: CGFloat = 6, side: CGFloat = 4, bottom: CGFloat = 6) -> UIStackView {
        column([content], padding: .init(top: top, leading: side, bottom: bottom, trailing: side))
    }

    private func setPadding(_ padding: NSDirectionalEdgeInsets, on stack: UIStackView) {
        stack.insetsLayoutMarginsFromSafeArea = false
        stack.directionalLayoutMargins = padding
        stack.isLayoutMarginsRelativeArrangement = true
    }

    private func style(_ control: PaywallControl, fill: UIColor, border: UIColor = .clear, width: CGFloat = 0) {
        control.backgroundColor = fill
        control.layer.cornerRadius = 16
        control.layer.borderColor = border.cgColor
        control.layer.borderWidth = width
    }
}

private final class PaywallControl: UIControl {
    private let highlightLayer = CALayer()
    private let highlight: UIColor
    override var isHighlighted: Bool {
        didSet { highlightLayer.backgroundColor = (isHighlighted && isEnabled ? highlight : .clear).cgColor }
    }
    override var isEnabled: Bool { didSet { updateAccessibility() } }
    override var isSelected: Bool { didSet { updateAccessibility() } }

    init(_ content: UIView, padding: NSDirectionalEdgeInsets, highlight: UIColor, action: @escaping () -> Void) {
        self.highlight = highlight
        super.init(frame: .zero)
        isAccessibilityElement = true
        updateAccessibility()
        clipsToBounds = true
        addSubview(content)
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: padding.top),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding.bottom),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding.leading),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding.trailing)
        ])
        layer.addSublayer(highlightLayer)
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        highlightLayer.frame = bounds
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        sendActions(for: .touchUpInside)
        return true
    }

    private func updateAccessibility() {
        accessibilityTraits = .button
        if isSelected { accessibilityTraits.insert(.selected) }
        if !isEnabled { accessibilityTraits.insert(.notEnabled) }
    }
}

/// The Android purchase screen uses its result palette for the classic themes.
private struct PaywallColors {
    let background: UIColor
    let text: UIColor
    let secondary: UIColor
    let surface: UIColor
    let divider: UIColor
    let accent: UIColor
    let topBar: UIColor
    let bottomBar: UIColor
    var highlight: UIColor { accent.withAlphaComponent(40 / 255) }

    init(theme: ThemePalette) {
        switch theme.theme {
        case .light:
            (background, text, secondary, surface, divider) = (
                ThemeColor.rgb(0xF5F7FB), ThemeColor.rgb(0x172B45), ThemeColor.rgb(0x64748B), .white, ThemeColor.rgb(0xE2E8F0))
        case .dark:
            (background, text, secondary, surface, divider) = (
                ThemeColor.rgb(0x101827), .white, ThemeColor.rgb(0x94A3B8), ThemeColor.rgb(0x1E293B), ThemeColor.rgb(0x334155))
        case .lightAurora:
            (background, text, secondary, surface, divider) = (
                ThemeColor.rgb(0xFAFCFF), theme.text, theme.secondary, theme.surface, theme.divider)
        case .neon:
            (background, text, secondary, surface, divider) = (
                theme.background, theme.text, theme.secondary, ThemeColor.rgb(0x030812, alpha: 163 / 255),
                ThemeColor.rgb(0x00F5FF, alpha: 64 / 255))
        default:
            (background, text, secondary, surface, divider) = (
                theme.background, theme.text, theme.secondary, theme.surface, theme.divider)
        }
        let tint = theme.accent.withAlphaComponent(1)
        if Self.contrast(tint, background) < 2.2 {
            accent = ThemeColor.rgb(ThemeColor.luminance(background) < 0.5 ? 0x85A9FF : 0x3458C6)
        } else {
            accent = tint
        }

        switch theme.theme {
        case .light, .dark:
            topBar = theme.systemBar
            bottomBar = topBar
        case .aurora:
            topBar = .clear
            bottomBar = .clear
        case .neon:
            topBar = theme.header
            bottomBar = .clear
        case .lightAurora, .darkAurora:
            topBar = theme.header
            bottomBar = topBar
        }
    }

    static func composite(_ foreground: UIColor, over background: UIColor) -> UIColor {
        let (r, g, b, a) = ThemeColor.components(foreground)
        let (br, bg, bb, ba) = ThemeColor.components(background)
        let remaining = ba * (1 - a)
        let total = a + remaining
        guard total > 0 else { return .clear }
        return UIColor(red: (r * a + br * remaining) / total, green: (g * a + bg * remaining) / total,
                       blue: (b * a + bb * remaining) / total, alpha: total)
    }

    static func buttonText(on background: UIColor) -> UIColor {
        contrast(.white, background) >= 4.5 ? .white : .black
    }

    private static func contrast(_ first: UIColor, _ second: UIColor) -> CGFloat {
        let a = ThemeColor.luminance(first) + 0.05
        let b = ThemeColor.luminance(second) + 0.05
        return max(a, b) / min(a, b)
    }
}

private final class PaywallArt: UIView {
    private let colors: PaywallColors
    private let font: UIFont

    init(colors: PaywallColors, font: UIFont) {
        self.colors = colors
        self.font = font
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let scale = min(bounds.width / 320, bounds.height / 126)
        context.saveGState()
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: scale, y: scale)

        circle(x: 0, y: 0, radius: 64, color: colors.accent.withAlphaComponent(12 / 255))
        circle(x: 0, y: 0, radius: 47, color: colors.accent.withAlphaComponent(18 / 255))
        tile("A × B", x: -72, y: 6, angle: -.pi / 18, main: false, in: context)
        tile("L + 1", x: 66, y: 5, angle: .pi / 18, main: false, in: context)
        tile("x² + √a", x: 0, y: -6, angle: 0, main: true, in: context)
        circle(x: -119, y: -35, radius: 3, color: colors.accent)
        circle(x: 115, y: 36, radius: 4, color: colors.accent)
        context.setStrokeColor(colors.accent.cgColor)
        context.setLineWidth(2)
        context.move(to: CGPoint(x: 112, y: -34))
        context.addLine(to: CGPoint(x: 112, y: -22))
        context.move(to: CGPoint(x: 106, y: -28))
        context.addLine(to: CGPoint(x: 118, y: -28))
        context.strokePath()
        context.restoreGState()
    }

    private func circle(x: CGFloat, y: CGFloat, radius: CGFloat, color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)).fill()
    }

    private func tile(_ formula: String, x: CGFloat, y: CGFloat, angle: CGFloat, main: Bool, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        let shape = UIBezierPath(roundedRect: CGRect(x: -55, y: -27, width: 110, height: 54), cornerRadius: 13)
        (main ? colors.accent : colors.surface).setFill()
        shape.fill()
        if !main {
            colors.divider.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        let color = main ? PaywallColors.buttonText(on: colors.accent) : colors.secondary
        let artFont = font.withSize(min(font.pointSize, main ? 20 : 17))
        let text = NSAttributedString(string: formula, attributes: [.font: artFont, .foregroundColor: color])
        let size = text.size()
        text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
        context.restoreGState()
    }
}
