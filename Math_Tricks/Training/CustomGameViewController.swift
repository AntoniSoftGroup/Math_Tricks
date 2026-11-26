import UIKit
import Combine

final class CustomGameViewController: TrainingScreen, AppBackHandling {
    private let dailyPractice: Bool
    private var dailyExitStarted = false
    private let exitConfirmation = ExitConfirmation()
    private var run: TrainingRun
    private var timer: Timer?
    private var lastTick: Double?
    private var subscriptions = Set<AnyCancellable>()
    private var boards: [CustomInputBoard] = []
    private let boardStack = AppDuoSplitView()
    private let rope = MultiplayerProgressView()
    private let resultStack = AppDuoSplitView()
    private var resultPanels: [MultiplayerResultPanel] = []
    private var ropePlacement: NSLayoutConstraint?
    private var ropeAtTop: Bool?
    private var generating = Set<Int>()
    private var generationTasks: [Int: Task<Void, Never>] = [:]
    private var resultsSaved = false
    private var failure: String?
    init(game: TrainingGame, examples: [TrainingExample], multiplayer: Bool, router: AppRouter, data: AppDataStore, resumed: TrainingRun? = nil, dailyPractice: Bool = false) {
        self.dailyPractice = dailyPractice
        let steps = Int(max(1, min(100, data.snapshot?.multiplayerLength ?? 10)))
        run = resumed ?? TrainingRun(game: game, examples: examples, players: (0..<(multiplayer ? 2 : 1)).map { _ in TrainingPlayer(game: game) }, rope: steps, limit: steps * 2)
        super.init(title: game.name, router: router, data: data)
        for i in run.players.indices where run.players[i].generated != nil && run.players[i].attemptID == nil {
            run.players[i].attemptID = UUID(); run.players[i].errorsAtStart = run.players[i].errors
            let index = run.players[i].cursor-1
            if run.players[i].order.indices.contains(index) { run.players[i].exampleID = run.players[i].order[index] }
            else { run.players[i].exampleID = run.examples.first { $0.name == run.players[i].exampleName }?.id }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    isolated deinit { timer?.invalidate(); generationTasks.values.forEach { $0.cancel() } }
    var isMultiplayer: Bool { run.multiplayer }
    override func buildContent() {
        view.accessibilityIdentifier = "screen.customGame"
        setHeaderHidden(true)

        boardStack.axis = .vertical
        boardStack.spacing = 5
        boardStack.distribution = .fillEqually
        pinTrainingContent(boardStack, in: body)
        for index in run.players.indices.reversed() {
            let board = CustomInputBoard(settings: settings, player: run.multiplayer ? index : nil)
            board.action = { [weak self] action in self?.act(action, player: index) }
            if index == 0 {
                board.onBack = { [weak self] in self?.requestBack() }
                if !run.multiplayer { board.onMoveKeypad = { [weak self] in self?.moveKeypad() } }
            }
            boards.insert(board, at: 0)
            boardStack.addArrangedSubview(board)
        }
        if run.multiplayer {
            rope.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(rope)
            NSLayoutConstraint.activate([
                rope.leadingAnchor.constraint(equalTo: body.leadingAnchor),
                rope.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                rope.heightAnchor.constraint(equalToConstant: 5)
            ])
            ropePlacement = rope.centerYAnchor.constraint(equalTo: body.centerYAnchor)
            ropePlacement?.isActive = true
            resultStack.axis = .vertical
            resultStack.distribution = .fillEqually
            pinTrainingContent(resultStack, in: body)
            resultStack.isHidden = true
        }
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification).sink { [weak self] _ in self?.pause(); self?.persist() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            guard let self, view.window != nil, presentedViewController == nil else { return }; resume()
        }.store(in: &subscriptions)
        for i in run.players.indices { if run.players[i].generated == nil { generate(i) } }
        render()
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); if run.finished { finish() } else { resume() } }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); pause(); persist() }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let wide = view.bounds.width > view.bounds.height
        if run.multiplayer {
            boardStack.axis = wide ? .horizontal : .vertical
            boards[1].transform = CGAffineTransform(rotationAngle: .pi)
            let atTop = wide || AppDuoGameArrangement.canUse(in: boardStack)
            if ropeAtTop != atTop {
                ropeAtTop = atTop
                ropePlacement?.isActive = false
                ropePlacement = atTop ? rope.topAnchor.constraint(equalTo: body.topAnchor) : rope.centerYAnchor.constraint(equalTo: body.centerYAnchor)
                ropePlacement?.isActive = true
            }
        } else {
            let board = boards[0]
            let split = AppDuoGameArrangement.canUse(in: body)
            board.arrange(wide: split ? board.duoIsHorizontal ?? wide : wide,
                          keypadRight: settings.keypadOnRight == true, split: split)
        }
    }
    private func moveKeypad() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await data.updateSettings(.keypadOnRight(!(settings.keypadOnRight == true)))
                view.setNeedsLayout()
            } catch {
                message(error.localizedDescription)
            }
        }
    }

    override func update(_ progress: ProgressState?) { if isViewLoaded { render() } }
    private func resume() {
        guard !run.finished, timer == nil else { return }
        if run.players.contains(where: \.ended) { finish(); return }
        guard AppPurchases.shared.hasPremium else { failure = TrainingText.text("premium_access_ended"); finish(); return }
        lastTick = ProcessInfo.processInfo.systemUptime
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        render()
    }
    private func pause() {
        guard let timer else { return }
        updateElapsed()
        timer.invalidate()
        self.timer = nil
        lastTick = nil
        render()
    }
    private func updateElapsed() {
        guard let last = lastTick else { return }; let now = ProcessInfo.processInfo.systemUptime; lastTick = now
        for i in run.players.indices where !generating.contains(i) { run.players[i].tick(now - last, game: run.game) }
    }
    private func tick() {
        updateElapsed()
        if run.players.contains(where: \.ended) { finish(); return }
        render()
    }
    private func persist() {
        guard !run.finished, !dailyPractice else { return }
        do { try run.save() } catch { message(error.localizedDescription) }
    }
    private func generate(_ i: Int) {
        guard !run.finished, !generating.contains(i) else { return }
        guard AppPurchases.shared.hasPremium else { failure = TrainingText.text("premium_access_ended"); finish(); return }
        generating.insert(i); render()
        if run.players[i].cursor >= run.players[i].order.count { run.players[i].order = run.examples.map(\.id).shuffled(); run.players[i].cursor = 0 }
        let id = run.players[i].order[run.players[i].cursor]; run.players[i].cursor += 1
        guard let example = run.examples.first(where: { $0.id == id }) else { failure = TrainingText.text("ct_no_selection"); finish(); return }
        let level = run.players[i].level, recent = run.players[i].recent
        generationTasks[i] = Task { [weak self] in
            do {
                let generated = try await Task.detached { () throws -> TrainingGenerated in
                    var next = try example.definition.generate(level: level)
                    for _ in 1..<12 { if !recent.contains(next.expression) { break }; next = try example.definition.generate(level: level) }
                    return next
                }.value
                guard let self, !Task.isCancelled, !run.finished else { return }
                run.players[i].install(generated, name: example.name); run.players[i].exampleID = example.id; generating.remove(i); render(); persist()
            } catch {
                guard let self, !Task.isCancelled else { return }; generating.remove(i); failure = TrainingText.text("ct_generation_error") + "\n" + error.localizedDescription; finish()
            }
        }
    }
    private func act(_ action: String, player i: Int) {
        guard !run.finished, !generating.contains(i), timer != nil else { return }; updateElapsed()
        if run.players[i].ended { finish(); return }
        guard let generated = run.players[i].generated else { return }
        let expected = TrainingFormula.number(generated.answer)
        var correct = false
        switch action {
        case "input": run.players[i].input = (run.players[i].input + 1) % 3; run.players[i].typed = ""; AppFeedback.shared.play(.switchNumpad)
        case "hint":
            guard run.players[i].hints > 0 || run.players[i].revealed else { return }
            if !run.players[i].revealed { run.players[i].hints -= 1; run.players[i].revealed = true }
            pause()
            let solution = TrainingFormulaField.readOnly(size: 22, color: trainingAppearance.text, fitsWidth: true)
            solution.setReadOnlyText(customEquation(generated.expression) + expected)
            trainingDialog(title: CatalogText.ui("hint"), content: solution,
                           actions: [.init(title: MainText.text("ok"), handler: { [weak self] in self?.resume() })])
        case "skip":
            guard run.players[i].skips > 0 else { return }
            do { try TrainingStore.shared.recordAttempt(run.players[i],examples:run.examples,solved:false,skipped:true) }
            catch { message(error.localizedDescription); return }
            run.players[i].skips -= 1
            run.players[i].wrong()
            AppFeedback.shared.play(.keypress)
            generate(i)
        case "backspace": if !run.players[i].typed.isEmpty { run.players[i].typed.removeLast() }
        case "sign":
            if run.players[i].typed.hasPrefix("-") { run.players[i].typed.removeFirst() } else { run.players[i].typed = "-" + run.players[i].typed }
            correct = Decimal(string: run.players[i].typed, locale: Locale(identifier: "en_US_POSIX")) == generated.answer
        case ".":
            if !run.players[i].typed.contains(".") { run.players[i].typed += run.players[i].typed.isEmpty || run.players[i].typed == "-" ? "0." : "." }
        case "false", "true":
            let value = action == "true"
            guard run.players[i].input == GameInputMode.boolean.rawValue,
                  run.players[i].rejectedBoolean != value else { return }
            correct = value == (run.players[i].proposal == generated.answer)
            if !correct {
                run.players[i].rejected.append(action)
                wrong(i, input: .boolean)
            }
        default:
            if action.hasPrefix("choice:") {
                let value = String(action.dropFirst(7)); guard !run.players[i].rejected.contains(action) else { return }
                correct = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) == generated.answer
                if !correct { run.players[i].rejected.append(action); wrong(i, input: .choices) }
            } else if action.count == 1, action.first?.isNumber == true, run.players[i].typed.count < 24 {
                if run.players[i].typed == "0" || run.players[i].typed == "-0" { run.players[i].typed = (run.players[i].typed.hasPrefix("-") ? "-" : "") + action } else { run.players[i].typed += action }
                if !expected.hasPrefix(run.players[i].typed) { wrong(i) }
                correct = !run.players[i].typed.hasSuffix(".") && Decimal(string: run.players[i].typed, locale: Locale(identifier: "en_US_POSIX")) == generated.answer
                AppFeedback.shared.play(.keypress)
            }
        }
        if correct {
            do {
                var player = run.players[i]
                try player.correct(game:run.game)
                try TrainingStore.shared.recordAttempt(run.players[i],examples:run.examples,solved:true)
                run.players[i] = player
                AppFeedback.shared.play(.solution); AppFeedback.shared.haptic(.correct)
                if dailyPractice {
                    // Commit the accepted answer to the daily counter before finishing or generating the next one.
                    generating.insert(i)
                    pause()
                    Task { [weak self] in
                        guard let self else { return }
                        do {
                            try await TrainingStore.shared.flushPending(using: data)
                            guard !run.finished else { return }
                            generating.remove(i)
                            if run.players[i].ended { finish(); return }
                            generate(i); resume()
                        } catch { generating.remove(i); failure = error.localizedDescription; finish() }
                    }
                    return
                }
                Task { do { try await TrainingStore.shared.flushPending(using:data) } catch { message(error.localizedDescription) } }
                if run.multiplayer {
                    run.rope += i == 0 ? 1 : -1
                    if run.rope <= 0 || run.rope >= run.limit { finish(); return }
                }
                if run.players[i].ended { finish(); return }; generate(i)
            } catch { failure = error.localizedDescription; finish(); return }
        }
        render(); persist()
    }
    private func wrong(_ i: Int, input: GameInputMode = .digits) {
        run.players[i].wrong(); if run.multiplayer { run.rope += i == 0 ? -1 : 1 }
        if input != .digits {
            AppFeedback.shared.play(.wrong)
        } else if settings.signalWrongAnswer {
            AppFeedback.shared.play(.error, volume: 0.15)
        }
        if input == .boolean || settings.signalWrongAnswer {
            AppFeedback.shared.haptic(input == .boolean ? .wrong : .inputError)
        }
        if run.multiplayer && (run.rope <= 0 || run.rope >= run.limit) { finish() }
    }
    private func render() {
        guard boards.count == run.players.count else { return }
        if run.multiplayer {
            rope.apply(settings: settings)
            rope.setProgress(Float(run.rope) / Float(run.limit), animated: false)
        }
        for index in run.players.indices {
            let player = run.players[index]
            let isGenerating = generating.contains(index)
            let enabled = !run.finished && !player.ended && player.generated != nil
                && (timer != nil || (dailyPractice && isGenerating))
            boards[index].render(player, game: run.game, settings: settings,
                                 enabled: enabled, acceptsInput: enabled && !isGenerating,
                                 daily: dailyPractice ? data.snapshot?.daily : nil)
        }
        if !resultStack.isHidden && !resultPanels.isEmpty { configureMultiplayerResults() }
    }

    func requestBack() {
        guard !run.finished else { router?.goBack(confirmed: true); return }
        guard presentedViewController == nil else { return }
        exitConfirmation.request(from: self, data: data,
                                 onExit: { [weak self] in self?.exitGame() },
                                 onShow: { [weak self] in self?.pause() },
                                 onStay: { [weak self] in
                                     guard let self else { return }
                                     if run.finished { finish() } else { resume() }
                                 })
    }

    private func exitGame() {
        pause()
        if run.players.contains(where: \.ended) {
            finish()
            return
        }
        discardRun()
        router?.goBack(confirmed: true)
    }

    private func discardRun() {
        run.finished = true
        generationTasks.values.forEach { $0.cancel() }
        if !dailyPractice, TrainingRun.saved()?.players.map(\.id) == run.players.map(\.id) {
            UserDefaults.standard.removeObject(forKey: TrainingRun.storageKey)
        }
    }

    private func finish() {
        pause()
        if let failure {
            discardRun()
            guard view.window != nil, presentedViewController == nil else { return }
            trainingDialog(title: TrainingText.text("ct_error"), message: failure, actions: [
                .init(title: MainText.text("ok"), handler: { [weak self] in self?.router?.goBack(confirmed: true) })
            ])
            return
        }
        guard run.players.contains(where: \.ended) || (run.multiplayer && (run.rope <= 0 || run.rope >= run.limit)) else { return }
        do { for player in run.players { try TrainingStore.shared.recordAttempt(player,examples:run.examples,solved:false) } }
        catch { message(error.localizedDescription); return }
        run.finished = true; generationTasks.values.forEach { $0.cancel() }; render()
        guard view.window != nil, presentedViewController == nil else { return }
        if dailyPractice {
            guard !dailyExitStarted else { return }; dailyExitStarted = true
            router?.goBack(confirmed: true)
            return
        }
        if !run.multiplayer && !resultsSaved {
            do { try TrainingStore.shared.record(run.players[0].result(game: run.game)); resultsSaved = true }
            catch {
                trainingDialog(title: TrainingText.text("ct_error"), message: CatalogText.ui("save_error"),
                               actions: [.init(title: CatalogText.ui("retry"), handler: { [weak self] in self?.finish() })])
                return
            }
        }
        UserDefaults.standard.removeObject(forKey: TrainingRun.storageKey)
        if run.multiplayer {
            showMultiplayerResults()
            return
        }
        let player = run.players[0]
        let message = TrainingText.format(run.game.mode == 2 ? "ct_timed_result_body" : "ct_result_body",
                                                     TrainingFormula.number(player.score), player.solved, player.errors, player.level,
                                                     String(format: "%.1f", locale: AppNumberNotation.locale, player.elapsed))
        trainingDialog(title: TrainingText.text("ct_result"), message: message, actions: [
            .init(title: TrainingText.text("ct_finish"), handler: { [weak self] in self?.router?.goBack(confirmed: true) }),
            .init(title: TrainingText.text("ct_retry"), handler: { [weak self] in self?.retry() })
        ])
    }

    private func showMultiplayerResults() {
        if resultPanels.isEmpty {
            for index in [1, 0] {
                let panel = MultiplayerResultPanel(player: index)
                panel.onRetry = { [weak self] in self?.retry() }
                panel.onExit = { [weak self] in self?.router?.goBack(confirmed: true) }
                resultPanels.append(panel)
                resultStack.addArrangedSubview(panel)
            }
        }
        boardStack.isHidden = true
        rope.isHidden = true
        resultStack.isHidden = false
        configureMultiplayerResults()
    }

    private func configureMultiplayerResults() {
        let winner = run.rope >= run.limit ? 0 : 1
        for (position, index) in [1, 0].enumerated() {
            let player = run.players[index]
            let summary = TrainingText.format("ct_result_body", TrainingFormula.number(player.score), player.solved, player.errors,
                                              player.level, String(format: "%.1f", locale: AppNumberNotation.locale, player.elapsed))
            let title = CatalogText.ui("player") + " " + String(index + 1)
            let heading = index == winner ? title + " · " + CatalogText.ui("winner") : title
            let text = NSAttributedString(string: heading + "\n" + summary, attributes: [
                .font: AppTypography.font(.body, settings: settings, traits: traitCollection),
                .foregroundColor: palette.text
            ])
            resultPanels[position].configure(text: text, settings: settings, enabled: true)
        }
    }

    private func retry() {
        guard AppPurchases.shared.hasPremium else { router?.goBack(confirmed: true); return }
        run.finished = false; resultsSaved = false; failure = nil; run.rope = run.limit / 2
        if run.multiplayer { resultStack.isHidden = true; boardStack.isHidden = false; rope.isHidden = false }
        run.players = run.players.map { _ in TrainingPlayer(game: run.game) }; generating.removeAll()
        for i in run.players.indices { generate(i) }; resume()
    }
}

