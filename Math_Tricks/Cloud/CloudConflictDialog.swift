import UIKit

@MainActor
enum CloudConflictDialog {
    @discardableResult
    static func show(from presenter: UIViewController, automatically: Bool = false) -> Bool {
        let cloud = CloudSync.shared
        guard cloud.canPresentConflict, let conflict = cloud.conflict, presenter.viewIfLoaded?.window != nil,
              presenter.presentedViewController == nil,
              !automatically || cloud.hasUnofferedConflict else { return false }
        let themed = presenter as? ThemedViewController
        let data = themed?.data ?? AppDataStore.shared
        let settings = themed?.appearanceSettings ?? data.snapshot?.settings ?? data.launchSettings
        let custom = conflict.choosingCustom
        let local = custom ? TrainingText.text("ct_sync_choose_local") : CloudText.text("chooseLocal")
        let remote = custom ? TrainingText.text("ct_sync_choose_cloud") : CloudText.text("chooseCloud")
        let title = custom ? TrainingText.text("ct_sync_conflict_title") : CloudText.text("coins")
        func choose(_ keepLocal: Bool, from presenter: UIViewController?) {
            guard cloud.conflict?.id == conflict.id else { return }
            cloud.resolveConflict(keepLocal: keepLocal, choosingCustom: custom)
            if let presenter, custom, cloud.conflict?.id == conflict.id, cloud.conflict?.choosingCustom == false {
                show(from: presenter)
            }
        }
        var actions: [AppDialogViewController.Action] = [
            .init(title: local, handler: { [weak presenter] in choose(true, from: presenter) }),
            .init(title: remote, handler: { [weak presenter] in choose(false, from: presenter) }),
            .init(title: CloudText.text("later"), handler: {}, isSecondary: true)
        ]
        if !cloud.isConflictWarningSuppressed(choosingCustom: custom) {
            actions.append(.init(title: CloudText.text("dontShowAgain"), handler: {
                cloud.suppressConflictWarning(choosingCustom: custom)
            }, isSecondary: true))
        }
        let dialog = AppDialogViewController(title: title, message: "", actions: actions,
            data: data, actionLayout: .fixedFooter, contentPadding: 12)
        dialog.setTrainingContent(comparison(conflict, settings: settings))
        cloud.markConflictOffered()
        presenter.present(dialog, animated: false)
        return true
    }

    private static func comparison(_ conflict: CloudSync.Conflict, settings: AppSettings) -> UIView {
        let appearance = TrainingAppearance(settings: settings)
        let column = trainingColumn(spacing: 8)
        func pair(_ left: String, _ right: String, emphasized: Bool = false) {
            let bold = emphasized || left != right
            column.addArrangedSubview(trainingRow([
                appearance.caption(left, size: 14, bold: bold),
                appearance.caption(right, size: 14, bold: bold)
            ], spacing: 12, equal: true, alignment: .top))
        }
        func label(_ title: String) { column.addArrangedSubview(appearance.caption(title, size: 15, bold: true)) }
        let explanation = conflict.choosingCustom ? "progressHelpCustom" : "progressHelpWallet"
        column.addArrangedSubview(appearance.caption(CloudText.text(explanation), color: appearance.secondary))
        pair(CloudText.text("local"), CloudText.text("remote"), emphasized: true)
        if conflict.choosingCustom {
            let local = conflict.local.customTraining ?? TrainingCloudContent()
            let remote = conflict.remote.customTraining ?? TrainingCloudContent()
            label(TrainingText.text("ct_examples"))
            let localExamples = local.examples.filter { !$0.value.deleted }
            let remoteExamples = remote.examples.filter { !$0.value.deleted }
            let examples = orderedKeys(localExamples, remoteExamples)
            if examples.isEmpty { pair("—", "—") }
            for key in examples {
                let a = localExamples[key], b = remoteExamples[key]
                pair(exampleText(a, comparing: b), exampleText(b, comparing: a), emphasized: a != b)
            }
            label(TrainingText.text("ct_games"))
            let localGames = local.games.filter { !$0.value.deleted }.mapValues(\.configuration)
            let remoteGames = remote.games.filter { !$0.value.deleted }.mapValues(\.configuration)
            let games = orderedKeys(localGames, remoteGames)
            if games.isEmpty { pair("—", "—") }
            for key in games {
                let a = localGames[key], b = remoteGames[key]
                pair(gameText(a, comparing: b), gameText(b, comparing: a))
            }
            column.addArrangedSubview(appearance.caption(TrainingText.text("ct_cloud_conflict"), color: appearance.secondary))
        } else {
            let local = conflict.local, remote = conflict.remote
            for (key, a, b) in [
                ("coins", local.coins, remote.coins),
                ("unlocks", Int64(local.coinUnlocks.count), Int64(remote.coinUnlocks.count)),
                ("solved", local.stats["totalSolved"] ?? 0, remote.stats["totalSolved"] ?? 0),
                ("maxLevel", local.records["maxLevel"] ?? 5, remote.records["maxLevel"] ?? 5)
            ] {
                label(CloudText.text(key))
                pair(a.formatted(), b.formatted())
            }
            column.addArrangedSubview(appearance.caption(CloudText.text("comparisonHelp"), color: appearance.secondary))
        }
        return column
    }

