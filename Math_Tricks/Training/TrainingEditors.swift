import UIKit
import CoreText

final class TrainingExampleEditor: TrainingScreen, AppBackHandling, UITextFieldDelegate {
    private static let showFunctionsKey = "training.show_functions"
    private static let helpFunctions = try! NSRegularExpression(
        pattern: #"\b(min|max|abs|floor|ceil|round|pow|sqrt|root)\(\s*[xyn]\s*(,\s*[xyn]\s*)?\)"#)
    private var example: TrainingExample
    private let original: TrainingExample
    private let editorRow = AppDuoSplitView()
    private let primaryColumn = trainingColumn()
    private let formulaColumn = trainingColumn()
    private let previewSection = trainingColumn()
    private let formulaSection = trainingColumn()
    private let operandSection = trainingColumn()
    private let operators = trainingColumn(spacing: 3)
    private var formulaScroll: AppScrollView!
    private var primaryScroll: AppScrollView!
    private var keyboardLimit: NSLayoutConstraint!
    private var operandScroll: AppScrollView!
    private var templateButton: TrainingControl!
    private var restingFormulaRange: NSRange?
    private var capturedFormulaText = ""
    private var showFunctions = UserDefaults.standard.bool(forKey: TrainingExampleEditor.showFunctionsKey)
    private var wide = false
    private var name: UITextField!
    private var previewLevel = 1
    private var previewLevelButton: TrainingControl!
    private var formula: TrainingFormulaField!
    private var operandFields: [[UITextField]] = []
    private let operandHost = UIStackView(), operandTabs = UIStackView()
    private weak var operandTabToReveal: UIView?
    private var previewFormulas: [TrainingFormulaField] = []
    private var previewError: UILabel!
    private var previewStrip: AppScrollView!
    private var errorScroll: AppScrollView!
    private var operand = 0
    private var previewTask: Task<Void, Never>?
    private var previewGeneration = 0
    private var saveButton: AppButton!
    private var saving = false
    init(example: TrainingExample, router: AppRouter, data: AppDataStore) {
        self.example = example; original = example
        super.init(title: TrainingText.text("ct_add_example"), router: router, data: data)
    }
    required init?(coder: NSCoder) { fatalError() }
    isolated deinit { previewTask?.cancel() }
    override func buildContent() {
        view.accessibilityIdentifier = "screen.customExampleEditor"
        body.backgroundColor = trainingAppearance.editorBackground
        name = trainingAppearance.field("ct_name", example.name)
        name.delegate = self
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.replaceTitle(with: name)
        saveButton = button(TrainingText.text("ct_save")) { [weak self] in self?.save() }
        saveButton.label.role = .detail
        saveButton.setContentInsets(.init(top: 4, left: 10, bottom: 4, right: 10), minimumHeight: 48)
        saveButton.setContentHuggingPriority(.required, for: .horizontal)
        saveButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        header.setAccessoryView(saveButton)

        buildPreviewPanel()
        buildFormulaPanel()
        operandSection.addArrangedSubview(sectionTitle("ct_operands"))
        operandTabs.axis = .horizontal
        operandScroll = trainingScroll(operandTabs, horizontal: true)
        operandScroll.heightAnchor.constraint(equalToConstant: 48).isActive = true
        operandSection.addArrangedSubview(operandScroll)
        operandHost.axis = .vertical
        operandSection.addArrangedSubview(operandHost)
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let gesture = UISwipeGestureRecognizer(target: self, action: #selector(swipeOperand(_:)))
            gesture.direction = direction
            gesture.cancelsTouchesInView = false
            operandHost.addGestureRecognizer(gesture)
        }
        formulaScroll = trainingScroll(formulaColumn)
        primaryScroll = trainingScroll(primaryColumn)
        editorRow.spacing = 12
        editorRow.distribution = .fillEqually
        editorRow.addArrangedSubview(formulaScroll)
        editorRow.addArrangedSubview(primaryScroll)
        keyboardLimit = pinEditorContent(trainingColumn([editorRow], padding: .init(top: 8, leading: 8, bottom: 8, trailing: 8)))
        arrangeEditor(wide: false)
        renderOperands()
        updateFormulaTypography()
        refreshPreview()
    }

    override func update(_ progress: ProgressState?) {
        updateFormulaTypography()
    }

    private func updateFormulaTypography() {
        guard let formula else { return }
        let look = trainingAppearance
        let inputSize = look.font(24, traits: traitCollection).pointSize
        let previewSize = look.font(22, traits: traitCollection).pointSize
        formula.fitEditableWidth(using: .monospacedSystemFont(ofSize: inputSize, weight: .regular), color: look.text)
        let previewFont = UIFont.monospacedSystemFont(ofSize: previewSize, weight: .regular)
        previewFormulas.forEach { $0.setReadOnlyFont(previewFont, color: look.text) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let keyboardLimit, let formulaScroll, let primaryScroll else { return }
        let horizontal = view.bounds.width > view.bounds.height
        let innerDisplay = AppDuoGameArrangement.canUse(in: body)
        let keyboardPriority: UILayoutPriority = innerDisplay ? .defaultLow : .init(999)
        if keyboardLimit.priority != keyboardPriority { keyboardLimit.priority = keyboardPriority }
        let axis: NSLayoutConstraint.Axis = horizontal ? .horizontal : .vertical
        if editorRow.axis != axis { editorRow.axis = axis }
        editorRow.synchronizeArrangement()
        let separateFormula = horizontal || innerDisplay
        if separateFormula != wide { arrangeEditor(wide: separateFormula) }
        let field = ([name!, formula!] + operandFields.flatMap { $0 }).first(where: \.isFirstResponder)
        for scroll in [formulaScroll, primaryScroll] {
            updateEditorScroll(scroll, forKeyboard: innerDisplay, activeField: field)
        }
        if let tab = operandTabToReveal, operandScroll.bounds.width > 0, tab.bounds.width > 0 {
            operandTabToReveal = nil
            operandScroll.scrollRectToVisible(operandScroll.convert(tab.bounds, from: tab), animated: false)
        }
    }

    private func arrangeEditor(wide: Bool) {
        self.wide = wide
        [previewSection, formulaSection, operandSection].forEach { $0.removeFromSuperview() }
        primaryColumn.addArrangedSubview(previewSection)
        (wide ? formulaColumn : primaryColumn).addArrangedSubview(formulaSection)
        primaryColumn.addArrangedSubview(operandSection)
        formulaScroll.isHidden = !wide
    }

    private func sectionTitle(_ key: String) -> UIView {
        let title = trainingAppearance.caption(TrainingText.text(key), size: 16, bold: true)
        title.accessibilityTraits.insert(.header)
        title.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        return trainingColumn([title], padding: .init(top: 0, leading: 8, bottom: 0, trailing: 0))
    }

    private func buildPreviewPanel() {
        let look = trainingAppearance
        let title = sectionTitle("ct_preview")
        let refreshIcon = UIImage(named: "ic_training_refresh")
        let refresh = look.button("", height: 40, icon: refreshIcon, bordered: false) { [weak self] in self?.refreshPreview() }
        refresh.accessibilityLabel = TrainingText.text("ct_refresh")
        refresh.widthAnchor.constraint(equalToConstant: 40).isActive = true

        previewLevelButton = look.button(TrainingText.format("ct_level", previewLevel), size: 14, bordered: false) { [weak self] in
            guard let self else { return }
            self.trainingNumberDialog(title: TrainingText.text("ct_preview_level"), fieldKey: "ct_preview_level",
                                      value: self.previewLevel, range: 1...1000000) { [weak self] in self?.setPreviewLevel($0) }
        }
        previewLevelButton.setContentHuggingPriority(.required, for: .horizontal)
        let arrows = [(-1, AppIcon.previous), (1, AppIcon.next)].map { amount, icon in
            let arrow = look.button("", icon: trainingIcon(icon, size: 18), bordered: false) { [weak self] in self?.changePreviewLevel(amount) }
            arrow.accessibilityLabel = TrainingText.text("ct_preview_level") + (amount < 0 ? " −" : " +")
            arrow.widthAnchor.constraint(equalToConstant: 28).isActive = true
            return arrow
        }
        let controls = trainingRow([arrows[0], previewLevelButton, arrows[1]])
        let heading = trainingRow([title, controls, refresh])
        heading.setCustomSpacing(8, after: controls)
        previewSection.addArrangedSubview(heading)

        previewFormulas = (0..<3).map { _ in
            let field = TrainingFormulaField.readOnly(size: 22, color: look.text, verticalInset: 2)
            field.textAlignment = .left
            field.setReadOnlyText(TrainingText.text("ct_loading"))
            return field
        }
        let preview = trainingColumn(previewFormulas)
        preview.distribution = .fillEqually
        preview.accessibilityIdentifier = "training.preview"
        preview.translatesAutoresizingMaskIntoConstraints = false
        let previewContent = UIView()
        previewContent.addSubview(preview)
        previewStrip = trainingScroll(previewContent, horizontal: true)
        previewStrip.semanticContentAttribute = .forceLeftToRight
        let fitPreviewWidth = previewContent.widthAnchor.constraint(equalTo: preview.widthAnchor)
        fitPreviewWidth.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            previewContent.widthAnchor.constraint(greaterThanOrEqualTo: previewStrip.frameLayoutGuide.widthAnchor),
            preview.leftAnchor.constraint(equalTo: previewContent.leftAnchor),
            preview.rightAnchor.constraint(lessThanOrEqualTo: previewContent.rightAnchor),
            preview.topAnchor.constraint(equalTo: previewContent.topAnchor),
            preview.bottomAnchor.constraint(equalTo: previewContent.bottomAnchor),
            fitPreviewWidth
        ])
        previewError = look.caption("", size: 14, color: look.secondary)
        errorScroll = trainingScroll(previewError)
        errorScroll.showsVerticalScrollIndicator = true
        errorScroll.isHidden = true

        let examples = UIView()
        let minimumHeight: CGFloat = 94
        examples.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight).isActive = true
        let preferredHeight = examples.heightAnchor.constraint(equalToConstant: minimumHeight)
        preferredHeight.priority = .defaultLow
        preferredHeight.isActive = true
        pinTrainingContent(previewStrip, in: examples)
        pinTrainingContent(errorScroll, in: examples)
        previewSection.addArrangedSubview(look.panel(examples, padding: .init(top: 2, leading: 4, bottom: 2, trailing: 4)))
    }

    private func buildFormulaPanel() {
        let look = trainingAppearance
        formula = TrainingFormulaField()
        capturedFormulaText = editNotation(example.definition.formula)
        look.configure(formula, key: "ct_formula", value: capturedFormulaText, size: 24)
        formula.showsFunctions = showFunctions
        formula.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        formula.heightAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
        formula.returnKeyType = .done
        formula.delegate = self
        formula.addTarget(self, action: #selector(changed), for: .editingChanged)
        let template = outlinedKey(TrainingText.text("ct_template_short"), size: 12) { [weak self] in self?.templates() }
        templateButton = template
        let history = outlinedKey(TrainingText.text("ct_history"), size: 12) { [weak self] in self?.history() }
        for button in [history, template] {
            button.configuration?.contentInsets.leading = 8
            button.configuration?.contentInsets.trailing = 8
        }
        let clearButton = look.button("", icon: trainingIcon(.trainingDelete, size: 26), bordered: false) { [weak self] in
            self?.updateFormula("", caret: 0)
        }
        clearButton.accessibilityLabel = TrainingText.text("ct_clear_formula")
        clearButton.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let toggle = UISwitch()
        toggle.isOn = showFunctions
        toggle.onTintColor = look.accent
        toggle.accessibilityLabel = TrainingText.text("ct_show_functions")
        toggle.addAction(UIAction { [weak self, weak toggle] _ in
            guard let toggle else { return }
            self?.setShowFunctions(toggle.isOn)
        }, for: .valueChanged)
        let toggleLabel = look.caption(TrainingText.text("ct_show_functions"), size: 12)
        toggleLabel.isAccessibilityElement = false
        let toggleRow = trainingRow([toggle, toggleLabel], spacing: 4)
        let actions = trainingRow([toggleRow, clearButton, history, template], spacing: 4)
        actions.semanticContentAttribute = .forceLeftToRight

        let digits = [["7", "8", "9"], ["4", "5", "6"], ["1", "2", "3"], [".", "0", "⌫"], ["←", "↘", "→"]]
        let symbols = ["←": "arrow.left", "↘": "arrow.down.right", "→": "arrow.right", "⌫": "delete.left"]
        let numberPad = trainingColumn(digits.map { line in
            trainingRow(line.map { key in
                let icon = symbols[key].flatMap {
                    UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: key == "⌫" ? 17 : 14, weight: .medium))
                }
                let button = outlinedKey(icon == nil ? key : "", size: 16, height: 38, icon: icon) { [weak self] in self?.numberKey(key) }
                if let label = ["←": "ct_cursor_left", "↘": "ct_exit_math_term", "→": "ct_cursor_right"][key] {
                    button.accessibilityLabel = TrainingText.text(label)
                } else if key == "⌫" {
                    button.accessibilityLabel = CatalogText.ui("backspace")
                }
                return button
            }, spacing: 2, equal: true)
        }, spacing: 2)
        let keyboard = trainingRow([numberPad, operators], spacing: 6, alignment: .top)
        AppBidi.math(keyboard)
        numberPad.widthAnchor.constraint(equalTo: keyboard.widthAnchor, multiplier: 0.35).isActive = true

        let form = trainingColumn([formula, actions, keyboard], spacing: 8)
        formulaSection.addArrangedSubview(sectionTitle("ct_formula"))
        formulaSection.addArrangedSubview(look.panel(form, padding: .init(top: 4, leading: 4, bottom: 4, trailing: 4)))
    }

    private func setShowFunctions(_ enabled: Bool) {
        let (displayed, selection) = TrainingFormula.editorNotation(formula.text ?? "", showingFunctions: enabled,
                                                                    selection: formulaSelection)
        capture()
        showFunctions = enabled
        UserDefaults.standard.set(enabled, forKey: Self.showFunctionsKey)
        formula.showsFunctions = enabled
        showCapturedFormula(displayed)
        formula.applyNotation()
        setFormulaSelection(selection)
        rebuildOperators()
    }

    private func outlinedKey(_ title: String, size: CGFloat, height: CGFloat = 48, icon: UIImage? = nil,
                             action: @escaping () -> Void) -> TrainingControl {
        let look = trainingAppearance
        let key = look.button(title, size: size, height: height, icon: icon, border: look.secondary.withAlphaComponent(115 / 255), action: action)
        key.titleLabel?.adjustsFontSizeToFitWidth = true
        key.titleLabel?.minimumScaleFactor = 0.75
        return key
    }

    private func rebuildOperators() {
        clear(operators)
        let ops = ["+", "−", "×", "÷", "ⓘ", "xⁿ", "(", ")", "√", "ⁿ√", ","]
        let functionLabels = ["xⁿ": "pow", "√": "sqrt", "ⁿ√": "root"]
        let variables = example.definition.operands.indices.map { String(TrainingDefinition.symbols[$0]) }
        let functions = ["min", "max", "abs", "floor", "ceil", "round"]
        let keys = ops + functions + variables
        for start in stride(from: 0, to: keys.count, by: 5) {
            var buttons: [UIView] = keys[start..<min(start + 5, keys.count)].map { symbol in
                let label = showFunctions ? (functionLabels[symbol] ?? symbol) : symbol
                let size: CGFloat = symbol == "ⓘ" ? 17 : functions.contains(symbol) ? 12 : 14
                let button = outlinedKey(label, size: size) { [weak self] in self?.operationKey(symbol) }
                if symbol == "ⓘ" {
                    button.accessibilityLabel = TrainingText.text("ct_formula_help_title")
                    button.setColors(text: trainingAppearance.accent, fill: trainingAppearance.accent.withAlphaComponent(0.11))
                }
                if let function = functionLabels[symbol] ?? (functions.contains(symbol) ? symbol : nil) {
                    button.accessibilityIdentifier = "training.function.\(function)"
                    button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(showFunctionTip(_:))))
                }
                return button
            }
            while buttons.count < 5 { buttons.append(UIView()) }
            operators.addArrangedSubview(trainingRow(buttons, spacing: 3, equal: true))
        }
    }

    @objc private func showFunctionTip(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, presentedViewController == nil,
              let identifier = press.view?.accessibilityIdentifier,
              let function = identifier.split(separator: ".").last else { return }
        let dialog = AppDialogViewController(title: String(function), message: TrainingText.text("ct_function_tip_\(function)"),
                                             actions: [.init(title: MainText.text("ok"), handler: {})],
                                             data: data, actionLayout: .footer)
        view.endEditing(true)
        present(dialog, animated: false)
    }

    private func renderOperands() {
        clear(operandTabs)
        clear(operandHost)
        operandFields = []
        operand = max(0, min(operand, example.definition.operands.count - 1))
        let look = trainingAppearance
        let tabs = trainingRow([])
        look.frame(tabs, corners: [.layerMinXMinYCorner, .layerMaxXMinYCorner])
        var activeTab: UIView?
        for (index, value) in example.definition.operands.enumerated() {
            let tab = look.button(String(TrainingDefinition.symbols[index]), bordered: false) { [weak self] in
                guard let self else { return }
                selectOperand(index)
            }
            tab.widthAnchor.constraint(equalToConstant: 52).isActive = true
            if index == operand {
                activeTab = tab
                tab.setColors(text: look.accent, fill: look.accent.withAlphaComponent(35 / 255))
                tab.accessibilityTraits.insert(.selected)
            }
            if index > 0 {
                let separator = UIView()
                separator.backgroundColor = look.divider
                separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
                tabs.addArrangedSubview(separator)
            }
            tabs.addArrangedSubview(tab)

            let fieldKeys = ["ct_operand_min", "ct_operand_max", "ct_operand_step", "ct_transform"]
            let fields = zip(fieldKeys, [value.min, value.max, value.step, value.transform]).map { key, value in
                let field = look.field(key, value, size: 14)
                field.addTarget(self, action: #selector(hideFormulaCaret), for: .editingDidBegin)
                field.addTarget(self, action: #selector(changed), for: .editingChanged)
                return field
            }
            operandFields.append(fields)
            let columns = zip(fieldKeys, fields).map { key, field in
                trainingColumn([look.caption(TrainingText.text(key), size: 11), field], spacing: 4)
            }
            let rows = trainingColumn([
                trainingRow(Array(columns.prefix(2)), spacing: 6, equal: true, alignment: .bottom),
                trainingRow(Array(columns.suffix(2)), spacing: 6, equal: true, alignment: .bottom)
            ], spacing: 6)
            let page = look.panel(rows, corners: [.layerMinXMaxYCorner, .layerMaxXMaxYCorner])
            if index == operand { operandHost.addArrangedSubview(page) }
        }
        operandTabs.addArrangedSubview(tabs)
        if example.definition.operands.count < TrainingDefinition.symbols.count {
            let add = look.button("+", size: 22, bordered: false, color: look.accent) { [weak self] in
                guard let self else { return }
                capture()
                example.definition.operands.append(TrainingOperand())
                operand = example.definition.operands.count - 1
                renderOperands()
                refreshPreview()
            }
            add.widthAnchor.constraint(equalToConstant: 48).isActive = true
            add.accessibilityLabel = TrainingText.text("ct_add_operand")
            operandTabs.addArrangedSubview(add)
        }
        if example.definition.operands.count > 1 {
            let delete = look.button("", icon: trainingIcon(.trainingDelete, size: 26), bordered: false) { [weak self] in
                guard let self else { return }
                let index = example.definition.operands.count - 1
                let name = TrainingText.format("ct_operand", String(TrainingDefinition.symbols[index]))
                confirm(TrainingText.format("ct_confirm_delete", name), positive: TrainingText.text("ct_delete")) { [weak self] in
                    guard let self else { return }
                    capture()
                    example.definition.operands.removeLast()
                    renderOperands()
                    refreshPreview()
                }
            }
            delete.widthAnchor.constraint(equalToConstant: 48).isActive = true
            delete.accessibilityLabel = TrainingText.text("ct_delete")
            operandTabs.addArrangedSubview(delete)
        }
        rebuildOperators()
        operandTabToReveal = activeTab
        view.setNeedsLayout()
    }

    private func selectOperand(_ index: Int) {
        guard example.definition.operands.indices.contains(index), operand != index else { return }
        capture()
        view.endEditing(true)
        operand = index
        renderOperands()
    }

    @objc private func swipeOperand(_ gesture: UISwipeGestureRecognizer) {
        let forward = gesture.direction == (view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left)
        selectOperand(operand + (forward ? 1 : -1))
    }

    private func numberKey(_ key: String) {
        let source = formula.text ?? ""
        let selection = formulaSelection
        switch key {
        case "←", "→": moveFormulaCaret(forward: key == "→")
        case "↘": exitMathTerm()
        case "⌫":
            let text = source as NSString
            if selection.length > 0 {
                deleteFormulaInput(selection)
            } else if selection.location > 0 {
                let previous = text.rangeOfComposedCharacterSequence(at: selection.location - 1)
                deleteFormulaInput(previous)
            }
        default: replaceFormulaSelection(with: key)
        }
    }

    private func moveFormulaCaret(forward: Bool) {
        let selection = formulaSelection
        let position = forward ? NSMaxRange(selection) : selection.location
        if !showFunctions && selection.length == 0 {
            if let destination = formula.rootCaretBoundary(at: position, forward: forward) {
                setFormulaCaret(destination)
                return
            }
            if forward, let power = formula.activePower(at: position), position == NSMaxRange(power.contents) {
                exitMathTerm()
                return
            }
        }
        let text = (formula.text ?? "") as NSString
        let next = forward ? position : position - 1
        guard next >= 0 && next < text.length else { return }
        let character = text.rangeOfComposedCharacterSequence(at: next)
        setFormulaCaret(forward ? NSMaxRange(character) : character.location)
    }

    private func deleteFormulaInput(_ range: NSRange) {
        let selection = formulaSelection
        if selection.length == 0, NSMaxRange(range) == selection.location,
           let root = formula.mathTerms.last(where: { $0.kind == .root && $0.contents.location == selection.location }) {
            let value = (formula.text ?? "") as NSString
            replaceFormulaSelection(with: value.substring(with: root.contents), caret: 0, selection: root.fullRange)
            return
        }

        var removal = range
        for term in formula.mathTerms.reversed() {
            let inside = NSIntersectionRange(removal, term.contents).length
            let crossingSyntax = NSIntersectionRange(removal, term.fullRange).length > inside
            let removingEntireContents = inside > 0 && inside == term.contents.length
            if crossingSyntax || removingEntireContents {
                removal = NSUnionRange(removal, term.fullRange)
            }
        }
        replaceFormulaSelection(with: "", selection: removal)
    }

    private func operationKey(_ key: String) {
        switch key {
        case "ⓘ": showFormulaHelp()
        case "xⁿ": insertPower()
        case "√": insertRoot(2)
        case "min", "max", "round": insertFunction(key, binary: true)
        case "abs", "floor", "ceil": insertFunction(key, binary: false)
        case "ⁿ√":
            let selection = formulaSelection
            trainingNumberDialog(title: "ⁿ√", fieldKey: "ct_formula", value: 3, range: 2...12) { [weak self] degree in
                guard let self else { return }
                insertRoot(degree, selection: selection)
            }
        default: replaceFormulaSelection(with: key)
        }
    }

    private func insertPower() {
        let selection = formulaSelection
        let source = (formula.text ?? "") as NSString
        let selected = source.substring(with: selection)
        if showFunctions {
            if selection.length == 0 {
                let candidate = source.replacingCharacters(in: selection, with: "^()")
                if let notation = TrainingFormula.functionNotation(candidate, insertingAt: selection.location), let caret = notation.caret {
                    updateFormula(notation.text, caret: caret)
                    return
                }
            }
            insertFunction("pow", binary: true)
        } else {
            let base = selected.isEmpty ? "" : "(" + selected + ")"
            replaceFormulaSelection(with: base + "^()", caret: base.utf16.count + 2, selection: selection)
        }
    }

    private func insertFunction(_ name: String, binary: Bool) {
        let selection = formulaSelection
        let argument = ((formula.text ?? "") as NSString).substring(with: selection)
        let prefix = name + "(" + argument
        let suffix = binary ? ",)" : ")"
        let caret = prefix.utf16.count + (binary && !argument.isEmpty ? 1 : 0)
        replaceFormulaSelection(with: prefix + suffix, caret: caret, selection: selection)
    }

    private var formulaSelection: NSRange {
        let end = (formula.text ?? "").utf16.count
        guard let selection = formula.selectedTextRange, formula.isFirstResponder else {
            let saved = restingFormulaRange ?? NSRange(location: end, length: 0)
            return NSMaxRange(saved) <= end ? saved : NSRange(location: end, length: 0)
        }
        return NSRange(location: formula.offset(from: formula.beginningOfDocument, to: selection.start),
                       length: formula.offset(from: selection.start, to: selection.end))
    }

    func textFieldDidChangeSelection(_ textField: UITextField) {
        if textField === formula && textField.isFirstResponder {
            restingFormulaRange = formulaSelection
            formula.setNeedsLayout()
        }
    }

    private func setFormulaCaret(_ location: Int) {
        setFormulaSelection(NSRange(location: location, length: 0))
    }

    private func setFormulaSelection(_ selection: NSRange) {
        let end = (formula.text ?? "").utf16.count
        let start = min(end, max(0, selection.location))
        let finish = min(end, start + selection.length)
        restingFormulaRange = NSRange(location: start, length: finish - start)
        if start == finish { formula.showKeypadCaret(at: start) }
        else { formula.hideKeypadCaret() }
        guard let first = formula.position(from: formula.beginningOfDocument, offset: start),
              let last = formula.position(from: formula.beginningOfDocument, offset: finish) else { return }
        formula.selectedTextRange = formula.textRange(from: first, to: last)
    }

    private func replaceFormulaSelection(with value: String, caret: Int? = nil, selection: NSRange? = nil) {
        let range = selection ?? formulaSelection
        let source = (formula.text ?? "") as NSString
        guard NSMaxRange(range) <= source.length else { return }
        updateFormula(source.replacingCharacters(in: range, with: value),
                      caret: range.location + (caret ?? value.utf16.count))
    }

    private func updateFormula(_ value: String, caret: Int) {
        guard canEnterFormula(value) else { return }
        formula.text = value
        setFormulaCaret(caret)
        changed()
    }

    private func canEnterFormula(_ value: String) -> Bool {
        let limit = TrainingFormula.maximumLength
        let previous = formula.text ?? ""
        guard value.utf16.count <= limit || value.utf16.count < previous.utf16.count else { return false }
        let length = TrainingFormula.sourceNotation(value).utf16.count
        return length <= limit || length < TrainingFormula.sourceNotation(previous).utf16.count
    }

    private func insertRoot(_ degree: Int, selection: NSRange? = nil) {
        let range = selection ?? formulaSelection
        let source = (formula.text ?? "") as NSString
        guard NSMaxRange(range) <= source.length else { return }
        let prefix = showFunctions ? (degree == 2 ? "sqrt(" : "root(") : TrainingFormula.rootPrefix(degree)
        let contents = source.substring(with: range)
        let suffix = showFunctions && degree != 2 ? ",\(degree))" : ")"
        replaceFormulaSelection(with: prefix + contents + suffix, caret: (prefix + contents).utf16.count, selection: range)
    }

    private func exitMathTerm() {
        let source = (formula.text ?? "") as NSString
        let caret = formulaSelection.location
        guard let term = formula.mathTerms.last(where: { $0.containsCaret(at: caret) }) else {
            setFormulaCaret(source.length)
            return
        }
        if term.kind == .power, term.leadingSyntax.length == 1 {
            replaceFormulaSelection(with: "(" + source.substring(with: term.contents) + ")", selection: term.contents)
        } else {
            setFormulaCaret(NSMaxRange(term.fullRange))
        }
    }

    private func showFormulaHelp() {
        view.endEditing(true)
        let look = trainingAppearance
        let dialog = AppDialogViewController(title: TrainingText.text("ct_formula_help_title"), message: "",
                                             actions: [.init(title: MainText.text("ok"), handler: {})],
                                             data: data, actionLayout: .footer, contentPadding: 20)
        let parts = TrainingText.text("ct_formula_help").components(separatedBy: "\n\n")
        let sections = parts.enumerated().map { index, part in
            var lines = part.components(separatedBy: "\n")
            if index == parts.count - 1 { lines.append("pow(x, n)   sqrt(x)   root(x, n)") }
            let title = look.caption(lines.first ?? "", size: 16, bold: true)
            title.accessibilityTraits.insert(.header)
            title.setContentCompressionResistancePriority(.required, for: .vertical)
            let paragraphs = lines.dropFirst().map { line in
                formulaHelpParagraph(line) { [weak self, weak dialog] function, binary in
                    dialog?.dismiss(animated: false) {
                        guard let self else { return }
                        switch function {
                        case "pow": self.insertPower()
                        case "sqrt": self.insertRoot(2)
                        case "root": self.insertRoot(3)
                        default: self.insertFunction(function, binary: binary)
                        }
                    }
                }
            }
            return look.panel(trainingColumn([title] + paragraphs, spacing: 8))
        }
        dialog.setTrainingContent(trainingColumn(sections, spacing: 8))
        present(dialog, animated: false)
    }

    private func formulaHelpParagraph(_ line: String, insert: @escaping (String, Bool) -> Void) -> UIView {
        let look = trainingAppearance
        let text = AppBidi.mixed(line)
        let spacing = NSMutableParagraphStyle()
        spacing.lineSpacing = 2
        let styled = NSMutableAttributedString(string: text, attributes: [
            .font: look.font(14), .foregroundColor: look.text, .paragraphStyle: spacing
        ])
        let matches = Self.helpFunctions.matches(in: text, range: NSRange(location: 0, length: styled.length))
        guard !matches.isEmpty else {
            let label = look.caption(line, size: 14)
            label.attributedText = styled
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            return label
        }
        for match in matches {
            let function = (text as NSString).substring(with: match.range(at: 1))
            let arity = match.range(at: 2).location == NSNotFound ? 1 : 2
            if let link = URL(string: "training-function://\(function)/\(arity)") {
                styled.addAttribute(.link, value: link, range: match.range)
            }
        }
        return FormulaHelpTextView(styled, linkColor: look.accent, insert: insert)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === formula {
            restingFormulaRange = formulaSelection
            formula.hideKeypadCaret()
        }
        textField.resignFirstResponder()
        return false
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if textField !== formula { formula.hideKeypadCaret() }
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        if textField === formula, string.isEmpty, range.length > 0, textField.markedTextRange == nil {
            deleteFormulaInput(range)
            return false
        }
        let text = (textField.text ?? "") as NSString
        if textField === formula { return canEnterFormula(text.replacingCharacters(in: range, with: string)) }
        return text.length - range.length + string.utf16.count <= 80
    }

    private func showCapturedFormula(_ value: String) {
        capturedFormulaText = value
        formula.text = value
    }

    private func capture() {
        example.name = name.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let displayedFormula = formula.text ?? ""
        if displayedFormula != capturedFormulaText {
            example.definition.formula = TrainingFormula.sourceNotation(displayedFormula)
            capturedFormulaText = displayedFormula
        }
        for (i, f) in operandFields.enumerated() where i < example.definition.operands.count {
            example.definition.operands[i] = TrainingOperand(min: f[0].text ?? "", max: f[1].text ?? "", step: f[2].text ?? "", transform: f[3].text ?? "")
        }
    }
    private func changePreviewLevel(_ delta: Int) {
        setPreviewLevel(max(1, min(1000000, previewLevel + delta)))
    }
    private func setPreviewLevel(_ level: Int) {
        previewLevel = level
        previewLevelButton.setCaption(TrainingText.format("ct_level", level))
        refreshPreview()
    }
    @objc private func hideFormulaCaret() { formula.hideKeypadCaret() }
    @objc private func changed() { refreshPreview(debounce: true) }
    private func refreshPreview(debounce: Bool = false) {
        formula.applyNotation()
        capture(); previewTask?.cancel(); previewGeneration += 1
        let token = previewGeneration, definition = example.definition, level = previewLevel
        previewTask = Task { [weak self] in
            if debounce { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard !Task.isCancelled else { return }
            do {
                let examples = try await Task.detached { try (0..<3).map { _ in
                    let example = try definition.generate(level: level)
                    return example.expression.trimmingCharacters(in: .whitespacesAndNewlines) + "=" + TrainingFormula.number(example.answer)
                } }.value
                guard let self, !Task.isCancelled, token == previewGeneration else { return }
                for (field, example) in zip(previewFormulas, examples) { field.setReadOnlyText(example) }
                previewStrip.isHidden = false
                errorScroll.isHidden = true
            } catch {
                guard let self, !Task.isCancelled, token == previewGeneration else { return }
                previewError.text = TrainingText.format("ct_preview_error", error.localizedDescription)
                previewStrip.isHidden = true
                errorScroll.isHidden = false
                errorScroll.setContentOffset(.zero, animated: false)
            }
        }
    }
    private func templates() {
        guard templateButton.isEnabled else { return }
        view.endEditing(true)
        templateButton.isEnabled = false
        templateButton.configuration?.showsActivityIndicator = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try TrainingDefinition.loadTemplates() }
            }.value
            guard let self else { return }
            templateButton.configuration?.showsActivityIndicator = false
            templateButton.isEnabled = true
            guard view.window != nil, presentedViewController == nil else { return }
            switch result {
            case .failure(let error): showError(error, reading: true)
            case .success(let templates):
                let choices = TrickCatalog.shared.tricks.compactMap { trick -> (String, TrainingDefinition)? in
                    guard let definition = templates[String(trick.id)] else { return nil }
                    return (AndroidRichText.plain(CatalogText.text(trick.nameKey)), definition)
                }
                showTemplates(choices)
            }
        }
    }

    private func showTemplates(_ choices: [(String, TrainingDefinition)]) {
        trainingChoices(title: TrainingText.text("ct_template"), items: choices.map { ($0.0, $0.1.formula) }) { [weak self] index in
            guard let self else { return }
            capture()
            example.definition = choices[index].1
            if example.name.isEmpty { name.text = choices[index].0 }
            showCapturedFormula(editNotation(example.definition.formula))
            formula.hideKeypadCaret()
            restingFormulaRange = nil
            renderOperands()
            refreshPreview()
        }
    }

    private func history() {
        guard !example.history.isEmpty else { message(TrainingText.text("ct_formula_history_empty")); return }
        trainingChoices(title: TrainingText.text("ct_history"), items: example.history.map { (nil, $0.formula) }) { [weak self] index in
            guard let self else { return }
            capture()
            example.definition = example.history[index]
            showCapturedFormula(editNotation(example.definition.formula))
            formula.hideKeypadCaret()
            restingFormulaRange = nil
            renderOperands()
            refreshPreview()
        }
    }

    private func editNotation(_ source: String) -> String {
        if showFunctions { return TrainingFormula.functionNotation(source)?.text ?? source }
        return TrainingFormula.displayNotation(source, raisesPowers: false)
    }

    private func save() {
        guard !saving else { return }; capture()
        var draft = example
        draft.name = draft.displayName
        guard draft.name.utf16.count <= 80 else { message(TrainingText.text("ct_empty_name")); return }
        if TrainingStore.shared.content.examples.contains(where: { $0.id == draft.id }), draft.definition != original.definition { draft.history = Array(([original.definition] + draft.history).prefix(20)) }
        let level = previewLevel
        saving = true; saveButton.isEnabled = false; view.endEditing(true)
        Task { [weak self] in
            do {
                try await Task.detached { _ = try draft.definition.generate(level: level) }.value
                guard let self else { return }; try TrainingStore.shared.save(draft); router?.goBack(confirmed: true)
            } catch { self?.message(error.localizedDescription) }
            self?.saving = false; self?.saveButton.isEnabled = true
        }
    }
    func requestBack() {
        guard !saving else { return }; capture()
        if example == original { router?.goBack(confirmed: true) }
        else { confirm(TrainingText.text("ct_unsaved"), positive: TrainingText.text("ct_exit_editor")) { [weak self] in self?.router?.goBack(confirmed: true) } }
    }
}

