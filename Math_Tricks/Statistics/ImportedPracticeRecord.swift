import Foundation

/// Measurements retained by Android, without individual attempt history.
nonisolated struct ImportedPracticeRecord:Sendable {
    let id:String
    let expression:String?
    let trickID:Int?
    let level:Int?
    let input:Int64
    let first:TimeInterval?
    let best:TimeInterval?
    let solved:Int
    let clean:Int
    let errors:Int
    let hints:Int
    let attempts:Int
    var completeRange = false
    let total:TimeInterval
    var skipped:Int=0
    let cleanTime:TimeInterval
    var formulaKey: String? = nil
    var formulaCaption: String? = nil
    var isTrickRecord: Bool { trickID != nil || (formulaKey != nil && expression == nil) }
    func matches(input mode:GameInputMode?,levels:ClosedRange<Int>?)->Bool {
        let permitted:Bool
        switch mode {case .none:permitted=true;case .digits:permitted=input==0;case .choices:permitted=input==4;case .boolean:permitted=input==2}
        guard permitted else { return false }
        guard let levels, let level else { return true }
        return completeRange ? levels.lowerBound == level && levels.count == 10 : levels.contains(level)

    }
}

nonisolated extension AndroidProgressArchive {
    func practiceRecords(includeDetails: Bool = false)throws->[ImportedPracticeRecord] {
        var result:[ImportedPracticeRecord]=[]
        let groups=rows("game_trick_groups")
        let groupKeys=Set(groups.map{row in "\(row["trick"]?.integer ?? 0)/\(row["level"]?.integer ?? 0)/\(row["input_mode"]?.integer ?? -1)"})
        for (source,bucket) in [(rows("game_trick_records"),false),(groups,true)] {
        for row in source {
            guard let id=row["trick"]?.integer,let level=row["level"]?.integer,let input=row["input_mode"]?.integer else {throw ProgressError.invalidArchive}
            func count(_ key:String)throws->Int {
                guard let value=row[key]?.integer,(0...1_000_000_000_000).contains(value) else {throw ProgressError.invalidArchive};return Int(value)
            }
            func time(_ key:String)throws->Double? {
                guard let value=row[key]?.integer,(-1...1_000_000_000_000_000).contains(value) else {throw ProgressError.invalidArchive};return value>0 ? Double(value)/1000:nil
            }
            let solved=try count("solved"),clean=try count("clean"),attempts=try count("attempts")
            guard clean<=solved,solved<=attempts else {throw ProgressError.invalidArchive}
            let record=try ImportedPracticeRecord(id:String(id),expression:nil,trickID:Int(id),level:Int(level),input:input,first:time("first_time"),best:time("best_time"),solved:solved,clean:clean,errors:count("errors"),hints:count("hints"),attempts:attempts,completeRange:bucket,total:time("total_time") ?? 0,skipped:count("skipped"),cleanTime:time("clean_time") ?? 0)
            let groupKey="\(id)/\((level-1)/10*10+1)/\(input)"
            if includeDetails || bucket || !groupKeys.contains(groupKey) {result.append(record)}
        }
        }
        for row in rows("game_example_records") {
            guard let expression=row["expression"]?.string,let input=row["input_mode"]?.integer,let first=row["first_time"]?.integer,let best=row["best_time"]?.integer,first>=(-1),best>=(-1) else {throw ProgressError.invalidArchive}
            result.append(ImportedPracticeRecord(id:PracticeStatistics.normalizeExpression(expression),expression:expression,trickID:nil,level:nil,input:input,first:first>0 ? Double(first)/1000:nil,best:best>0 ? Double(best)/1000:nil,solved:0,clean:0,errors:0,hints:0,attempts:0,total:0,cleanTime:0))
        }
        // Bounded imported counters also keep all later aggregate additions safe.
        var total:Int64=0
        for record in result {
            for value in [record.solved,record.clean,record.errors,record.hints] {
                let addition=total.addingReportingOverflow(Int64(value));guard !addition.overflow,addition.partialValue <= (includeDetails ? 2_000_000_000_000_000 : 1_000_000_000_000_000) else {throw ProgressError.invalidArchive};total=addition.partialValue
            }
        }
        return result
    }
}

nonisolated extension TrainingCloudContent {
    func practiceRecords(includeDetails: Bool = false) throws -> [ImportedPracticeRecord] {
        try validate()
        func caption(_ row: Statistic) -> String {
            let formula = row.formulaText ?? ""
            let a = PracticeStatistics.normalizeExpression(row.name).lowercased(), b = PracticeStatistics.normalizeExpression(formula).lowercased()
            return formula.isEmpty || a == b ? row.name : row.name + " · " + formula
        }
        var out: [ImportedPracticeRecord] = []
        let groups = Set(formulaGroups.values.map { "\($0.formula)/\($0.values[0].integer!)/\($0.values[1].integer!)" })
        for (rows,bucket) in [(formulaGroups,true),(formulaStats,false)] {
            for row in rows.values {
                let v = row.values.map { $0.integer! }, level = Int(row.values[0].integer!)
                if !includeDetails && !bucket && groups.contains("\(row.formula)/\((level-1)/10*10+1)/\(v[1])") { continue }
                out.append(.init(id:row.formula,expression:nil,trickID:nil,level:level,input:v[1],first:v[2]>0 ? Double(v[2])/1000:nil,best:v[3]>0 ? Double(v[3])/1000:nil,solved:Int(v[5]),clean:Int(v[6]),errors:Int(v[7]),hints:Int(v[8]),attempts:Int(v[4]),completeRange:bucket,total:Double(v[10])/1000,skipped:Int(v[9]),cleanTime:Double(v[11])/1000,formulaKey:row.formula,formulaCaption:caption(row)))
            }
        }
        for row in exampleStats.values {
            let text = row.values[0].string!, mode = row.values[1].integer!, first = row.values[2].integer!, best = row.values[3].integer!
            out.append(.init(id:row.formula+"/"+PracticeStatistics.normalizeExpression(text),expression:text,trickID:nil,level:nil,input:mode,first:Double(first)/1000,best:Double(best)/1000,solved:0,clean:0,errors:0,hints:0,attempts:0,total:0,cleanTime:0,formulaKey:row.formula,formulaCaption:caption(row)))
        }
        return out
    }
}
