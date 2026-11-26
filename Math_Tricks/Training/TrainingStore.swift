import Foundation
import CryptoKit

nonisolated struct TrainingOperand: Codable, Equatable, Sendable {
    var min = "1", max = "10*L", step = "1", transform = "R"
}
nonisolated struct TrainingDefinition: Codable, Equatable, Sendable {
    static let symbols = Array("ABCDEFGHIJKMNOPQSTUVWXYZ")
    var formula = "A+B"
    var operands = [TrainingOperand(), TrainingOperand()]
    func generate(level: Int) throws -> TrainingGenerated {
        guard (1...Self.symbols.count).contains(operands.count) else { throw TrainingFormulaError(key: "operand_count") }
        let expression = try TrainingFormula.compile(formula)
        let rules = try operands.map { try [$0.min, $0.max, $0.step, $0.transform].map(TrainingFormula.compile) }
        var last: Error = TrainingFormulaError(key: "fallback")
        for _ in 0..<512 {
            do {
                var vars: [String: Decimal] = ["L": Decimal(level)]
                for (i, rule) in rules.enumerated() {
                    let lo = try TrainingFormula.decimal(rule[0].value(vars)), hi = try TrainingFormula.decimal(rule[1].value(vars))
                    let step = try TrainingFormula.decimal(rule[2].value(vars)); let key = String(Self.symbols[i])
                    guard lo <= hi else { throw TrainingFormulaError(key: "operand_range", detail: key) }
                    guard step > 0 else { throw TrainingFormulaError(key: "operand_step", detail: key) }
                    let count = TrainingFormula.rounded((hi - lo) / step, scale: 0, mode: .down)
                    guard count <= Decimal(Int64.max - 1), count >= 0 else { throw TrainingFormulaError(key: "limit") }
                    var withRandom = vars
                    withRandom["R"] = lo + Decimal(Int64.random(in: 0...NSDecimalNumber(decimal: count).int64Value)) * step
                    vars[key] = try TrainingFormula.decimal(rule[3].value(withRandom))
                }
                return TrainingGenerated(expression: TrainingFormula.substitute(formula, vars), answer: try TrainingFormula.decimal(expression.value(vars)))
            } catch { last = error }
        }
        throw last
    }
    static func loadTemplates() throws -> [String: Self] {
        guard let url = Bundle.main.url(forResource: "TrainingTemplates", withExtension: "json") else { throw TrainingFormulaError(key: "fallback") }
        return try JSONDecoder().decode([String: Self].self, from: Data(contentsOf: url))
    }
}
nonisolated struct TrainingExample: Codable, Equatable, Identifiable, Sendable {
    var id = UUID(), name = "", enabled = true
    var cloudID: String?
    var persistentID: String { cloudID ?? id.uuidString.lowercased() }
    var definition = TrainingDefinition()
    var history: [TrainingDefinition] = []
    var displayName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? definition.formula : name
    }
}
nonisolated struct TrainingGenerated: Codable, Sendable {
    var expression: String
    var answer: Decimal
}
nonisolated struct TrainingGame: Codable, Equatable, Identifiable, Sendable {
    var id = UUID(), name = "", scoreFormula = "10*L"
    var cloudID: String?
    var persistentID: String { cloudID ?? id.uuidString.lowercased() }
    var mode = 0, seconds = 60, timeout = 15, perLevel = 10, target = 30, startLevel = 1, input = 0
    var hints = 5, skips = 5, hintsPerLevel = 1, skipsPerLevel = 1
    var displayName: String {
        guard name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return name }
        let modes = TrainingText.modes
        return modes.indices.contains(mode) ? modes[mode] : name
    }
    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.utf16.count <= 80,
              (0...3).contains(mode), (0...2).contains(input), (1...86400).contains(seconds), (1...3600).contains(timeout),
              (1...10000).contains(perLevel), (1...100000).contains(target), (1...1000000).contains(startLevel),
              [hints, skips, hintsPerLevel, skipsPerLevel].allSatisfy({ (0...1000000).contains($0) }) else { throw TrainingFormulaError(key: "fallback") }
        if mode != 2 { _ = try TrainingFormula.evaluate(scoreFormula, ["L": 1, "T": 1, "S": 1, "C": 1, "E": 0, "V": 1]) }
    }
}
nonisolated struct TrainingResult: Codable, Identifiable, Sendable {
    var id: UUID, gameID: UUID, date: Date, score: Decimal, solved: Int, errors: Int, level: Int, elapsed: Double, completed: Bool
    var cloudID: String? = nil
}

