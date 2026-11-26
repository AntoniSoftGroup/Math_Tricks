import UIKit
import Combine

final class TrainingViewController: ThemedViewController {
    init(router: AppRouter, data: AppDataStore) { super.init(title: AppRoute.tricks.title, router: router, data: data) }
    required init?(coder: NSCoder) { fatalError() }
    private var categoryObservation: AnyCancellable?
    private var contentObservation: AnyCancellable?
    private var cloudObservation: AnyCancellable?
    private let pages = UIView()
    private var current: ThemedViewController?
    private var screens: [Int: ThemedViewController] = [:]
    private let tabBar = UIStackView()
    private var tabs: [TrainingTabButton] = []
    override func buildContent() {
        setHeaderHidden(true); view.accessibilityIdentifier = "screen.training"
        let column = UIStackView(); column.axis = .vertical; column.translatesAutoresizingMaskIntoConstraints = false; body.addSubview(column)
        pages.clipsToBounds = true; column.addArrangedSubview(pages)
        tabBar.axis = .horizontal
        tabBar.distribution = .fillEqually
        tabBar.isLayoutMarginsRelativeArrangement = true
        tabBar.directionalLayoutMargins = .init(top: 4, leading: 4, bottom: 4, trailing: 4)
        for (i, key) in ["ct_tricks", "ct_custom", "activity_main_b_by_heart"].enumerated() {
            let caption = i == 2 ? MainText.text(key) : TrainingText.text(key)
            let b = TrainingTabButton(title: caption, icon: [.trainingTricks, .trainingCustom, .byHeart][i]) { [weak self] in self?.select(i) }
            b.accessibilityIdentifier = "training.tab.\(i)"; tabs.append(b); tabBar.addArrangedSubview(b)
        }
        let tabBarContainer = AppDuoAvoidingView()
        tabBarContainer.protectsRoundedCorners = true
        let paddedTabs = trainingColumn([tabBar], padding: .init(top: 6, leading: 12, bottom: 6, trailing: 12))
        let tabArea = tabBarContainer.unobscuredLayoutGuide
        paddedTabs.translatesAutoresizingMaskIntoConstraints = false
        tabBarContainer.addSubview(paddedTabs)
        NSLayoutConstraint.activate([
            paddedTabs.topAnchor.constraint(equalTo: tabArea.topAnchor),
            paddedTabs.bottomAnchor.constraint(equalTo: tabArea.bottomAnchor),
            paddedTabs.leadingAnchor.constraint(equalTo: tabArea.leadingAnchor),
            paddedTabs.trailingAnchor.constraint(equalTo: tabArea.trailingAnchor)
        ])
        column.addArrangedSubview(tabBarContainer)
        NSLayoutConstraint.activate([column.topAnchor.constraint(equalTo: body.topAnchor), column.bottomAnchor.constraint(equalTo: body.bottomAnchor), column.leadingAnchor.constraint(equalTo: body.leadingAnchor), column.trailingAnchor.constraint(equalTo: body.trailingAnchor)])
        categoryObservation = NotificationCenter.default.publisher(for: TrainingCatalogAppearance.changed).sink { [weak self] notification in
            guard let self, let screen = notification.object as? ThemedViewController, screen === current else { return }
            catalogCategoryID = screen.catalogCategoryID
        }
        contentObservation = NotificationCenter.default.publisher(for:TrainingStore.changed).sink { [weak self] _ in
            guard let self else { return }; current?.update(data.snapshot)
        }
        cloudObservation = NotificationCenter.default.publisher(for: CloudSync.changed)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.offerCloudConflict() }
        select(min(2, max(0, UserDefaults.standard.integer(forKey: "training.tab"))))
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        offerCloudConflict()
    }

    private func offerCloudConflict() {
        guard current is CustomTrainingViewController, navigationController?.topViewController === self,
              CloudSync.shared.conflict?.choosingCustom == true else { return }
        CloudConflictDialog.show(from: self, automatically: true)
    }

    private func select(_ index: Int) {
        guard let router else { return }
        if screens[index] == nil {
            screens[index] = index == 0 ? TricksViewController(router: router, data: data) : index == 1 ? CustomTrainingViewController(title: TrainingText.text("ct_custom"), router: router, data: data) : ByHeartViewController(router: router, data: data)
        }
        guard let next = screens[index], next !== current else { return }
        current?.willMove(toParent: nil); current?.view.removeFromSuperview(); current?.removeFromParent()
        addChild(next); pages.addSubview(next.view); next.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([next.view.topAnchor.constraint(equalTo: pages.topAnchor), next.view.bottomAnchor.constraint(equalTo: pages.bottomAnchor), next.view.leadingAnchor.constraint(equalTo: pages.leadingAnchor), next.view.trailingAnchor.constraint(equalTo: pages.trailingAnchor)])
        next.didMove(toParent: self); current = next; catalogCategoryID = next.catalogCategoryID
        UserDefaults.standard.set(index, forKey: "training.tab"); styleTabs(index)
        offerCloudConflict()
    }
    private func styleTabs(_ index: Int) {
        let look = TrainingAppearance(settings: appearanceSettings)
        let classic = look.palette.theme.isClassic
        tabBar.backgroundColor = look.surface
        tabBar.layer.cornerRadius = 28
        tabBar.layer.borderColor = look.divider.cgColor
        tabBar.layer.borderWidth = classic ? 0 : 1
        tabBar.layer.shadowColor = UIColor.black.cgColor
        tabBar.layer.shadowOpacity = classic ? 0.25 : 0
        tabBar.layer.shadowRadius = 4
        tabBar.layer.shadowOffset = CGSize(width: 0, height: 2)
        for (i, tab) in tabs.enumerated() {
            tab.apply(settings: appearanceSettings, selected: i == index)
        }
    }
    override func applyAppearance() { super.applyAppearance(); styleTabs(UserDefaults.standard.integer(forKey: "training.tab")) }
}

