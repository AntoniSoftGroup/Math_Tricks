import Foundation
import CryptoKit

/// Portable Android/iOS contract. Account identifiers and in-progress games are never exported.
nonisolated struct TrainingCloudContent: Codable, Equatable, Sendable {
    typealias Value = AndroidProgressArchive.Value
    struct Example: Codable, Equatable, Sendable {
        var name: String, deleted: Bool, enabled: Bool
        var definition: TrainingDefinition
        var history: [TrainingDefinition]
    }
    struct Configuration: Codable, Equatable, Sendable {
        var name: String, score: String
        var mode: Int, seconds: Int, timeout: Int, perLevel: Int, target: Int, startLevel: Int, input: Int
        var hints: Int, skips: Int, hintsPerLevel: Int, skipsPerLevel: Int
        init(_ game: TrainingGame) {
            name = game.name; score = game.scoreFormula; mode = game.mode; seconds = game.seconds; timeout = game.timeout
            perLevel = game.perLevel; target = game.target; startLevel = game.startLevel; input = game.input
            hints = game.hints; skips = game.skips; hintsPerLevel = game.hintsPerLevel; skipsPerLevel = game.skipsPerLevel
        }
        func native(_ key: String) throws -> TrainingGame {
            var g = TrainingGame(); g.id = try TrainingCloudContent.uuid(key); g.cloudID = key; g.name = name; g.scoreFormula = score
            g.mode = mode; g.seconds = seconds; g.timeout = timeout; g.perLevel = perLevel; g.target = target; g.startLevel = startLevel; g.input = input
            g.hints = hints; g.skips = skips; g.hintsPerLevel = hintsPerLevel; g.skipsPerLevel = skipsPerLevel
            return g
        }
    }
    struct Game: Codable, Equatable, Sendable {
        var name: String, deleted: Bool, configuration: Configuration
        var clearAt: Int64, recordResetAt: Int64
    }
    struct Result: Codable, Equatable, Sendable {
        var game_uuid: String, game_name: String, score: String
        var mode: Int, solved: Int, errors: Int, level: Int, elapsed_ms: Int64, completed: Int, created_at: Int64
    }
    struct Statistic: Codable, Equatable, Sendable {
        var formula: String, name: String, formulaText: String?
        var values: [Value]
    }
    var examples: [String: Example] = [:], games: [String: Game] = [:], results: [String: Result] = [:]
    var formulaStats: [String: Statistic] = [:], formulaGroups: [String: Statistic] = [:], exampleStats: [String: Statistic] = [:]
    var isEmpty: Bool { examples.values.allSatisfy(\.deleted) && games.values.allSatisfy(\.deleted) && results.isEmpty && formulaStats.isEmpty && formulaGroups.isEmpty && exampleStats.isEmpty }
    static func uuid(_ text: String) throws -> UUID {
        let raw = text.replacingOccurrences(of: "-", with: "")
        guard [32,36].contains(text.count), raw.count == 32, raw.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw CloudError.invalid }
        let parts = [8,4,4,4,12]; var offset = raw.startIndex
        let formatted = parts.map { n -> String in let end = raw.index(offset, offsetBy: n); defer { offset = end }; return String(raw[offset..<end]) }.joined(separator: "-")
        guard let value = UUID(uuidString: formatted) else { throw CloudError.invalid }; return value
    }
    static func canonicalData<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        // Android's JSONObject.quote escapes forward slashes in both statistics keys.
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
    func encoded() throws -> Data {
        try validate(); let bytes = try Self.canonicalData(self)
        guard bytes.count <= CloudProgress.rawLimit else { throw CloudError.tooLarge }; return bytes
    }
    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= CloudProgress.rawLimit else { throw CloudError.tooLarge }
        let value = try JSONDecoder().decode(Self.self, from: bytes); try value.validate(); return value
    }
    func validate() throws {
        for count in [examples.count,games.count,results.count,formulaStats.count,formulaGroups.count,exampleStats.count] { guard count <= 200_000 else { throw CloudError.tooLarge } }
        func ids(_ keys: Dictionary<String, Example>.Keys) throws { var used = Set<UUID>(); for key in keys { guard try used.insert(Self.uuid(key)).inserted else { throw CloudError.invalid } } }
        try ids(examples.keys)
        var usedGames = Set<UUID>(), usedResults = Set<UUID>()
        func definition(_ d: TrainingDefinition) throws {
            guard !d.formula.isEmpty, d.formula.utf16.count <= 512, (1...TrainingDefinition.symbols.count).contains(d.operands.count) else { throw CloudError.invalid }
            _ = try TrainingFormula.compile(d.formula)
            for o in d.operands { for text in [o.min,o.max,o.step,o.transform] { guard text.utf16.count <= 512 else { throw CloudError.invalid }; _ = try TrainingFormula.compile(text) } }
        }
        for row in examples.values {
            guard !row.name.isEmpty, row.name.utf16.count <= 80, row.history.count <= 20 else { throw CloudError.invalid }
            try definition(row.definition); for old in row.history { try definition(old) }
        }
        for (key,row) in games {
            guard try usedGames.insert(Self.uuid(key)).inserted, row.clearAt >= 0, row.recordResetAt >= 0 else { throw CloudError.invalid }
            try row.configuration.native(key).validate()
        }
        for (key,row) in results {
            guard try usedResults.insert(Self.uuid(key)).inserted, row.game_name.utf16.count <= 80, (0...3).contains(row.mode), row.solved > 0, row.errors >= 0,
                  (1...1_000_000).contains(row.level), row.elapsed_ms >= 0, row.created_at >= 0, [0,1].contains(row.completed),
                  row.score.count <= 128, row.score.range(of:"^-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$",options:.regularExpression) != nil, let score = Decimal(string: row.score, locale: Locale(identifier: "en_US_POSIX")), !score.isNaN, abs(score) <= 1_000_000_000_000, row.elapsed_ms <= 1_000_000_000_000_000 else { throw CloudError.invalid }
            _ = try Self.uuid(row.game_uuid)
        }
        for (rows,isExample) in [(formulaStats,false),(formulaGroups,false),(exampleStats,true)] {
            var total: Int64 = 0
            for row in rows.values {
                guard row.formula.range(of: "^[a-fA-F0-9-]{32,36}:[a-f0-9]{64}$", options: .regularExpression) != nil,
                      row.name.utf16.count <= 80, (row.formulaText?.utf16.count ?? 0) <= 512, row.values.count == (isExample ? 4 : 12),
                      [0,2,4].contains(row.values[1].integer ?? -1) else { throw CloudError.invalid }
                if isExample {
                    guard let text = row.values[0].string, !text.isEmpty, text.utf16.count <= 32768,
                          let first = row.values[2].integer, let best = row.values[3].integer, best > 0, best <= first else { throw CloudError.invalid }
                } else {
                    guard let level = row.values[0].integer, (1...1_000_000).contains(level),
                          row.values.enumerated().dropFirst(2).allSatisfy({ ($0.element.integer ?? Int64.min) >= ($0.offset < 4 ? -1 : 0) }),
                          row.values.dropFirst(2).allSatisfy({ ($0.integer ?? Int64.max) <= 1_000_000_000_000_000 }),
                          row.values[5].integer! <= row.values[4].integer!, row.values[6].integer! <= row.values[5].integer!, row.values[11].integer! <= row.values[10].integer! else { throw CloudError.invalid }
                    for value in row.values.dropFirst(4) {
                        let sum = total.addingReportingOverflow(value.integer!); guard !sum.overflow, sum.partialValue <= 1_000_000_000_000_000 else { throw CloudError.tooLarge }; total = sum.partialValue
                    }
                }
            }
        }
    }
    func sameDefinitions(_ other: Self?) -> Bool {
        let other = other ?? Self()
        let a = examples.filter { !$0.value.deleted }, b = other.examples.filter { !$0.value.deleted }
        return a == b && games.filter { !$0.value.deleted }.mapValues(\.configuration) == other.games.filter { !$0.value.deleted }.mapValues(\.configuration)
    }
    func replacingDefinitions(with preferred: Self?) -> Self {
        guard let preferred else { return self }
        var out = self; out.examples = preferred.examples; out.games = preferred.games
        for (key,var row) in examples where out.examples[key] == nil { row.deleted = true; out.examples[key] = row }
        for (key,var row) in games {
            if var selected = out.games[key] { selected.clearAt = max(selected.clearAt,row.clearAt); selected.recordResetAt = max(selected.recordResetAt,row.recordResetAt); out.games[key] = selected }
            else { row.deleted = true; out.games[key] = row }
        }
        out.filterResults(reset: 0); return out
    }
    func withoutStatistics(at reset: Int64) -> Self {
        var out = self; out.results = [:]; out.formulaStats = [:]; out.formulaGroups = [:]; out.exampleStats = [:]
        for key in out.games.keys { out.games[key]!.clearAt = max(reset,out.games[key]!.clearAt); out.games[key]!.recordResetAt = max(reset,out.games[key]!.recordResetAt) }
        return out
    }
    private mutating func filterResults(reset: Int64) {
        results = results.filter { $0.value.created_at > max(reset,games[$0.value.game_uuid]?.clearAt ?? 0) }
    }
    static func merge(_ a: Self?, _ b: Self?, base: Self?, localReset: Int64, remoteReset: Int64) throws -> Self? {
        guard let a else { return localReset > remoteReset ? b?.withoutStatistics(at:localReset) : b }
        guard let b else { return remoteReset > localReset ? a.withoutStatistics(at:remoteReset) : a }
        var out = a
        out.examples.merge(b.examples) { $0 == $1 ? $0 : $1 }
        out.games.merge(b.games) { left,right in var row = right; row.clearAt = max(left.clearAt,right.clearAt); row.recordResetAt = max(left.recordResetAt,right.recordResetAt); return row }
        out.results.merge(b.results) { left,_ in left }
        out.filterResults(reset:max(localReset,remoteReset))
        func rows(_ x: [String:Statistic], _ y: [String:Statistic], _ baseline: [String:Statistic]?, example: Bool) throws -> [String:Statistic] {
            if localReset != remoteReset { return localReset > remoteReset ? x : y }
            var result: [String:Statistic] = [:]
            for key in Set(x.keys).union(y.keys) {
                let left = x[key], right = y[key], old = baseline?[key]
                if let old, (left == nil && right == old) || (right == nil && left == old) { continue }
                guard var left, let right else { result[key] = left ?? right; continue }
                let first = old?.values[2].integer ?? ((right.values[2].integer ?? -1) > 0 ? right.values[2].integer! : left.values[2].integer!)
                let p = left.values[3].integer!, q = right.values[3].integer!
                left.values[2] = .number(first); left.values[3] = .number(p < 0 ? q : q < 0 ? p : min(p,q))
                if !example {
                    for i in 4..<12 {
                        let p = left.values[i].integer!, q = right.values[i].integer!
                        if let start = old?.values[i].integer {
                            let delta = max(0,p-start).addingReportingOverflow(max(0,q-start))
                            let sum = start.addingReportingOverflow(delta.partialValue)
                            guard !delta.overflow, !sum.overflow else { throw CloudError.tooLarge }; left.values[i] = .number(sum.partialValue)
                        } else { left.values[i] = .number(max(p,q)) }
                    }
                }
                if left.formulaText?.isEmpty != false { left.formulaText = right.formulaText }; result[key] = left
            }
            return result
        }
        out.formulaStats = try rows(a.formulaStats,b.formulaStats,base?.formulaStats,example:false)
        out.formulaGroups = try rows(a.formulaGroups,b.formulaGroups,base?.formulaGroups,example:false)
        out.exampleStats = try rows(a.exampleStats,b.exampleStats,base?.exampleStats,example:true)
        try out.validate(); return out
    }
    static func formulaKey(_ example: TrainingExample) throws -> String {
        let hash = SHA256.hash(data:try canonicalData(example.definition)).map { String(format:"%02x",$0) }.joined()
        return example.persistentID + ":" + hash
    }
    static func rowKey(_ formula: String, _ scope: String, _ input: Int) throws -> String {
        String(decoding:try canonicalData([Value.text(formula),.text(scope),.number(Int64(input))]),as:UTF8.self)
    }
}