private final class CustomInputBoard: UIView {
    var action: ((String) -> Void)?
    var onBack: (() -> Void)? { didSet { back?.isHidden = player == nil || onBack == nil } }
    var onMoveKeypad: (() -> Void)?
    private let player: Int?
    private let column = trainingColumn()
    private let mainArea = trainingColumn(spacing: 2)
    private let inputArea = trainingColumn()
    private let statusArea = trainingColumn(spacing: 2)
    private let statusActions = trainingRow([], spacing: 4)
    private let nameHost = UIView()
    private let expressionPanel = UIView()
    private let moveRow = trainingRow([])
    private let headerInformation = trainingColumn()
    private let levelLabel = AppLabel(.headCount)
    private let examplesLabel = AppLabel(.headCount)
    private let scoreLabel = AppLabel(.score)
    private var header: AppHeaderView?
    private var headerBalance: NSLayoutConstraint?
    private var moveKeypad: AppButton?
    private var changeInput: AppButton!
    private let keys = trainingColumn()
    private let choices = trainingColumn()
    private let name = AppLabel(.catalogTrick)
    private let progress = AppLabel(.caption)
    private let expression = AppLabel(.playerExpression)
    private let answer = AppLabel(.playerExpression)
    private let formattedEquation = TrainingFormulaField.readOnly(size: 24, fitsWidth: true)
    private let correction = TrainingFormulaField.readOnly(size: 20)
    private var correctionFont: UIFont?
    private lazy var booleanInput = BooleanInputPanel(correction: correction, scrollsWideCorrection: true) { [weak self] value in
        self?.action?(value ? "true" : "false")
    }
    private let clock = AndroidGameProgressView()
    private var expressionView: FittingMathExpressionView!
    private var landscapeRow: UIStackView?
    private var landscapeConstraints: [NSLayoutConstraint] = []
    private var keypadSide: Bool?
    private var usesDuoPanes = false
    private var wideLayout = false
    private let duoLayout = AppDuoSplitView()
    private let duoPrimary = UIView(), duoSecondary = UIView()
    var duoIsHorizontal: Bool? { duoLayout.isHorizontal }
    private var buttons: [AppButton] = []
    private var choiceButtons: [AppButton] = []
    private var hints: AppButton!
    private var skips: AppButton!
    private var hintWidth: NSLayoutConstraint!
    private var skipWidth: NSLayoutConstraint!
    private var back: AppButton!
    private var lastChoices: [Decimal] = []
    private var lastExpression: String?
    private var settings: AppSettings
    private var digitLayout: Bool?
    private var appliedSettings: AppSettings?
    private var previousInputMode: Int?

