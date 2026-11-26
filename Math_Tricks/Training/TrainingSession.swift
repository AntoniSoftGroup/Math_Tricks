import Foundation

nonisolated struct TrainingPlayer: Codable {
    var id = UUID()
    var generated: TrainingGenerated?
    var exampleID: UUID?, attemptID: UUID?
    var errorsAtStart: Int?
    var exampleName = "", typed = ""
    var choices: [Decimal] = [], rejected: [String] = []
    var proposal: Decimal = 0
    var score: Decimal = 0
    var solved = 0, errors = 0, streak = 0, level = 1, hints = 0, skips = 0, input = 0
    var elapsed: Double = 0, exampleStarted: Double = 0, lastCorrect: Double = 0
    var revealed = false, ended = false, completed = false
    var order: [UUID] = [], cursor = 0, recent: [String] = []
    var rejectedBoolean: Bool? { rejected.lazy.compactMap { Bool($0) }.first }
    init(game: TrainingGame) { level = game.startLevel; hints = game.hints; skips = game.skips; input = game.input }
    mutating func install(_ generated: TrainingGenerated, name: String) {
        self.generated = generated; attemptID = UUID(); errorsAtStart = errors; exampleName = name; typed = ""; revealed = false; rejected = []
        exampleStarted = elapsed; recent.append(generated.expression); recent = Array(recent.suffix(7))
        let text = TrainingFormula.number(generated.answer)
        let scale = text.split(separator: ".").dropFirst().first?.count ?? 0
        let unit = pow(Decimal(10), -scale)
        var values = [generated.answer]
        while values.count < 4 {
            let value = generated.answer + Decimal(Int.random(in: 1...9) * (Bool.random() ? 1 : -1)) * unit
            if !values.contains(value) { values.append(value) }
        }
        proposal = Bool.random() ? generated.answer : values[1]; choices = values.shuffled()
    }
    var expired: Bool { ended }
    mutating func tick(_ seconds: Double, game: TrainingGame) {
        guard !ended else { return }; elapsed += max(0, seconds)
        if (game.mode == 0 && elapsed - lastCorrect >= Double(game.timeout)) || (game.mode == 1 && elapsed >= Double(game.seconds)) {
            ended = true; completed = game.mode == 1
        }
    }
    mutating func wrong() { errors += 1; streak = 0 }
    mutating func correct(game: TrainingGame) throws {
        guard let generated, !ended else { return }
        let vars: [String: Decimal] = ["L": Decimal(level), "T": Decimal(max(0.001, elapsed - exampleStarted)), "S": Decimal(streak + 1), "C": Decimal(solved + 1), "E": Decimal(errors), "V": generated.answer]
        let points = game.mode == 2 ? 0 : try TrainingFormula.rounded(TrainingFormula.evaluate(game.scoreFormula, vars), scale: 6)
        if !revealed { score = min(1_000_000_000_000, max(-1_000_000_000_000, score + points)) }
        solved += 1; streak += 1; lastCorrect = elapsed
        if game.mode == 2 && solved >= game.target { ended = true; completed = true; return }
        let next = min(1_000_000, game.startLevel + solved / game.perLevel)
        if next > level { hints = min(1_000_000, hints + game.hintsPerLevel); skips = min(1_000_000, skips + game.skipsPerLevel) }
        level = next
    }
    func result(game: TrainingGame) -> TrainingResult {
        TrainingResult(id: id, gameID: game.id, date: Date(), score: game.mode == 2 ? Decimal(elapsed) : score, solved: solved, errors: errors, level: level, elapsed: elapsed, completed: completed)
    }
}
nonisolated struct TrainingRun: Codable {
    var game: TrainingGame, examples: [TrainingExample], players: [TrainingPlayer]
    var rope: Int, limit: Int
    var finished = false
    var multiplayer: Bool { players.count == 2 }
    @MainActor static var storageKey: String { "training.activeRun." + TrainingStore.shared.owner }
    @MainActor static func saved() -> Self? { UserDefaults.standard.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
    @MainActor func save() throws { UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.storageKey) }
}