private final class TrainingTabButton: UIControl {
    private let image = UIImageView(), caption = UILabel()
    init(title: String, icon: AppIcon, action: @escaping () -> Void) {
        super.init(frame: .zero); translatesAutoresizingMaskIntoConstraints = false
        image.image = icon.image?.withRenderingMode(.alwaysTemplate); image.contentMode = .scaleAspectFit
        caption.text = title; caption.numberOfLines = 3; caption.textAlignment = .center; caption.font = .systemFont(ofSize: 12)
        let stack = UIStackView(arrangedSubviews: [image, caption]); stack.axis = .vertical; stack.spacing = 3; stack.alignment = .center
        stack.isUserInteractionEnabled = false; stack.translatesAutoresizingMaskIntoConstraints = false; addSubview(stack)
        NSLayoutConstraint.activate([image.heightAnchor.constraint(equalToConstant: 22), image.widthAnchor.constraint(equalToConstant: 22),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            caption.widthAnchor.constraint(equalTo: stack.widthAnchor), heightAnchor.constraint(greaterThanOrEqualToConstant: 56)])
        isAccessibilityElement = true; accessibilityLabel = title
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }
    func apply(settings: AppSettings, selected: Bool) {
        let palette = ThemePalette(settings: settings)
        caption.textColor = selected ? palette.accent : palette.text; image.tintColor = caption.textColor
        caption.font = .systemFont(ofSize: 12, weight: selected ? .bold : .regular)
        backgroundColor = selected ? palette.accent.withAlphaComponent(35/255) : .clear
        layer.cornerRadius = 24
        accessibilityTraits = selected ? [.button, .selected] : .button
    }
}