    private static func orderedKeys<Item: Equatable>(_ local: [String: Item], _ remote: [String: Item]) -> [String] {
        Set(local.keys).union(remote.keys).sorted { a, b in
            let changedA = local[a] != remote[a], changedB = local[b] != remote[b]
            return changedA == changedB ? a < b : changedA
        }
    }

    private static func exampleText(_ item: TrainingCloudContent.Example?, comparing other: TrainingCloudContent.Example?) -> String {
        guard let item else { return "—" }
        let source = item.definition.formula
        var lines = item.name == source || item.name.isEmpty ? [] : [item.name]
        lines.append(TrainingFormula.displayNotation(source))
        if let other {
            if item.enabled != other.enabled {
                lines.append(TrainingText.text(item.enabled ? "ct_sync_in_use" : "ct_sync_not_in_use"))
            }
            for (index, operand) in item.definition.operands.enumerated() {
                let counterpart = other.definition.operands.indices.contains(index) ? other.definition.operands[index] : nil
                guard operand != counterpart else { continue }
                lines.append(TrainingText.format("ct_operand", String(TrainingDefinition.symbols[index])))
                for (key, value, previous) in [
                    ("ct_operand_min", operand.min, counterpart?.min),
                    ("ct_operand_max", operand.max, counterpart?.max),
                    ("ct_operand_step", operand.step, counterpart?.step),
                    ("ct_transform", operand.transform, counterpart?.transform)
                ] where value != previous {
                    lines.append(TrainingText.text(key) + " · " + TrainingFormula.displayNotation(value))
                }
            }
            if item.history != other.history {
                lines.append(TrainingText.text("ct_sync_history_differs"))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func gameText(_ item: TrainingCloudContent.Configuration?, comparing other: TrainingCloudContent.Configuration?) -> String {
        guard let item else { return "—" }
        let mode = TrainingText.modes[item.mode]
        var lines = item.name == mode ? [mode] : [item.name, mode]
        if let other {
            for (key, value, previous) in [
                ("ct_per_level", item.perLevel, other.perLevel),
                ("ct_start_level", item.startLevel, other.startLevel),
                ("ct_hint_count", item.hints, other.hints),
                ("ct_skip_count", item.skips, other.skips),
                ("ct_hints_per_level", item.hintsPerLevel, other.hintsPerLevel),
                ("ct_skips_per_level", item.skipsPerLevel, other.skipsPerLevel),
                ("ct_timeout", item.timeout, other.timeout),
                ("ct_seconds", item.seconds, other.seconds),
                ("ct_target", item.target, other.target)
            ] where value != previous {
                lines.append(TrainingText.text(key) + " · " + value.formatted())
            }
            if item.score != other.score {
                lines.append(TrainingText.text("ct_score_formula") + " · " + TrainingFormula.displayNotation(item.score))
            }
            if item.input != other.input {
                let input = ["ct_input_digits", "ct_input_choices", "ct_input_bool"][item.input]
                lines.append(TrainingText.text("ct_input") + " · " + TrainingText.text(input))
            }
        }
        return lines.joined(separator: "\n")
    }
}