    init(settings: AppSettings, player: Int?) {
        self.settings = settings
        self.player = player
        super.init(frame: .zero)
        pinTrainingContent(column, in: self)

        expression.textAlignment = .center
        answer.textAlignment = .center
        formattedEquation.accessibilityIdentifier = "game.expression"
        answer.accessibilityIdentifier = "game.input"
        expressionView = FittingMathExpressionView(equation: expression, answer: answer, customEquation: formattedEquation)
        expressionView.fillsSurface = true
        let expressionHeight = expressionView.heightAnchor.constraint(greaterThanOrEqualToConstant: player == nil ? 90 : 52)
        expressionHeight.priority = .defaultHigh
        expressionHeight.isActive = true
        pinTrainingContent(expressionView, in: expressionPanel)
        mainArea.addArrangedSubview(expressionPanel)

        back = AppButton(title: CatalogText.ui("back"), icon: .backward, kind: .icon) { [weak self] in self?.onBack?() }
        back.setContentInsets(.init(top: 2, left: 2, bottom: 2, right: 2), minimumHeight: 28)
        back.widthAnchor.constraint(equalToConstant: 38).isActive = true
        back.isHidden = true
        hints = key("", "hint", icon: .hint, utility: true)
        skips = key("", "skip", icon: .skip, utility: true)
        for button in [hints!, skips!] {
            button.label.role = .gameUtility
            button.label.numberOfLines = 1
            button.label.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        hintWidth = hints.widthAnchor.constraint(equalToConstant: 94)
        skipWidth = skips.widthAnchor.constraint(equalToConstant: 94)
        NSLayoutConstraint.activate([hintWidth, skipWidth])
        changeInput = key(CatalogText.ui("change_input"), "input", icon: .changeInput, utility: true, iconOnly: true)

        name.numberOfLines = 2
        name.textAlignment = .center
        name.setContentHuggingPriority(.defaultHigh, for: .vertical)
        name.translatesAutoresizingMaskIntoConstraints = false
        nameHost.addSubview(name)
        nameHost.setContentHuggingPriority(.defaultLow, for: .vertical)
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: nameHost.leadingAnchor, constant: 5),
            name.trailingAnchor.constraint(equalTo: nameHost.trailingAnchor, constant: -5),
            name.centerYAnchor.constraint(equalTo: nameHost.centerYAnchor),
            name.topAnchor.constraint(greaterThanOrEqualTo: nameHost.topAnchor),
            name.bottomAnchor.constraint(lessThanOrEqualTo: nameHost.bottomAnchor)
        ])
        if player != nil {
            progress.textAlignment = .center
            mainArea.insertArrangedSubview(progress, at: 0)
            mainArea.addArrangedSubview(clock)
            let actions = trainingColumn([trainingRow([back, changeInput], spacing: 4)])
            actions.alignment = .center
            mainArea.addArrangedSubview(actions)
            mainArea.addArrangedSubview(name)
        } else {
            buildSoloHeader()
            changeInput.setContentInsets(.init(top: 2, left: 8, bottom: 2, right: 8), minimumHeight: 40)
            let move = AppButton(title: "", icon: .forward, kind: .iconSurface) { [weak self] in
                self?.onMoveKeypad?()
            }
            move.setContentInsets(.init(top: 15, left: 15, bottom: 15, right: 15), minimumHeight: 44.5)
            NSLayoutConstraint.activate([
                move.widthAnchor.constraint(equalToConstant: 45),
                move.heightAnchor.constraint(equalToConstant: 44.5)
            ])
            moveKeypad = move
            layoutSoloStatus(wide: false)
        }

        correction.textAlignment = .left
        correction.textInsets = .zero
        for panel in [keys, choices] { AppBidi.math(panel) }
        keys.distribution = .fillEqually
        choices.distribution = .fillEqually
        for panel in [keys, choices, booleanInput] { inputArea.addArrangedSubview(panel) }
        column.addArrangedSubview(mainArea)
        column.addArrangedSubview(inputArea)
        if player == nil {
            duoLayout.distribution = .fillEqually
            duoLayout.addArrangedSubview(duoPrimary)
            duoLayout.addArrangedSubview(duoSecondary)
            column.addArrangedSubview(duoLayout)
            duoLayout.isHidden = true
            duoLayout.onArrangementChange = { [weak self] in self?.setNeedsLayout() }
        }
        let inputHeight = inputArea.heightAnchor.constraint(equalTo: column.heightAnchor, multiplier: player == nil ? 0.5 : 0.54)
        inputHeight.priority = .init(999)
        inputHeight.isActive = true
        portraitInputHeight = inputHeight
        rebuildDigits()
    }

    private var portraitInputHeight: NSLayoutConstraint?
    required init?(coder: NSCoder) { fatalError() }

    func arrange(wide: Bool, keypadRight: Bool, split: Bool) {
        guard player == nil else { return }
        let useTwoColumns = wide || split
        let inputOnSecond = wide ? keypadRight : true
        guard keypadSide != (wide ? keypadRight : nil) || usesDuoPanes != split || wideLayout != wide else { return }
        let movingKeypad = wide && keypadSide != nil && keypadSide != keypadRight
        wideLayout = wide
        usesDuoPanes = split
        keypadSide = wide ? keypadRight : nil
        NSLayoutConstraint.deactivate(landscapeConstraints)
        landscapeConstraints = []
        portraitInputHeight?.isActive = false
        mainArea.removeFromSuperview()
        inputArea.removeFromSuperview()
        landscapeRow?.removeFromSuperview()
        landscapeRow = nil
        statusArea.removeFromSuperview()
        header?.removeFromSuperview()
        expressionPanel.removeFromSuperview()
        clock.removeFromSuperview()
        [duoPrimary, duoSecondary].forEach { pane in pane.subviews.forEach { $0.removeFromSuperview() } }
        duoLayout.isHidden = !split
        if useTwoColumns {
            layoutSoloStatus(wide: true, allowKeypadMove: wide)
            let inputColumn = trainingColumn([expressionPanel, clock, inputArea])
            let inputHeight = inputArea.heightAnchor.constraint(equalTo: inputColumn.heightAnchor, multiplier: 0.5)
            inputHeight.priority = .init(999)
            landscapeConstraints = [
                inputHeight,
                changeInput.widthAnchor.constraint(equalToConstant: 45),
                statusActions.heightAnchor.constraint(equalTo: hints.heightAnchor)
            ]
            if let header { column.insertArrangedSubview(header, at: 0) }
            if split {
                duoLayout.axis = wide ? .horizontal : .vertical
                pinTrainingContent(inputColumn, in: inputOnSecond ? duoSecondary : duoPrimary)
                pinTrainingContent(statusArea, in: inputOnSecond ? duoPrimary : duoSecondary)
            } else {
                let row = trainingRow(inputOnSecond ? [statusArea, inputColumn] : [inputColumn, statusArea],
                                      equal: true, alignment: .fill)
                column.addArrangedSubview(row)
                landscapeRow = row
            }
            NSLayoutConstraint.activate(landscapeConstraints)
        } else {
            if let header { mainArea.insertArrangedSubview(header, at: 0) }
            mainArea.addArrangedSubview(expressionPanel)
            layoutSoloStatus(wide: false)
            column.addArrangedSubview(mainArea)
            column.addArrangedSubview(inputArea)
        }
        portraitInputHeight?.isActive = !useTwoColumns
        column.setNeedsLayout()
        inputArea.setNeedsLayout()
        if movingKeypad, !UIAccessibility.isReduceMotionEnabled {
            let transition = CATransition()
            transition.type = .push
            transition.subtype = keypadRight ? .fromRight : .fromLeft
            transition.duration = 0.18
            transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
            (split ? duoLayout : landscapeRow)?.layer.add(transition, forKey: "keypadSide")
        }
    }

    private func buildSoloHeader() {
        let header = AppHeaderView(title: "", onBack: { [weak self] in self?.onBack?() })
        self.header = header
        header.accessibilityIdentifier = "game.header"
        for item in [levelLabel, examplesLabel, scoreLabel] {
            item.numberOfLines = 1
            item.adjustsFontSizeToFitWidth = true
            item.minimumScaleFactor = 0.55
        }
        headerInformation.addArrangedSubview(levelLabel)
        headerInformation.addArrangedSubview(examplesLabel)
        header.replaceTitle(with: trainingRow([headerInformation, scoreLabel], spacing: 8))
        let compactHeight = header.heightAnchor.constraint(equalToConstant: AppMetrics.headerHeight)
        compactHeight.priority = .init(999)
        compactHeight.isActive = true
        mainArea.insertArrangedSubview(header, at: 0)
    }

    private func layoutSoloStatus(wide: Bool, allowKeypadMove: Bool = true) {
        for stack in [statusActions, moveRow] {
            stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        }
        for view in [clock, statusActions, changeInput, nameHost, moveRow] as [UIView] {
            view.removeFromSuperview()
        }

        name.setContentHuggingPriority(wide ? .init(1) : .defaultHigh, for: .vertical)
        headerInformation.axis = wide ? .horizontal : .vertical
        headerInformation.distribution = wide ? .fillEqually : .fill
        headerInformation.alignment = wide ? .center : .leading
        for item in [levelLabel, examplesLabel, scoreLabel] {
            item.textAlignment = wide ? .center : .natural
        }
        headerBalance?.isActive = false
        headerBalance = headerInformation.widthAnchor.constraint(equalTo: scoreLabel.widthAnchor, multiplier: wide ? 2 : 1)
        headerBalance?.priority = .init(999)
        headerBalance?.isActive = true

        for button in [skips!, hints!] {
            button.setContentSpacing(14)
            button.setContentInsets(.init(top: 10, left: 20, bottom: 10, right: 20), minimumHeight: 50)
        }

        if wide {
            if allowKeypadMove, let moveKeypad {
                moveKeypad.setIcon(keypadSide == true ? .backward : .forward)
                let actions: [UIView] = keypadSide == true
                    ? [skips, hints, UIView(), changeInput, moveKeypad]
                    : [moveKeypad, changeInput, UIView(), skips, hints]
                actions.forEach { statusActions.addArrangedSubview($0) }
            } else {
                [changeInput, UIView(), skips, hints].forEach { statusActions.addArrangedSubview($0) }
            }
            statusActions.isLayoutMarginsRelativeArrangement = true
            statusActions.directionalLayoutMargins = .init(top: 0, leading: 2, bottom: 0, trailing: 2)
            [nameHost, statusActions].forEach { statusArea.addArrangedSubview($0) }
            statusArea.isLayoutMarginsRelativeArrangement = false
            statusArea.spacing = 0
        } else {
            [skips, nameHost, hints].forEach { statusActions.addArrangedSubview($0) }
            expressionPanel.addSubview(changeInput)
            NSLayoutConstraint.activate([
                changeInput.leadingAnchor.constraint(equalTo: expressionPanel.leadingAnchor, constant: 8),
                changeInput.bottomAnchor.constraint(equalTo: expressionPanel.bottomAnchor, constant: -8)
            ])
            mainArea.addArrangedSubview(clock)
            mainArea.addArrangedSubview(statusActions)
        }
    }

    private func key(_ caption: String, _ value: String, icon: AppIcon? = nil,
                     utility: Bool = false, iconOnly: Bool = false) -> AppButton {
        let kind: AppButton.Kind = iconOnly ? (utility ? .icon : .keypadIcon) : (utility ? .dialog : .playerKey)
        let button = AppButton(title: caption, icon: icon, kind: kind, balancesIcon: false) { [weak self] in
            self?.action?(value)
        }
        button.setContentInsets(.init(top: utility ? 3 : 0, left: 4, bottom: utility ? 3 : 0, right: 4),
                                minimumHeight: utility ? 32 : 18)
        button.label.adjustsFontSizeToFitWidth = true
        button.label.minimumScaleFactor = 0.4
        if value == "sign" || value == "." { button.accessibilityLabel = TrainingText.text(value == "sign" ? "ct_sign" : "ct_decimal_point") }
        button.apply(settings: settings)
        buttons.append(button)
        return button
    }

    private func rebuildDigits() {
        keys.arrangedSubviews.forEach { $0.removeFromSuperview() }
        digitLayout = settings.numpad123
        let digits = settings.numpad123 ? [["1","2","3"],["4","5","6"],["7","8","9"]] : [["7","8","9"],["4","5","6"],["1","2","3"]]
        for values in digits {
            keys.addArrangedSubview(trainingRow(values.map { key($0, $0) }, equal: true, alignment: .fill))
        }
        let sign = key("±", "sign")
        let point = key(".", ".")
        let zero = key("0", "0")
        if player == nil {
            let extra = trainingRow([sign, point], equal: true, alignment: .fill)
            let erase = key(MainText.text("backspace"), "backspace", icon: .backspace, iconOnly: true)
            keys.addArrangedSubview(trainingRow([extra, zero, erase], equal: true, alignment: .fill))
        } else {
            keys.addArrangedSubview(trainingRow([sign, zero, point, key("⌫", "backspace")], equal: true, alignment: .fill))
        }
        buttons.removeAll { !$0.isDescendant(of: self) }
    }

    private func rebuildChoices(_ values: [Decimal]) {
        lastChoices = values
        choices.arrangedSubviews.forEach { $0.removeFromSuperview() }
        choiceButtons = values.map { value in
            let caption = TrainingFormula.number(value)
            return key(caption, "choice:" + caption)
        }
        for start in stride(from: 0, to: choiceButtons.count, by: 2) {
            choices.addArrangedSubview(trainingRow(Array(choiceButtons[start..<min(start + 2, choiceButtons.count)]), equal: true, alignment: .fill))
        }
        buttons.removeAll { !$0.isDescendant(of: self) }
    }

    func render(_ state: TrainingPlayer, game: TrainingGame, settings: AppSettings,
                enabled: Bool, acceptsInput: Bool, daily: DailyProgress?) {
        self.settings = settings
        if digitLayout != settings.numpad123 { rebuildDigits() }
        if lastChoices != state.choices { rebuildChoices(state.choices) }
        if appliedSettings != settings {
            appliedSettings = settings
            let palette = ThemePalette(settings: settings)
            for item in [name, progress, expression, answer] { item.apply(settings: settings); item.textColor = palette.text }
            expressionView.apply(settings: settings, role: player == nil ? .expression : .playerExpression, player: player)
            correction.setReadOnlyColor(palette.text)
            booleanInput.apply(settings: settings)
            clock.apply(settings: settings)
            buttons.forEach { $0.apply(settings: settings) }
            if let header {
                header.apply(settings: settings)
                for item in [levelLabel, examplesLabel, scoreLabel] {
                    item.apply(settings: settings)
                    item.textColor = palette.headerText
                }
            }
            moveKeypad?.apply(settings: settings)
            back.apply(settings: settings)
        }
        for button in buttons where button !== hints && button !== skips && !choiceButtons.contains(button) {
            button.isEnabled = enabled
            button.isUserInteractionEnabled = acceptsInput
        }
        for (index, button) in choiceButtons.enumerated() {
            let rejected = state.rejected.contains("choice:" + TrainingFormula.number(state.choices[index]))
            button.isEnabled = enabled && !rejected
            button.isUserInteractionEnabled = acceptsInput && !rejected
        }
        let isBoolean = state.input == GameInputMode.boolean.rawValue
        let rejectedBoolean = state.rejectedBoolean
        booleanInput.setButtonsEnabled(enabled && isBoolean, rejected: rejectedBoolean, acceptsInput: acceptsInput)

        name.text = state.exampleName
        progress.text = TrainingText.format("ct_level", state.level) + " · \(state.solved % game.perLevel) / \(game.perLevel)"
        let source = state.generated?.expression
        if let source {
            if lastExpression != source {
                lastExpression = source
                expression.text = customEquation(source)
            }
        } else {
            lastExpression = nil
            expression.text = nil
        }
        if source == nil {
            answer.text = nil
        } else if isBoolean {
            answer.text = TrainingFormula.number(state.proposal)
        } else {
            answer.text = state.typed.isEmpty ? "?" : state.typed
        }
        formattedEquation.setReadOnlyText((expression.text ?? "") + (answer.text ?? ""))
        expressionView.setNeedsLayout()
        if source != nil, let attempt = state.attemptID {
            expressionView.animateNewExample(id: attempt.uuidString, animateFirst: true)
        }
        booleanInput.isHidden = !isBoolean
        if isBoolean, rejectedBoolean != nil, let generated = state.generated {
            let font = BooleanCorrectionAppearance.font(settings: settings, traits: correction.traitCollection,
                                                        multiplayer: player != nil)
            if correctionFont != font {
                correctionFont = font
                correction.setReadOnlyFont(font, color: correction.notationColor)
                correction.invalidateIntrinsicContentSize()
            }
            correction.setReadOnlyText(customEquation(generated.expression) + TrainingFormula.number(generated.answer))
            if BooleanCorrectionAppearance.updateVisibility(of: correction, showing: true) {
                booleanInput.resetCorrectionScroll()
            }
        } else {
            BooleanCorrectionAppearance.updateVisibility(of: correction, showing: false)
        }
        keys.isHidden = state.input != 0
        choices.isHidden = state.input != 1
        if let previousInputMode, previousInputMode != state.input {
            animateInputModeChange()
        }
        previousInputMode = state.input
        hints.label.text = String(state.hints)
        skips.label.text = String(state.skips)
        for (button, width) in [(hints!, hintWidth!), (skips!, skipWidth!)] {
            let icon = button === hints ? AppIcon.hint : AppIcon.skip
            let textWidth = ceil(((button.label.text ?? "") as NSString).size(withAttributes: [.font: button.label.font!]).width)
            width.constant = 40 + 14 + min(40, icon.image?.size.width ?? 24) + textWidth
        }
        hints.accessibilityLabel = CatalogText.ui("hint") + " " + String(state.hints)
        skips.accessibilityLabel = CatalogText.ui("skip") + " " + String(state.skips)
        hints.isEnabled = enabled && (state.hints > 0 || state.revealed)
        skips.isEnabled = enabled && state.skips > 0
        hints.isUserInteractionEnabled = acceptsInput && hints.isEnabled
        skips.isUserInteractionEnabled = acceptsInput && skips.isEnabled
        renderStatus(state, game: game, daily: daily)
    }

    private func animateInputModeChange() {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let transition = CATransition()
        transition.type = .push
        transition.subtype = .fromRight
        transition.duration = 0.1
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        inputArea.layer.add(transition, forKey: "inputModeChange")
    }

    private func renderStatus(_ state: TrainingPlayer, game: TrainingGame, daily: DailyProgress?) {
        clock.isHidden = daily == nil && game.mode >= 2
        levelLabel.text = TrainingText.format("ct_level", state.level)
        examplesLabel.isHidden = daily != nil

        if let daily {
            scoreLabel.text = "\(daily.solved) / \(daily.target)"
            clock.setProgress(Float(daily.solved) / Float(max(1, daily.target)), animated: false)
        } else if game.mode == 2 {
            examplesLabel.text = "\(state.solved)/\(game.target)"
            let elapsed = String(format: "%.1f", locale: AppNumberNotation.locale, state.elapsed)
            scoreLabel.text = TrainingText.format("ct_elapsed_seconds", elapsed)
        } else {
            examplesLabel.text = "\(state.solved % game.perLevel)/\(game.perLevel)"
            scoreLabel.text = MainText.text("activity_game_tv_score") + " " + TrainingFormula.number(state.score)
            if game.mode < 2 {
                let limit = Double(game.mode == 0 ? game.timeout : game.seconds)
                let elapsed = game.mode == 0 ? state.elapsed - state.lastCorrect : state.elapsed
                clock.setProgress(Float((limit - elapsed) / max(1, limit)), animated: false)
            }
        }
    }
}


private func customEquation(_ source: String) -> String {
    source.trimmingCharacters(in: .whitespacesAndNewlines) + "="
}