class TrainingScreen: ThemedViewController {
    @discardableResult
    func pinEditorContent(_ content: UIView) -> NSLayoutConstraint {
        content.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(content)
        let fillBody = content.bottomAnchor.constraint(equalTo: body.bottomAnchor)
        fillBody.priority = .defaultHigh
        let aboveKeyboard = content.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor)
        aboveKeyboard.priority = .init(999)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            content.topAnchor.constraint(equalTo: body.topAnchor),
            content.bottomAnchor.constraint(lessThanOrEqualTo: body.bottomAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualToConstant: 0),
            fillBody, aboveKeyboard
        ])
        return aboveKeyboard
    }

    func updateEditorScroll(_ scroll: UIScrollView, forKeyboard needsInset: Bool, activeField: UITextField?) {
        var bottomInset: CGFloat = 0
        if needsInset, view.keyboardLayoutGuide.layoutFrame.height > view.safeAreaInsets.bottom {
            let keyboard = view.convert(view.keyboardLayoutGuide.layoutFrame, to: scroll)
            let overlap = scroll.bounds.intersection(keyboard)
            if !overlap.isNull { bottomInset = overlap.height }
        }
        guard scroll.contentInset.bottom != bottomInset else { return }
        scroll.contentInset.bottom = bottomInset
        scroll.verticalScrollIndicatorInsets.bottom = bottomInset
        if bottomInset > 0, let activeField, activeField.isDescendant(of: scroll) {
            scroll.scrollRectToVisible(activeField.convert(activeField.bounds, to: scroll).insetBy(dx: 0, dy: -8), animated: false)
        }
    }

    var trainingAppearance: TrainingAppearance { TrainingAppearance(settings: appearanceSettings) }

    @discardableResult
    func trainingDialog(title: String = "", message: String = "", content: UIView? = nil,
                        headerAccessory: UIView? = nil, actions: [AppDialogViewController.Action]) -> AppDialogViewController {
        let dialog = AppDialogViewController(title: title, message: message, actions: actions, data: data,
                                             actionLayout: .footer, contentPadding: 16)
        dialog.setTrainingContent(content, headerAccessory: headerAccessory)
        present(dialog, animated: false)
        return dialog
    }

    func message(_ message: String, title: String? = nil) {
        guard presentedViewController == nil else { return }
        trainingDialog(title: title ?? "", message: message, actions: [.init(title: MainText.text("ok"), handler: {})])
    }

    func confirm(_ message: String, positive: String? = nil, action: @escaping () -> Void) {
        trainingDialog(message: message, actions: [
            .init(title: CatalogText.ui("cancel"), handler: {}),
            .init(title: positive ?? MainText.text("ok"), handler: action)
        ])
    }

    func trainingNumberDialog(title: String, fieldKey: String, value: Int, range: ClosedRange<Int>,
                              action: @escaping (Int) -> Void) {
        view.endEditing(true)
        let look = trainingAppearance
        let input = look.field(fieldKey, String(value), numeric: true)
        input.accessibilityLabel = title
        let limits = look.caption("\(range.lowerBound)–\(range.upperBound)", size: 12, color: look.secondary)
        let content = trainingColumn([input, limits], spacing: 4)
        let dialog = AppDialogViewController(title: title, message: "", actions: [
            .init(title: CatalogText.ui("cancel"), handler: {}),
            .init(title: MainText.text("ok"), handler: { [input] in
                if let value = Int(input.text ?? ""), range.contains(value) { action(value) }
            })
        ], data: data, actionLayout: .footer, contentPadding: 16)
        dialog.setTrainingContent(content, focus: input)
        input.addAction(UIAction { [weak input, weak dialog, weak limits] _ in
            let valid = Int(input?.text ?? "").map(range.contains) ?? false
            dialog?.setPrimaryEnabled(valid)
            limits?.textColor = valid ? look.secondary : .systemRed
        }, for: .editingChanged)
        present(dialog, animated: false)
    }

    func trainingChoices(title: String, items: [(title: String?, formula: String?)], selected: Int? = nil,
                         action: @escaping (Int) -> Void) {
        view.endEditing(true)
        let look = trainingAppearance
        let list = trainingColumn()
        let dialog = AppDialogViewController(title: title, message: "", actions: [
            .init(title: CatalogText.ui("cancel"), handler: {})
        ], data: data, actionLayout: .footer, contentPadding: 16)
        for (index, item) in items.enumerated() {
            let button = look.button("", size: 17, bordered: false,
                                     fill: selected == index ? look.accent.withAlphaComponent(0.18) : .clear) { [weak dialog] in
                dialog?.dismiss(animated: false) { action(index) }
            }
            var labels: [UIView] = []
            if let title = item.title {
                let titleLabel = look.caption(title, size: 17)
                titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
                labels.append(titleLabel)
            }
            if let formula = item.formula { labels.append(look.formulaCaption(formula, isTitle: item.title == nil)) }
            let content = trainingColumn(labels, spacing: 4, padding: .init(top: 8, leading: 12, bottom: 8, trailing: 12))
            content.isUserInteractionEnabled = false
            pinTrainingContent(content, in: button)
            button.applyListFeedback(look.accent.withAlphaComponent(0.28))
            let notation = item.formula.map { TrainingFormula.displayNotation($0) }
            button.accessibilityLabel = item.title ?? notation
            button.accessibilityValue = item.title == nil ? nil : notation
            if selected == index { button.accessibilityTraits.insert(.selected) }
            list.addArrangedSubview(button)
        }
        dialog.setTrainingContent(list)
        present(dialog, animated: false)
    }

    func row(_ views: [UIView]) -> UIStackView { let row = UIStackView(arrangedSubviews: views); row.spacing = 4; row.axis = .horizontal; row.alignment = .center; return row }
    func clear(_ stack: UIStackView) {
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        themedButtons.removeAll { !$0.isDescendant(of: view) }; themedLabels.removeAll { !$0.isDescendant(of: view) }
    }
}