private final class FormulaHelpTextView: UITextView, UITextViewDelegate {
    private let insert: (String, Bool) -> Void

    init(_ text: NSAttributedString, linkColor: UIColor, insert: @escaping (String, Bool) -> Void) {
        self.insert = insert
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isEditable = false
        isSelectable = true
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        attributedText = text
        linkTextAttributes = [.foregroundColor: linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue]
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { fatalError() }

    @available(iOS 17.0, *)
    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [weak self] _ in self?.insertLink(url) }
    }

    func textView(_ textView: UITextView, shouldInteractWith url: URL, in characterRange: NSRange,
                  interaction: UITextItemInteraction) -> Bool {
        if interaction == .invokeDefaultAction { insertLink(url) }
        return false
    }

    private func insertLink(_ url: URL) {
        if let function = url.host { insert(function, url.lastPathComponent == "2") }
    }
}

final class TrainingGameEditor: TrainingScreen, AppBackHandling {
    private var game: TrainingGame
    private let original: TrainingGame
    private var inputs: [String: UITextField] = [:]
    private var modeButton: TrainingControl!
    private var modeRows: [Int: UIView] = [:]
    private let rules = trainingColumn(spacing: 8)
    private let form = trainingColumn(spacing: 8, padding: .init(top: 8, leading: 8, bottom: 8, trailing: 8))
    private let leadingCards = trainingColumn(spacing: 8)
    private let trailingCards = trainingColumn(spacing: 8)
    private let duoCards = AppDuoSplitView()
    private let duoLeadingCards = trainingColumn(spacing: 8, padding: .init(top: 8, leading: 8, bottom: 8, trailing: 8))
    private let duoTrailingCards = trainingColumn(spacing: 8, padding: .init(top: 8, leading: 8, bottom: 8, trailing: 8))
    private var formScroll: AppScrollView!
    private var duoScrolls: [AppScrollView] = []
    private var cards: [UIView] = []
    private var wide = false
    private var usesDuoCards = false
    init(game: TrainingGame, router: AppRouter, data: AppDataStore) {
        self.game = game; original = game
        super.init(title: TrainingText.text("ct_add_game"), router: router, data: data)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func buildContent() {
        view.accessibilityIdentifier = "screen.customGameEditor"
        let look = trainingAppearance
        body.backgroundColor = look.editorBackground
        let save = button(TrainingText.text("ct_save")) { [weak self] in self?.save() }
        save.label.role = .detail
        save.setContentInsets(.init(top: 4, left: 10, bottom: 4, right: 10), minimumHeight: 48)
        let saveWidth = save.widthAnchor.constraint(greaterThanOrEqualToConstant: 88)
        saveWidth.priority = .init(999)
        saveWidth.isActive = true
        header.setAccessoryView(save)

        let name = look.field("ct_name", game.name)
        inputs["ct_name"] = name
        modeButton = look.button(TrainingText.modes[game.mode], size: 17, height: 52,
                                 icon: UIImage(systemName: "arrowtriangle.down.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10)),
                                 bordered: false) { [weak self] in self?.selectMode() }
        var style = modeButton.configuration
        style?.imagePlacement = .trailing
        style?.titleAlignment = .leading
        modeButton.configuration = style
        modeButton.contentHorizontalAlignment = .fill
        let identity = trainingColumn([
            look.caption(TrainingText.text("ct_name")), name, look.caption(TrainingText.text("ct_mode")), modeButton
        ], spacing: 6)
        rules.addArrangedSubview(setting("ct_per_level", String(game.perLevel)))
        for (mode, key, value) in [(0, "ct_timeout", game.timeout), (1, "ct_seconds", game.seconds), (2, "ct_target", game.target)] {
            let field = setting(key, String(value))
            modeRows[mode] = field
        }
        let assistance = trainingColumn([
            setting("ct_hint_count", String(game.hints)),
            setting("ct_skip_count", String(game.skips)),
            setting("ct_hints_per_level", String(game.hintsPerLevel)),
            setting("ct_skips_per_level", String(game.skipsPerLevel))
        ], spacing: 8)
        let scoring = trainingColumn([
            setting("ct_score_formula", game.scoreFormula, numeric: false),
            look.caption(TrainingText.text("ct_score_help"))
        ], spacing: 6)

        cards = [identity, rules, assistance, scoring].map { look.panel($0) }
        formScroll = trainingScroll(form)
        pinEditorContent(formScroll)
        duoCards.distribution = .fillEqually
        duoScrolls = [duoLeadingCards, duoTrailingCards].map { trainingScroll($0) }
        duoScrolls.forEach(duoCards.addArrangedSubview)
        pinTrainingContent(duoCards, in: body)
        duoCards.isHidden = true
        updateMode()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let horizontal = view.bounds.width > view.bounds.height
        let innerDisplay = AppDuoGameArrangement.canUse(in: body)
        duoCards.axis = horizontal ? .horizontal : .vertical
        if innerDisplay != usesDuoCards || (!innerDisplay && horizontal != wide) {
            arrangeCards(wide: horizontal, split: innerDisplay)
        }
        let field = inputs.values.first(where: \.isFirstResponder)
        duoScrolls.forEach { updateEditorScroll($0, forKeyboard: innerDisplay, activeField: field) }
    }

    private func arrangeCards(wide: Bool, split: Bool) {
        self.wide = wide
        usesDuoCards = split
        cards.forEach { $0.removeFromSuperview() }
        form.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let visible = cards.prefix(game.mode == 2 ? 3 : 4)
        if split {
            visible.prefix(2).forEach(duoLeadingCards.addArrangedSubview)
            visible.dropFirst(2).forEach(duoTrailingCards.addArrangedSubview)
        } else if wide {
            visible.prefix(2).forEach(leadingCards.addArrangedSubview)
            visible.dropFirst(2).forEach(trailingCards.addArrangedSubview)
            form.addArrangedSubview(trainingRow([leadingCards, trailingCards], spacing: 12, equal: true, alignment: .top))
        } else {
            visible.forEach(form.addArrangedSubview)
        }
        formScroll.isHidden = split
        duoCards.isHidden = !split
    }

    private func selectMode() {
        view.endEditing(true)
        trainingChoices(title: TrainingText.text("ct_mode"), items: TrainingText.modes.map { ($0, nil) }, selected: game.mode) { [weak self] choice in
            self?.game.mode = choice
            self?.updateMode()
        }
    }

    private func setting(_ key: String, _ initial: String, numeric: Bool = true) -> UIView {
        let look = trainingAppearance
        let title = TrainingText.text(key)
        let field = look.field(key, initial, size: 16, numeric: numeric)
        inputs[key] = field
        let input = trainingColumn([look.caption(title), field], spacing: 4)
        let value = look.caption("", size: 17, bold: true, color: look.accent, alignment: .center)
        let assistanceIcon: AppIcon? = key.contains("hint") ? .hint : key.contains("skip") ? .skip : nil
        let summary: UIView
        if let assistanceIcon {
            let icon = UIImageView(image: trainingIcon(assistanceIcon))
            icon.tintColor = look.accent
            icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
            summary = trainingRow([icon, value], spacing: 4)
        } else {
            summary = value
        }
        let badge = trainingColumn([summary], padding: .init(top: 10, leading: 8, bottom: 10, trailing: 8))
        badge.backgroundColor = look.accent.withAlphaComponent(18 / 255)
        badge.layer.cornerRadius = 12
        badge.layer.borderWidth = 1
        badge.layer.borderColor = look.divider.cgColor

        let visual = trainingColumn([badge], spacing: 4, padding: .init(top: 8, leading: 8, bottom: 4, trailing: 2))
        let timer = key == "ct_timeout" || key == "ct_seconds"
        let counter = key == "ct_per_level" || key == "ct_target"
        if timer || counter {
            let progress = UIProgressView()
            progress.progressTintColor = look.accent
            progress.trackTintColor = look.divider
            progress.progress = timer ? 1 : 0
            visual.addArrangedSubview(progress)
        }
        if !numeric { visual.addArrangedSubview(look.caption(TrainingText.text("ct_score_preview_context"), size: 11)) }
        let item = trainingRow([input, visual])
        visual.widthAnchor.constraint(equalTo: item.widthAnchor, multiplier: 0.4).isActive = true
        let update = { [weak field, weak value] in
            let text: String
            if !numeric {
                let result = try? TrainingFormula.evaluate(field?.text ?? "", ["L": 1, "T": 1, "S": 1, "C": 1, "E": 0, "V": 1])
                text = result.map { TrainingFormula.number(TrainingFormula.rounded($0, scale: 6)) } ?? "—"
            } else if let count = Int(field?.text ?? ""), (0...1_000_000).contains(count) {
                if timer { text = String(format: "%02d:%02d", count / 60, count % 60) }
                else if counter { text = "0 / \(count)" }
                else { text = (key.contains("per_level") ? "+" : "") + String(count) }
            } else {
                text = "—"
            }
            value?.text = text
            value?.accessibilityLabel = title + " · " + text
        }
        field.addAction(UIAction { _ in update() }, for: .editingChanged)
        update()
        return item
    }

    private func updateMode() {
        modeButton.setCaption(TrainingText.modes[game.mode])
        modeButton.accessibilityLabel = TrainingText.text("ct_mode")
        modeButton.accessibilityValue = TrainingText.modes[game.mode]
        modeRows.values.forEach { $0.removeFromSuperview() }
        if let row = modeRows[game.mode] { rules.addArrangedSubview(row) }
        arrangeCards(wide: wide, split: usesDuoCards)
    }

    private func capture() throws {
        game.name = inputs["ct_name"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        func integer(_ key: String, _ range: ClosedRange<Int>) throws -> Int {
            guard let n = Int(inputs[key]?.text ?? ""), range.contains(n) else { throw NSError(domain: "Training", code: 1, userInfo: [NSLocalizedDescriptionKey: TrainingText.text(key) + ": \(range.lowerBound)–\(range.upperBound)"]) }; return n
        }
        game.perLevel = try integer("ct_per_level", 1...10000)
        if game.mode == 0 { game.timeout = try integer("ct_timeout", 1...3600) }
        if game.mode == 1 { game.seconds = try integer("ct_seconds", 1...86400) }
        if game.mode == 2 { game.target = try integer("ct_target", 1...100000) }
        game.hints = try integer("ct_hint_count", 0...1000000); game.skips = try integer("ct_skip_count", 0...1000000)
        game.hintsPerLevel = try integer("ct_hints_per_level", 0...1000000); game.skipsPerLevel = try integer("ct_skips_per_level", 0...1000000)
        game.scoreFormula = game.mode == 2 ? "0" : inputs["ct_score_formula"]?.text ?? ""
    }
    private func save() {
        do {
            try capture()
            var draft = game
            draft.name = draft.displayName
            try TrainingStore.shared.save(draft)
            router?.goBack(confirmed: true)
        } catch { message(error.localizedDescription) }
    }
    func requestBack() {
        let changed = game != original || inputs.contains { key, f in
            if key == "ct_name" { return f.text != original.name }; if key == "ct_score_formula" { return f.text != original.scoreFormula }
            let values = ["ct_per_level": original.perLevel, "ct_timeout": original.timeout, "ct_seconds": original.seconds, "ct_target": original.target, "ct_hint_count": original.hints, "ct_skip_count": original.skips, "ct_hints_per_level": original.hintsPerLevel, "ct_skips_per_level": original.skipsPerLevel]
            return f.text != String(values[key] ?? 0)
        }
        if changed { confirm(TrainingText.text("ct_unsaved"), positive: TrainingText.text("ct_exit_editor")) { [weak self] in self?.router?.goBack(confirmed: true) } } else { router?.goBack(confirmed: true) }
    }
}


private struct FormulaMathTerm {
    enum Kind { case root, power }

    let kind: Kind
    let fullRange: NSRange
    let contents: NSRange

    var leadingSyntax: NSRange {
        NSRange(location: fullRange.location, length: contents.location - fullRange.location)
    }

    var trailingSyntax: NSRange {
        NSRange(location: NSMaxRange(contents), length: NSMaxRange(fullRange) - NSMaxRange(contents))
    }

    func containsCaret(at index: Int) -> Bool {
        contents.location <= index && index <= NSMaxRange(contents)
    }

    static func read(_ value: String) -> [FormulaMathTerm] {
        let source = Array(value.utf16)
        var groups: [(opening: Int, kind: Kind?, start: Int)] = []
        var terms: [FormulaMathTerm] = []
        var powers: [Int: FormulaMathTerm] = [:]

        func close(_ group: (opening: Int, kind: Kind?, start: Int), at index: Int) {
            guard let kind = group.kind else { return }
            let end = index < source.count ? index + 1 : index
            let term = FormulaMathTerm(kind: kind,
                                       fullRange: NSRange(location: group.start, length: end - group.start),
                                       contents: NSRange(location: group.opening + 1, length: index - group.opening - 1))
            if kind == .power { powers[group.start] = term }
            terms.append(term)
        }

        for index in source.indices {
            if source[index] == 40 {
                let marker = index > 0 ? source[index - 1] : 0
                if marker == 8730 {
                    var start = index - 1
                    while start > 0, isRaisedDigit(source[start - 1]) { start -= 1 }
                    groups.append((index, .root, start))
                } else if marker == 94 {
                    groups.append((index, .power, index - 1))
                } else {
                    groups.append((index, nil, index))
                }
            } else if source[index] == 41, let group = groups.popLast() {
                close(group, at: index)
            }
        }
        for group in groups { close(group, at: source.count) }

        for index in source.indices.reversed() where source[index] == 94 && powers[index] == nil {
            let start = index + 1
            var end = start
            if end < source.count, [43, 45, 8722].contains(source[end]) { end += 1 }
            while end < source.count, isPowerToken(source[end]) { end += 1 }
            if end > start, let nested = powers[end] {
                end = NSMaxRange(nested.fullRange)
            }
            let term = FormulaMathTerm(kind: .power,
                                       fullRange: NSRange(location: index, length: end - index),
                                       contents: NSRange(location: start, length: end - start))
            powers[index] = term
            terms.append(term)
        }
        return terms.sorted { $0.fullRange.location < $1.fullRange.location }
    }

    private static func isPowerToken(_ unit: UInt16) -> Bool {
        unit == 46 || (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit)
    }

    private static func isRaisedDigit(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x2070, 0x00B9, 0x00B2, 0x00B3, 0x2074...0x2079: return true
        default: return false
        }
    }
}

private final class FormulaTextCanvas: UIView {
    private var line: CTLine?
    private var origin = CGPoint.zero
    private var clip = CGRect.zero

    func display(_ line: CTLine?, at origin: CGPoint, clippedTo clip: CGRect) {
        self.line = line
        self.origin = origin
        self.clip = clip
        isHidden = line == nil
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let line, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.clip(to: clip)
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

/// Styles math in place so UIKit's text offsets still refer to the editable source.
final class TrainingFormulaField: TrainingTextField {
    var notationColor: UIColor = .label
    var showsFunctions = false
    fileprivate private(set) var mathTerms: [FormulaMathTerm] = []
    private var powers: [FormulaMathTerm] = []
    private var roots: [FormulaMathTerm] = []
    private var keypadCaretIndex: Int?
    private let symbolCanvas = FormulaTextCanvas()
    private var notationLine: CTLine?
    private var drawingText: NSAttributedString?
    private let rootBars = CAShapeLayer()
    private let rootMask = CAShapeLayer()
    private let keypadCaret = CAShapeLayer()
    private var notationFont = UIFont.monospacedSystemFont(ofSize: 24, weight: .regular)
    private var readOnlyFont: UIFont?
    private var readOnlyHeightAdjustment: CGFloat = 0
    private var editableWidthFont: UIFont?
    private var readOnlySource: String?
    private var fitsWidth = false
    private var needsFitting = false
    private var fittedSize = CGSize.zero

    static func readOnly(size: CGFloat, color: UIColor = .label, fitsWidth: Bool = false,
                         verticalInset: CGFloat? = nil, weight: UIFont.Weight = .regular) -> TrainingFormulaField {
        let field = TrainingFormulaField()
        field.isUserInteractionEnabled = false
        field.isAccessibilityElement = true
        field.accessibilityTraits = .staticText
        field.notationColor = color
        field.fitsWidth = fitsWidth
        if let verticalInset {
            field.readOnlyHeightAdjustment = 2 * (verticalInset - field.textInsets.height)
            field.textInsets.height = verticalInset
        }
        field.setReadOnlyFont(.monospacedSystemFont(ofSize: size, weight: weight), color: color)
        AppBidi.math(field)
        field.textAlignment = .center
        return field
    }

    func setReadOnlyFont(_ font: UIFont, color: UIColor) {
        guard readOnlyFont != font || notationColor != color else { return }
        readOnlyFont = font
        notationFont = font
        notationColor = color
        needsFitting = true
        if !fitsWidth { applyNotation() }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    func setReadOnlyColor(_ color: UIColor) {
        guard notationColor != color else { return }
        notationColor = color
        applyNotation()
    }

    func setReadOnlyText(_ source: String) {
        guard readOnlySource != source else { return }
        readOnlySource = source
        text = TrainingFormula.displayNotation(source, raisesPowers: false)
        if fitsWidth {
            needsFitting = true
        } else {
            applyNotation()
            invalidateIntrinsicContentSize()
        }
        accessibilityLabel = source
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize {
        guard let readOnlyFont else { return super.intrinsicContentSize }
        let height = ceil(readOnlyFont.lineHeight + readOnlyFont.pointSize * 0.55 + readOnlyHeightAdjustment)
        let width = fitsWidth ? UIView.noIntrinsicMetric : ceil((attributedText?.size().width ?? 0) + 2 * textInsets.width)
        return CGSize(width: width, height: height)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        symbolCanvas.isOpaque = false
        symbolCanvas.isUserInteractionEnabled = false
        symbolCanvas.isAccessibilityElement = false
        symbolCanvas.isHidden = true
        addSubview(symbolCanvas)
        rootBars.fillColor = nil
        rootBars.lineWidth = 1.4
        rootBars.lineCap = .round
        rootBars.lineJoin = .round
        rootBars.mask = rootMask
        keypadCaret.lineWidth = 1.5
        layer.addSublayer(rootBars)
        layer.addSublayer(keypadCaret)
    }

    required init?(coder: NSCoder) { fatalError() }

    fileprivate func activePower(at index: Int) -> FormulaMathTerm? {
        powers.last { $0.containsCaret(at: index) }
    }

    func rootCaretBoundary(at position: Int, forward: Bool) -> Int? {
        for root in roots where position >= root.fullRange.location && position <= NSMaxRange(root.fullRange) {
            let start = root.fullRange.location, end = NSMaxRange(root.fullRange)
            let contentsStart = root.contents.location, contentsEnd = NSMaxRange(root.contents)
            if forward {
                if position < contentsStart { return contentsStart }
                if position >= contentsEnd && position < end { return end }
            } else {
                if position > contentsEnd { return contentsEnd }
                if position > start && position <= contentsStart { return start }
            }
        }
        return nil
    }

    func fitEditableWidth(using font: UIFont, color: UIColor) {
        guard editableWidthFont != font || notationColor != color else { return }
        editableWidthFont = font
        notationFont = font
        notationColor = color
        self.font = font
        applyNotation()
    }

    func showKeypadCaret(at index: Int) {
        keypadCaretIndex = isFirstResponder ? nil : index
        setNeedsLayout()
    }

    func hideKeypadCaret() {
        keypadCaretIndex = nil
        setNeedsLayout()
    }

    override func becomeFirstResponder() -> Bool {
        hideKeypadCaret()
        return super.becomeFirstResponder()
    }

    func applyNotation() {
        if editableWidthFont != nil { needsFitting = true }
        renderNotation()
    }

    private func renderNotation() {
        guard markedTextRange == nil else {
            setNeedsLayout()
            return
        }
        let value = text ?? ""
        let attributes: [NSAttributedString.Key: Any] = [.font: notationFont, .foregroundColor: notationColor]
        let styled = NSMutableAttributedString(string: value, attributes: attributes)
        mathTerms = showsFunctions ? [] : FormulaMathTerm.read(value)
        powers = mathTerms.filter { $0.kind == .power }
        roots = mathTerms.filter { $0.kind == .root }

        let syntaxSize = editableWidthFont.map { min(1, notationFont.pointSize / $0.pointSize) } ?? 1
        func hideSyntax(_ range: NSRange) {
            styled.addAttributes([.foregroundColor: UIColor.clear, .font: notationFont.withSize(syntaxSize)], range: range)
        }

        for index in 0..<styled.length {
            let depth = powers.count { NSLocationInRange(index, $0.contents) }
            guard depth > 0 else { continue }
            let (scale, shift) = raisedMetrics(depth)
            styled.addAttributes([.font: notationFont.withSize(notationFont.pointSize * scale), .baselineOffset: shift],
                                 range: NSRange(location: index, length: 1))
        }
        for term in mathTerms {
            if term.kind == .power {
                hideSyntax(term.leadingSyntax)
            } else {
                hideSyntax(NSRange(location: term.contents.location - 1, length: 1))
                // Keep the radical glyph's advance so the drawn stroke has room beside the radicand.
                styled.addAttribute(.foregroundColor, value: UIColor.clear,
                                    range: NSRange(location: term.contents.location - 2, length: 1))
            }
            if term.trailingSyntax.length > 0 { hideSyntax(term.trailingSyntax) }
        }
        let drawing = NSMutableAttributedString(attributedString: styled)
        // Keep the editor's string indices while giving hidden root delimiters no advance.
        for root in roots where root.trailingSyntax.length > 0 {
            drawing.replaceCharacters(in: root.trailingSyntax, with: String(repeating: "\u{2060}", count: root.trailingSyntax.length))
        }
        let wholeText = NSRange(location: 0, length: styled.length)
        let foreground = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
        let baselineOffset = NSAttributedString.Key(kCTBaselineOffsetAttributeName as String)
        styled.enumerateAttributes(in: wholeText) { attributes, range, _ in
            if let color = attributes[.foregroundColor] as? UIColor {
                drawing.addAttribute(foreground, value: color.cgColor, range: range)
            }
            if let shift = attributes[.baselineOffset] {
                drawing.addAttribute(baselineOffset, value: shift, range: range)
            }
        }
        drawingText = drawing
        notationLine = CTLineCreateWithAttributedString(drawing)
        if !roots.isEmpty {
            // Keep UIKit's selection and editing geometry, but draw visible glyphs
            // and radical strokes from the same Core Text layout.
            styled.addAttribute(.foregroundColor, value: UIColor.clear, range: wholeText)
        }
        if attributedText?.isEqual(to: styled) != true {
            let selection = selectedTextRange.map {
                (offset(from: beginningOfDocument, to: $0.start), offset(from: beginningOfDocument, to: $0.end))
            }
            attributedText = styled
            if let selection,
               let start = position(from: beginningOfDocument, offset: selection.0),
               let end = position(from: beginningOfDocument, offset: selection.1) {
                selectedTextRange = textRange(from: start, to: end)
            }
        }
        setNeedsLayout()
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        let systemRect = super.caretRect(for: position)
        let index = offset(from: beginningOfDocument, to: position)
        let depth = powers.count { $0.containsCaret(at: index) }
        let drawsWithCanvas = !roots.isEmpty && markedTextRange == nil
        guard (depth > 0 || drawsWithCanvas), !systemRect.isNull else { return systemRect }
        let visible = editingRect(forBounds: bounds)
        let x = drawsWithCanvas ? notationOrigin(in: visible) + notationOffset(at: index) : systemRect.minX
        return caretFrame(at: x, width: max(1.5, systemRect.width), depth: depth, in: visible)
    }

    override func layoutSubviews() {
        let available = textRect(forBounds: bounds)
        if let baseFont = editableWidthFont ?? (fitsWidth ? readOnlyFont : nil), markedTextRange == nil,
           available.width > 0, available.height > 0, needsFitting || fittedSize != bounds.size {
            needsFitting = false
            fittedSize = bounds.size
            notationFont = baseFont
            renderNotation()
            let width = notationLine.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
            let height = baseFont.lineHeight + baseFont.pointSize * 0.45
            let usableWidth = editableWidthFont == nil ? available.width : max(1, available.width - 2)
            let scale = min(1, usableWidth / max(1, width), available.height / max(1, height))
            if scale < 1 {
                let minimumSize: CGFloat = editableWidthFont == nil ? 1 : 0.1
                notationFont = baseFont.withSize(max(minimumSize, baseFont.pointSize * scale))
                renderNotation()
            }
        }
        super.layoutSubviews()
        let visible = isFirstResponder ? editingRect(forBounds: bounds) : textRect(forBounds: bounds)
        let origin = notationOrigin(in: visible)
        let baselineY = textBaseline(in: visible)
        let drawsRadicals = markedTextRange == nil && !roots.isEmpty
        symbolCanvas.frame = bounds
        symbolCanvas.display(drawsRadicals ? notationLine : nil,
                             at: CGPoint(x: origin, y: baselineY), clippedTo: visible)
        let path = UIBezierPath()
        for root in drawsRadicals ? roots : [] {
            let radical = root.contents.location - 2
            let x = origin + notationOffset(at: radical)
            let inner = origin + notationOffset(at: root.contents.location)
            let end = max(inner + 2, origin + notationOffset(at: NSMaxRange(root.contents)))
            let depth = powers.count { NSLocationInRange(radical, $0.contents) }
            let (scale, shift) = raisedMetrics(depth)
            let size = notationFont.pointSize * scale
            let baseline = baselineY - shift
            let width = max(1, inner - x)
            let barY = radicalBarY(for: root, regularBarY: baseline - size * 0.81, in: visible)
            path.move(to: CGPoint(x: x + width * 0.08, y: baseline - size * 0.32))
            path.addLine(to: CGPoint(x: x + width * 0.24, y: baseline - size * 0.4))
            path.addLine(to: CGPoint(x: x + width * 0.43, y: baseline))
            path.addLine(to: CGPoint(x: inner, y: barY))
            path.addLine(to: CGPoint(x: end, y: barY))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootBars.frame = bounds
        rootBars.strokeColor = notationColor.cgColor
        rootBars.lineWidth = max(1.15, notationFont.pointSize * 0.058)
        rootBars.path = path.cgPath
        rootMask.frame = bounds
        rootMask.path = UIBezierPath(rect: visible).cgPath
        keypadCaret.frame = bounds
        keypadCaret.strokeColor = tintColor.cgColor
        keypadCaret.path = nil
        if !isFirstResponder, let index = keypadCaretIndex {
            let x = origin + notationOffset(at: index)
            if x >= visible.minX && x <= visible.maxX {
                let depth = powers.count { $0.containsCaret(at: index) }
                let rect = caretFrame(at: x, width: 1.5, depth: depth, in: visible)
                let caret = UIBezierPath()
                caret.move(to: CGPoint(x: rect.midX, y: rect.minY))
                caret.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                keypadCaret.path = caret.cgPath
            }
        }
        CATransaction.commit()
    }

    private func radicalBarY(for root: FormulaMathTerm, regularBarY: CGFloat, in visible: CGRect) -> CGFloat {
        var barY = regularBarY
        for power in powers where NSLocationInRange(power.contents.location, root.contents) {
            let level = powers.count { NSLocationInRange(power.contents.location, $0.contents) }
            let (scale, shift) = raisedMetrics(level)
            barY = min(barY, textBaseline(in: visible) - shift - notationFont.capHeight * scale - 2)
        }
        if let drawingText, root.contents.length > 0 {
            let radicand = drawingText.attributedSubstring(from: root.contents)
            let line = CTLineCreateWithAttributedString(radicand)
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            if !ink.isNull {
                barY = min(barY, textBaseline(in: visible) - ink.maxY - 2)
            }
        }
        for nestedRoot in roots where NSLocationInRange(nestedRoot.fullRange.location, root.contents) {
            barY -= 2
        }
        return max(visible.minY + 1, barY)
    }

    private func raisedMetrics(_ depth: Int) -> (scale: CGFloat, shift: CGFloat) {
        let scale = CGFloat(pow(0.68, Double(depth)))
        let shift = notationFont.pointSize * 0.38 * (1 - scale) / (1 - 0.68)
        return (scale, shift)
    }

    private func textBaseline(in visible: CGRect) -> CGFloat {
        visible.midY + (notationFont.ascender + notationFont.descender) / 2
    }

    private func caretFrame(at x: CGFloat, width: CGFloat, depth: Int, in visible: CGRect) -> CGRect {
        let (scale, shift) = raisedMetrics(depth)
        let top = textBaseline(in: visible) - shift - notationFont.ascender * scale
        return CGRect(x: x, y: top, width: width, height: max(2, notationFont.lineHeight * scale))
    }

    private func notationOffset(at index: Int) -> CGFloat {
        guard let notationLine else { return 0 }
        return CTLineGetOffsetForStringIndex(notationLine, index, nil)
    }

    private func notationOrigin(in visible: CGRect) -> CGFloat {
        guard let notationLine else { return visible.minX }
        let width = CGFloat(CTLineGetTypographicBounds(notationLine, nil, nil, nil))
        if isFirstResponder, width > visible.width, let caret = selectedTextRange?.end {
            let index = offset(from: beginningOfDocument, to: caret)
            let scrolledOrigin = super.caretRect(for: caret).minX - notationOffset(at: index)
            return min(visible.minX, max(visible.maxX - width, scrolledOrigin))
        }
        let spareWidth = max(0, visible.width - width)
        switch textAlignment {
        case .center: return visible.minX + spareWidth / 2
        case .right: return visible.minX + spareWidth
        default: return visible.minX
        }
    }
}