/// Account-scoped custom content with the same portable payload as Android.
@MainActor final class TrainingStore {
    static let shared = TrainingStore()
    static let changed = Notification.Name("TrainingStoreChanged")
    struct Document: Codable {
        var examples: [TrainingExample] = [], games: [TrainingGame] = [], results: [TrainingResult] = []
        var recordResets: [String: Date] = [:]
        var cloud: TrainingCloudContent?
        var owner: String?
        var statisticsResetAt: Int64?
        var receipts: [String: Bool]?
        var pendingSolved: [String: Bool]?
    }
    private(set) var content = Document()
    private(set) var generation: Int64 = 0
    private var loadError: Error?
    private let url: URL
    var owner: String { content.owner ?? "" }
    private init() {
        url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CustomTraining/content.json")
        do {
            if FileManager.default.fileExists(atPath: url.path) { content = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url)) }
        } catch { loadError = error }
    }
    func checkLoaded() throws { if let loadError { throw loadError } }
    private func persist(_ next: Document) throws {
        let bytes = try JSONEncoder().encode(next)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: [.atomic,.completeFileProtectionUntilFirstUserAuthentication]); content = next
        generation += 1; NotificationCenter.default.post(name:Self.changed,object:self)
    }
    func change(_ update: (inout Document) -> Void) throws {
        try checkLoaded()
        var next = content; update(&next)
        var wire = try snapshot(next)
        // Keep deletion identities and explicit graph-clear markers across devices.
        let now = Int64(Date().timeIntervalSince1970*1000)
        for game in content.games {
            let before = content.results.filter { $0.gameID == game.id }
            let after = next.results.filter { $0.gameID == game.id }
            if !before.isEmpty && after.isEmpty {
                wire.games[game.persistentID]?.clearAt = now
                wire.games[game.persistentID]?.recordResetAt = now
                wire.results = wire.results.filter { $0.value.game_uuid != game.persistentID }
            }
        }
        try wire.validate(); next.cloud = wire; try persist(next)
    }
    func snapshot() throws -> TrainingCloudContent { try checkLoaded(); return try snapshot(content) }
    private func snapshot(_ document: Document) throws -> TrainingCloudContent {
        var out = document.cloud ?? TrainingCloudContent()
        let examples = Set(document.examples.map(\.persistentID)), games = Set(document.games.map(\.persistentID))
        for key in out.examples.keys where !examples.contains(key) { out.examples[key]!.deleted = true }
        for key in out.games.keys where !games.contains(key) { out.games[key]!.deleted = true }
        for e in document.examples { out.examples[e.persistentID] = .init(name:e.name,deleted:false,enabled:e.enabled,definition:e.definition,history:e.history) }
        for g in document.games {
            let old = out.games[g.persistentID]
            let reset = Int64((document.recordResets[g.id.uuidString]?.timeIntervalSince1970 ?? 0)*1000)
            out.games[g.persistentID] = .init(name:g.name,deleted:false,configuration:.init(g),clearAt:old?.clearAt ?? 0,recordResetAt:max(reset,old?.recordResetAt ?? 0))
        }
        out.results = [:]
        for r in document.results {
            guard let g = document.games.first(where: { $0.id == r.gameID }) else { continue }
            let created = Int64(r.date.timeIntervalSince1970*1000)
            guard created > max(document.statisticsResetAt ?? 0,out.games[g.persistentID]?.clearAt ?? 0) else { continue }
            let key = r.cloudID ?? r.id.uuidString.lowercased()
            if let original = document.cloud?.results[key] { out.results[key] = original; continue }
            out.results[key] = .init(game_uuid:g.persistentID,game_name:g.name,score:NSDecimalNumber(decimal:r.score).stringValue,mode:g.mode,solved:r.solved,errors:r.errors,level:r.level,elapsed_ms:Int64(r.elapsed*1000),completed:r.completed ? 1 : 0,created_at:created)
        }
        // Retain results for deleted games so deleting a configuration does not erase its statistics.
        for (key,row) in document.cloud?.results ?? [:] where !games.contains(row.game_uuid) { out.results[key] = row }
        try out.validate(); return out
    }
    func apply(_ wire: TrainingCloudContent, owner: String? = nil, reset: Int64? = nil, discardPending: Bool = false) throws {
        try checkLoaded(); try wire.validate()
        var next = Document(); next.receipts = content.receipts; next.pendingSolved = discardPending ? [:] : content.pendingSolved; next.owner = owner ?? content.owner; next.cloud = wire; next.statisticsResetAt = reset ?? content.statisticsResetAt
        for (key,e) in wire.examples.sorted(by: { $0.key < $1.key }) where !e.deleted {
            var value = TrainingExample(); value.id = try TrainingCloudContent.uuid(key); value.cloudID = key
            value.name = e.name; value.enabled = e.enabled; value.definition = e.definition; value.history = e.history; next.examples.append(value)
        }
        for (key,g) in wire.games.sorted(by: { $0.key < $1.key }) where !g.deleted {
            let value = try g.configuration.native(key); next.games.append(value)
            if g.recordResetAt > 0 { next.recordResets[value.id.uuidString] = Date(timeIntervalSince1970:Double(g.recordResetAt)/1000) }
        }
        for (key,r) in wire.results {
            guard let score = Decimal(string:r.score,locale:Locale(identifier:"en_US_POSIX")), r.created_at > max(next.statisticsResetAt ?? 0,wire.games[r.game_uuid]?.clearAt ?? 0) else { continue }
            next.results.append(TrainingResult(id:try TrainingCloudContent.uuid(key),gameID:try TrainingCloudContent.uuid(r.game_uuid),date:Date(timeIntervalSince1970:Double(r.created_at)/1000),score:score,solved:r.solved,errors:r.errors,level:r.level,elapsed:Double(r.elapsed_ms)/1000,completed:r.completed == 1,cloudID:key))
        }
        let clearRun = (next.statisticsResetAt ?? 0) > (content.statisticsResetAt ?? 0)
        try persist(next)
        if clearRun { UserDefaults.standard.removeObject(forKey:TrainingRun.storageKey) }
    }
    private func ownerURL(_ uid: String) -> URL {
        let name = SHA256.hash(data:Data(uid.utf8)).map { String(format:"%02x",$0) }.joined()
        return url.deletingLastPathComponent().appendingPathComponent(name + ".json")
    }
    func switchOwner(_ uid: String, adoptingGuest: Bool = true) throws {
        try checkLoaded(); guard owner != uid else { return }
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(content).write(to:ownerURL(owner),options:.atomic)
        let path = ownerURL(uid)
        var next: Document
        if FileManager.default.fileExists(atPath:path.path) { next = try JSONDecoder().decode(Document.self,from:Data(contentsOf:path)) }
        else { next = owner.isEmpty && adoptingGuest ? content : Document() }
        next.owner = uid; try persist(next)
    }
    func save(_ value: TrainingExample) throws {
        try change { d in if let i = d.examples.firstIndex(where: { $0.id == value.id }) { d.examples[i] = value } else { d.examples.append(value) } }
    }
    func save(_ value: TrainingGame) throws {
        try value.validate()
        try change { d in if let i = d.games.firstIndex(where: { $0.id == value.id }) { d.games[i] = value } else { d.games.append(value) } }
    }
    func record(_ result: TrainingResult) throws {
        guard result.solved > 0 else { return }
        try change { d in if !d.results.contains(where: { $0.id == result.id }) { d.results.append(result) } }
    }
    func recordAttempt(_ player: TrainingPlayer, examples: [TrainingExample], solved: Bool, skipped: Bool = false) throws {
        guard let attemptID = player.attemptID, let exampleID = player.exampleID,
              let example = examples.first(where: { $0.id == exampleID }), let generated = player.generated,
              content.receipts?[attemptID.uuidString] != true else { return }
        let identity = try TrainingCloudContent.formulaKey(example)
        let mode = player.input == 1 ? 4 : player.input == 2 ? 2 : 0
        let elapsed = max(1,Int64(max(0,player.elapsed-player.exampleStarted)*1000))
        let errors = max(0,player.errors-(player.errorsAtStart ?? 0)), hints = player.revealed ? 1 : 0
        let clean = solved && errors == 0 && hints == 0 && !skipped
        var wire = try snapshot()
        func update(_ rows: inout [String:TrainingCloudContent.Statistic], level: Int) throws {
            let key = try TrainingCloudContent.rowKey(identity,String(level),mode)
            var row = rows[key] ?? .init(formula:identity,name:example.name,formulaText:example.definition.formula,values:[.number(Int64(level)),.number(Int64(mode)),.number(-1),.number(-1)] + Array(repeating:.number(0),count:8))
            if clean {
                if row.values[2].integer! < 0 { row.values[2] = .number(elapsed) }
                row.values[3] = .number(row.values[3].integer! < 0 ? elapsed : min(row.values[3].integer!,elapsed))
            }
            let amounts: [Int64] = [1,solved ? 1 : 0,clean ? 1 : 0,Int64(errors),Int64(hints),skipped ? 1 : 0,elapsed,clean ? elapsed : 0]
            for (i,n) in amounts.enumerated() { let sum = row.values[i+4].integer!.addingReportingOverflow(n); guard !sum.overflow else { throw CloudError.tooLarge }; row.values[i+4] = .number(sum.partialValue) }
            row.name = example.name; row.formulaText = example.definition.formula; rows[key] = row
        }
        try update(&wire.formulaStats,level:player.level)
        try update(&wire.formulaGroups,level:(player.level-1)/10*10+1)
        if clean {
            let expression = PracticeStatistics.normalizeExpression(generated.expression)
            let key = try TrainingCloudContent.rowKey(identity,expression,mode)
            var row = wire.exampleStats[key] ?? .init(formula:identity,name:example.name,formulaText:example.definition.formula,values:[.text(expression),.number(Int64(mode)),.number(elapsed),.number(elapsed)])
            row.values[3] = .number(min(row.values[3].integer!,elapsed)); wire.exampleStats[key] = row
        }
        try wire.validate()
        var next = content; next.cloud = wire
        if next.receipts == nil { next.receipts = [:] }; next.receipts![attemptID.uuidString] = true
        if solved { if next.pendingSolved == nil { next.pendingSolved = [:] }; next.pendingSolved![attemptID.uuidString] = true }
        try persist(next)
    }
    func flushPending(using data: AppDataStore) async throws {
        let uid = owner, progressGeneration = data.snapshot?.generation
        for id in (content.pendingSolved ?? [:]).keys.sorted() {
            guard content.pendingSolved?[id] == true else { continue }
            guard owner == uid else { throw CloudError.accountChanged }
            try await data.applyCustomAnswer(id:"custom-answer/"+id,expectedGeneration:progressGeneration,owner:uid)
            guard owner == uid else { throw CloudError.accountChanged }
            var next = content; next.pendingSolved?.removeValue(forKey:id); try persist(next)
        }
    }
    func clearGameStatistics(_ game: TrainingGame) throws {
        var wire = try snapshot()
        let reset = max(Int64(Date().timeIntervalSince1970*1000),(wire.games[game.persistentID]?.clearAt ?? 0)+1)
        wire.games[game.persistentID]?.clearAt = reset; wire.games[game.persistentID]?.recordResetAt = reset
        wire.results = wire.results.filter { $0.value.game_uuid != game.persistentID }
        try apply(wire)
    }
    func clearStatistics(at reset: Int64) throws {
        try apply(snapshot().withoutStatistics(at:reset),reset:reset,discardPending:true)
        UserDefaults.standard.removeObject(forKey:TrainingRun.storageKey)
    }
    func results(_ game: TrainingGame) -> [TrainingResult] { content.results.filter { $0.gameID == game.id }.sorted { $0.date > $1.date } }
    func best(_ game: TrainingGame) -> Decimal? {
        let after = content.recordResets[game.id.uuidString] ?? .distantPast
        let rows = results(game).filter { $0.date > after && (game.mode != 2 || $0.completed) }
        return game.mode == 2 ? rows.map { Decimal($0.elapsed) }.min() : rows.map(\.score).max()
    }
}