final class CustomTrainingViewController: TrainingScreen {
    private let sections = AppDuoSplitView()
    private let examples = UIStackView(), games = UIStackView()
    private var sectionPanes: [UIStackView] = []
    private var sectionHeadings: [UIView] = []
    private var sectionContents: [UIStackView] = []
    private var usesDuoSections = false
    private var levelButton: TrainingControl!
    private var levelControls: UIStackView!
    private var trialButton: TrainingControl!
    private var trialHolder: UIStackView!
    private var headerActions: [AppButton] = []
    private var editToggle: AppButton!
    private var deleteToggle: AppButton!
    private var startLevel = max(1, UserDefaults.standard.integer(forKey: "training.custom_start_level"))
    private let store = TrainingStore.shared
    private var showEdit = UserDefaults.standard.bool(forKey: "training.show_edit")
    private var deleting = UserDefaults.standard.bool(forKey: "training.show_delete")
    private var exampleScroll: AppScrollView!, gameScroll: AppScrollView!
    private var loaded = false
    private var starting = false
    override func applyAppearance() {
        super.applyAppearance()
        let settings = appearanceSettings
        let tint = ThemePalette(settings: settings).headerText
        headerActions.forEach { $0.apply(settings: settings, tint: tint) }
        updateHeaderSelection()
    }

    override func buildContent() {
        view.accessibilityIdentifier = "screen.customTraining"
        let premium = button(TrainingText.text("premium_title"), icon: .star, kind: .icon) { [weak self] in self?.premium() }
        let multiplayer = button(TrainingText.text("ct_two_players"), icon: .multiplayer, kind: .icon) { [weak self] in self?.startMultiplayer() }
        editToggle = button(TrainingText.text("ct_edit"), icon: .trainingEdit, kind: .icon) { [weak self] in
            guard let self else { return }
            showEdit.toggle()
            UserDefaults.standard.set(showEdit, forKey: "training.show_edit")
            reload()
        }
        deleteToggle = button(TrainingText.text("ct_delete"), icon: .trainingDelete, kind: .icon) { [weak self] in
            guard let self else { return }
            deleting.toggle()
            UserDefaults.standard.set(deleting, forKey: "training.show_delete")
            reload()
        }
        headerActions = [premium, multiplayer, editToggle, deleteToggle]
        for (index, action) in headerActions.enumerated() {
            action.setContentInsets(.init(top: 2, left: 2, bottom: 2, right: 2), minimumHeight: 48)
            let width = action.widthAnchor.constraint(equalToConstant: index == 0 ? 40 : 48)
            width.priority = .init(999)
            width.isActive = true
        }
        header.setAccessoryView(trainingRow(headerActions), trailingInset: 0)

        let look = trainingAppearance
        let level = trainingRow([
            actionIcon(.previous, title: "ct_level_decrease", width: 28, height: 36) { [weak self] in self?.changeLevel(-1) },
            makeLevelButton(),
            actionIcon(.next, title: "ct_level_increase", width: 28, height: 36) { [weak self] in self?.changeLevel(1) }
        ])
        levelControls = level
        let levelHolder = trainingColumn([level])
        levelHolder.alignment = .center
        level.widthAnchor.constraint(lessThanOrEqualTo: levelHolder.widthAnchor).isActive = true

        for (isExample, rows) in [(true, examples), (false, games)] {
            rows.axis = .vertical
            rows.spacing = 4
            let content = trainingColumn([rows], padding: .init(top: 4, leading: 4, bottom: 4, trailing: 4))
            let scroll = trainingScroll(content)
            scroll.keyboardDismissMode = .onDrag
            scroll.cancelsControlTouchesOnScroll = true

            let title = look.caption(TrainingText.text(isExample ? "ct_examples" : "ct_games"), size: 19, bold: true)
            let add = look.button("+ " + TrainingText.text(isExample ? "ct_add_example" : "ct_add_game"),
                                  border: look.secondary.withAlphaComponent(115 / 255)) { [weak self] in self?.edit(example: isExample) }
            add.configuration?.contentInsets.leading = 10
            add.configuration?.contentInsets.trailing = 10
            let heading = trainingRow([title, isExample ? UIView() : levelHolder, add], spacing: 4)
            let headingFrame = trainingColumn([heading], padding: .init(top: 4, leading: 0, bottom: 4, trailing: 0))
            let frame: UIView
            if isExample {
                exampleScroll = scroll
                look.frame(scroll)
                frame = scroll
            } else {
                gameScroll = scroll
                title.setContentHuggingPriority(.defaultHigh, for: .horizontal)
                add.setContentHuggingPriority(.defaultHigh, for: .horizontal)
                trialButton = look.button("") { [weak self] in self?.premium() }
                trialHolder = trainingColumn([trialButton])
                trialHolder.alignment = .center
                trialButton.widthAnchor.constraint(lessThanOrEqualTo: trialHolder.widthAnchor).isActive = true
                let gamesFrame = trainingColumn([trialHolder, scroll])
                look.frame(gamesFrame)
                frame = gamesFrame
            }
            let pane = trainingColumn([headingFrame, frame])
            sections.addArrangedSubview(pane)
            sectionPanes.append(pane)
            sectionHeadings.append(headingFrame)
            sectionContents.append(content)
        }
        sections.axis = .vertical
        sections.distribution = .fillEqually
        sections.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(sections)
        NSLayoutConstraint.activate([
            sections.topAnchor.constraint(equalTo: body.topAnchor), sections.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            sections.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 8),
            sections.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -8)
        ])
        reload()
    }

    private func makeLevelButton() -> TrainingControl {
        let button = trainingAppearance.button("", height: 36, bordered: false) { [weak self] in self?.editLevel() }
        button.configuration?.titleLineBreakMode = .byClipping
        button.configuration?.contentInsets.leading = 0
        button.configuration?.contentInsets.trailing = 0
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.5
        levelButton = button
        return button
    }

    private func actionIcon(_ icon: AppIcon, title: String, width: CGFloat = 48, height: CGFloat = 48,
                            color: UIColor? = nil, iconSize: CGFloat = 22, action: @escaping () -> Void) -> TrainingControl {
        let look = trainingAppearance
        let control = look.button("", height: height, icon: trainingIcon(icon, size: iconSize), bordered: false,
                                                  color: color, action: action)
        control.configurationUpdateHandler = { button in
            button.configuration?.background.backgroundColor = button.isHighlighted ? look.accent.withAlphaComponent(0.22) : .clear
        }
        control.accessibilityLabel = TrainingText.text(title)
        control.widthAnchor.constraint(equalToConstant: width).isActive = true
        return control
    }

    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); reload() }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UserDefaults.standard.set(Double(exampleScroll.contentOffset.y), forKey: "training.examples_scroll")
        UserDefaults.standard.set(Double(gameScroll.contentOffset.y), forKey: "training.games_scroll")
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let wide = view.bounds.width > view.bounds.height
        sections.axis = wide ? .horizontal : .vertical
        sections.spacing = wide ? 6 : 0
        let innerDisplay = AppDuoGameArrangement.canUse(in: sections)
        guard innerDisplay != usesDuoSections else { return }
        usesDuoSections = innerDisplay
        for index in sectionHeadings.indices {
            let heading = sectionHeadings[index]
            heading.removeFromSuperview()
            let destination = innerDisplay ? sectionContents[index] : sectionPanes[index]
            destination.insertArrangedSubview(heading, at: 0)
        }
        trialHolder.removeFromSuperview()
        if innerDisplay {
            sectionContents[1].insertArrangedSubview(trialHolder, at: 1)
        } else if let frame = gameScroll.superview as? UIStackView {
            frame.insertArrangedSubview(trialHolder, at: 0)
        }
    }
    override func update(_ progress: ProgressState?) { if isViewLoaded { reload() } }
    private func changeLevel(_ delta: Int) {
        startLevel = min(1_000_000, max(1, startLevel + delta))
        UserDefaults.standard.set(startLevel, forKey: "training.custom_start_level")
        levelButton.setCaption(TrainingText.format("ct_level", startLevel))
    }
    @objc private func editLevel() {
        trainingNumberDialog(title: TrainingText.text("ct_start_level"), fieldKey: "ct_start_level", value: startLevel,
                             range: 1...1_000_000) { [weak self] value in
            self?.startLevel = value
            self?.changeLevel(0)
        }
    }
    private func updateHeaderSelection() {
        guard let editToggle, let deleteToggle else { return }
        let tint = palette.headerText.withAlphaComponent(70 / 255)
        let radius: CGFloat = palette.theme.isClassic ? 4 : 8
        for (toggle, selected) in [(editToggle, showEdit), (deleteToggle, deleting)] {
            toggle.setSelectionOutline(selected ? tint : nil, cornerRadius: radius)
            if selected {
                toggle.accessibilityTraits.insert(.selected)
            } else {
                toggle.accessibilityTraits.remove(.selected)
            }
        }
    }

    private func reload() {
        guard isViewLoaded, exampleScroll != nil else { return }
        do { try store.checkLoaded() } catch { showError(error, reading: true); return }
        let offsets = loaded ? [exampleScroll.contentOffset.y, gameScroll.contentOffset.y] : [CGFloat(UserDefaults.standard.double(forKey: "training.examples_scroll")), CGFloat(UserDefaults.standard.double(forKey: "training.games_scroll"))]
        clear(examples)
        clear(games)
        changeLevel(0)
        let look = trainingAppearance
        updateHeaderSelection()
        let hasGames = !store.content.games.isEmpty
        levelControls.isHidden = !hasGames
        trialHolder.isHidden = !hasGames || AppPurchases.shared.hasPremium
        trialButton.setCaption(TrainingText.text(AppPurchases.shared.trialProductIDs.isEmpty ? "pw_full_access" : "pw_start_trial"))

        if let saved = TrainingRun.saved(), !saved.finished {
            games.addArrangedSubview(look.button(TrainingText.text("ct_continue")) { [weak self] in
                guard let self, let router else { return }
                let launch = { [weak self, weak router] in
                    guard let self, let router else { return }
                    router.pushTrainingScreen(CustomGameViewController(game: saved.game, examples: saved.examples, multiplayer: saved.multiplayer, router: router, data: data, resumed: saved))
                }
                if AppPurchases.shared.hasPremium { launch() } else { premium(granted: launch) }
            })
        }
        if store.content.examples.isEmpty {
            examples.addArrangedSubview(look.caption(TrainingText.text("ct_no_examples"), size: 15))
        }
        for example in store.content.examples { examples.addArrangedSubview(exampleCard(example)) }
        if !hasGames { games.addArrangedSubview(look.caption(TrainingText.text("ct_no_games"), size: 15)) }
        for game in store.content.games { games.addArrangedSubview(gameCard(game)) }
        body.layoutIfNeeded()
        for (i, s) in [exampleScroll!, gameScroll!].enumerated() { s.setContentOffset(CGPoint(x: 0, y: max(0, min(offsets[i], s.contentSize.height - s.bounds.height))), animated: false) }
        loaded = true
    }
    private func exampleCard(_ example: TrainingExample) -> UIView {
        let look = trainingAppearance
        let rightToLeft = AppBidi.isRightToLeftLanguage || view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let displayName = example.displayName
        let check = AndroidCheckBox()
        check.isOn = example.enabled
        check.onTintColor = look.accent
        check.accessibilityLabel = TrainingText.format("ct_enabled", displayName)
        check.widthAnchor.constraint(equalToConstant: 48).isActive = true
        check.heightAnchor.constraint(equalToConstant: 48).isActive = true
        check.addAction(UIAction { [weak self] _ in self?.toggle(example) }, for: .valueChanged)
        let source = example.definition.formula
        let hasName = displayName != source
        let formula = look.formulaCaption(source, isTitle: !hasName)
        if rightToLeft {
            formula.textAlignment = .right
            formula.textInsets.width = 6
        }
        let title: UIView = hasName ? look.caption(displayName, size: 17, bold: true, alignment: rightToLeft ? .right : .natural) : formula
        let text = trainingColumn(hasName ? [title, formula] : [formula], spacing: 2)
        var controls: [UIView] = [check, text]
        controls += managementIcons(example: true, id: example.id, name: displayName, width: 48)
        let row = trainingRow(controls)
        row.semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        return card(row, title: title, id: example.id) { [weak self] in self?.toggle(example) }
    }

    private func gameCard(_ game: TrainingGame) -> UIView {
        let look = trainingAppearance
        let play = actionIcon(.trainingPlay, title: "ct_play", color: look.accent) { [weak self] in self?.start(game) }
        let name = look.caption(game.displayName, size: 17, bold: true)
        let statistics = actionIcon(.graph, title: "ct_statistics", width: 40, iconSize: 28) { [weak self] in self?.history(game) }
        let controls: [UIView] = [play, name, statistics] + managementIcons(example: false, id: game.id, name: game.displayName, width: 40)
        let best = store.best(game).map(TrainingFormula.number) ?? (game.mode == 2 ? "—" : "0")
        let value = look.caption(TrainingText.format(game.mode == 2 ? "ct_min_time" : "ct_max_score", best), color: look.accent)
        let reset = look.button(MainText.text("reset_score"), size: 12, height: 36, bordered: false,
                                color: look.secondary) { [weak self] in
            self?.confirm(TrainingText.text("reset_score_confirm"), positive: MainText.text("reset_score")) { [weak self] in
                self?.mutate { $0.recordResets[game.id.uuidString] = Date() }
            }
        }
        let paddedValue = trainingColumn([value], padding: .init(top: 0, leading: 6, bottom: 0, trailing: 0))
        return card(trainingColumn([trainingRow(controls), trainingRow([paddedValue, UIView(), reset])]), title: name, id: game.id) { [weak self] in
            self?.start(game)
        }
    }

    private func managementIcons(example: Bool, id: UUID, name: String, width: CGFloat) -> [UIView] {
        var controls: [UIView] = []
        if showEdit {
            controls.append(actionIcon(.trainingEdit, title: "ct_edit", width: width) { [weak self] in self?.edit(example: example, id: id) })
        }
        if deleting {
            controls.append(actionIcon(.trainingDelete, title: "ct_delete", width: width) { [weak self] in self?.delete(example: example, id: id, name: name) })
        }
        return controls
    }

    private func card(_ content: UIView, title: UIView, id: UUID, action: @escaping () -> Void) -> UIView {
        let card = TrainingListCard(content: content, title: title, look: trainingAppearance, action: action)
        card.accessibilityIdentifier = id.uuidString
        card.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:))))
        return card
    }

    private func mutate(_ update: (inout TrainingStore.Document) -> Void) { do { try store.change(update); reload() } catch { showError(error) } }
    private func toggle(_ e: TrainingExample) { mutate { d in if let i = d.examples.firstIndex(where: { $0.id == e.id }) { d.examples[i].enabled.toggle() } } }
    private func edit(example: Bool, id: UUID? = nil) {
        guard let router else { return }
        if example { router.pushTrainingScreen(TrainingExampleEditor(example: store.content.examples.first { $0.id == id } ?? TrainingExample(), router: router, data: data)) }
        else { router.pushTrainingScreen(TrainingGameEditor(game: store.content.games.first { $0.id == id } ?? TrainingGame(), router: router, data: data)) }
    }
    private func delete(example: Bool, id: UUID, name: String) {
        confirm(TrainingText.format("ct_confirm_delete", name), positive: TrainingText.text("ct_delete")) { [weak self] in self?.mutate { if example { $0.examples.removeAll { $0.id == id } } else { $0.games.removeAll { $0.id == id } } } }
    }
    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let id = UUID(uuidString: gesture.view?.accessibilityIdentifier ?? "") else { return }
        let example = store.content.examples.first { $0.id == id }
        let game = store.content.games.first { $0.id == id }
        guard let name = example?.displayName ?? game?.displayName else { return }
        let actions = ["ct_edit", "ct_delete", "ct_duplicate", "ct_statistics"]
        trainingChoices(title: name, items: actions.map { (TrainingText.text($0), nil) }) { [weak self] choice in
            guard let self else { return }
            switch choice {
            case 0: edit(example: example != nil, id: id)
            case 1: delete(example: example != nil, id: id, name: name)
            case 2: duplicate(example: example != nil, id: id)
            default:
                if let game { history(game) }
                if let example, let router {
                    router.pushTrainingScreen(StatisticsViewController(filter: .customFormula(example.persistentID), section: 2,
                                                                       input: settings.gameInputMode, router: router, data: data))
                }
            }
        }
    }
    private func duplicate(example: Bool, id: UUID) {
        mutate { d in
            if example, var copy = d.examples.first(where: { $0.id == id }) { copy.id = UUID(); copy.name = String(TrainingText.format("ct_copy_name", copy.name).prefix(80)); d.examples.append(copy) }
            if !example, var copy = d.games.first(where: { $0.id == id }) { copy.id = UUID(); copy.name = String(TrainingText.format("ct_copy_name", copy.name).prefix(80)); d.games.append(copy) }
        }
    }
    private func premium(granted: (() -> Void)? = nil) { AppPurchases.shared.present(from: self, data: data, granted: granted) }
    private func launch(_ game: TrainingGame, multiplayer: Bool) {
        guard !starting, let router else { return }
        let pool = store.content.examples.filter(\.enabled)
        guard !pool.isEmpty else { message(TrainingText.text("ct_no_selection")); return }
        starting = true
        Task { [weak self] in
            defer { self?.starting = false }
            do {
                try await Task.detached { for e in pool { _ = try e.definition.generate(level: game.startLevel) } }.value
                guard let self, view.window != nil else { return }
                let run = { [weak self, weak router] in
                    guard let self, let router else { return }
                    router.pushTrainingScreen(CustomGameViewController(game: game, examples: pool, multiplayer: multiplayer, router: router, data: data))
                }
                if AppPurchases.shared.hasPremium { run() } else { premium(granted: run) }
            } catch { self?.message(error.localizedDescription) }
        }
    }
    private func start(_ game: TrainingGame) { var game = game; game.startLevel = startLevel; game.input = settings.gameInputMode?.rawValue ?? 0; launch(game, multiplayer: false) }
    private func startMultiplayer() {
        var g = TrainingGame(); g.name = TrainingText.text("ct_two_players"); g.mode = 3; g.startLevel = startLevel; g.perLevel = 10000; g.hints = 0; g.skips = 0; g.hintsPerLevel = 0; g.skipsPerLevel = 0; g.input = settings.gameInputMode?.rawValue ?? 0
        launch(g, multiplayer: true)
    }
    private func history(_ game: TrainingGame) {
        presentTrainingGameStatistics(game, from: self, onClear: { [weak self] in self?.reload() })
    }
}


private final class TrainingListCard: UIControl {
    private let look: TrainingAppearance
    private var hovering = false

    init(content: UIView, title: UIView, look: TrainingAppearance, action: @escaping () -> Void) {
        self.look = look
        super.init(frame: .zero)
        backgroundColor = look.surface
        layer.cornerRadius = 12
        layer.borderWidth = 1
        layer.borderColor = look.divider.cgColor
        pinTrainingContent(trainingColumn([content], padding: .init(top: 2, leading: 4, bottom: 2, trailing: 4)), in: self)
        addAction(UIAction { _ in action() }, for: .touchUpInside)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(updateHover(_:))))
        title.isAccessibilityElement = true
        title.accessibilityTraits.insert(.button)
        title.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: title.accessibilityLabel ?? (title as? UILabel)?.text ?? "") { _ in action(); return true }
        ]
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { updateHighlight() }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        isHighlighted = true
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        isHighlighted = bounds.contains(touch.location(in: self))
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        isHighlighted = false
    }

    override func cancelTracking(with event: UIEvent?) {
        isHighlighted = false
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        var view: UIView? = hit
        while let candidate = view, candidate !== self {
            if candidate is UIControl { return hit }
            view = candidate.superview
        }
        return self
    }

    @objc private func updateHover(_ gesture: UIHoverGestureRecognizer) {
        hovering = gesture.state == .began || gesture.state == .changed
        updateHighlight()
    }

    private func updateHighlight() {
        let highlighted = isHighlighted || hovering
        backgroundColor = highlighted ? look.accent.withAlphaComponent(0.22) : look.surface
    }
}
