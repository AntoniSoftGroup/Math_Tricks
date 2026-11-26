import UIKit

func presentTrainingGameStatistics(_ game: TrainingGame, from screen: TrainingScreen, onClear: @escaping () -> Void) {
    let results = Array(TrainingStore.shared.results(game).prefix(20))
    let look = screen.trainingAppearance
    let content = trainingColumn(spacing: 8)
    let dialog = AppDialogViewController(title: game.name, message: "", actions: [
        .init(title: MainText.text("ok"), handler: {})
    ], data: screen.data, actionLayout: .footer, contentPadding: 16)

    let clear = look.button("", icon: trainingIcon(.trainingDelete), bordered: false) { [weak dialog, weak screen] in
        guard let dialog, let screen else { return }
        let confirmation = AppDialogViewController(title: "", message: TrainingText.format("ct_clear_statistics_confirm", game.name), actions: [
            .init(title: CatalogText.ui("cancel"), handler: {}),
            .init(title: TrainingText.text("ct_clear_statistics"), handler: { [weak dialog, weak screen] in
                do {
                    try TrainingStore.shared.clearGameStatistics(game)
                    dialog?.dismiss(animated: false, completion: onClear)
                } catch {
                    dialog?.dismiss(animated: false) { screen?.showError(error) }
                }
            })
        ], data: screen.data, actionLayout: .footer, contentPadding: 16)
        confirmation.setTrainingContent()
        dialog.present(confirmation, animated: false)
    }
    clear.accessibilityLabel = TrainingText.text("ct_clear_statistics")
    clear.widthAnchor.constraint(equalToConstant: 48).isActive = true
    clear.isEnabled = !results.isEmpty
    clear.alpha = results.isEmpty ? 0.35 : 1

    if let latest = results.first {
        content.addArrangedSubview(look.caption(TrainingText.format("ct_chart_recent", results.count)))
        content.addArrangedSubview(trainingHistoryChart(results: results, game: game, look: look))
        content.addArrangedSubview(look.caption(TrainingText.text("ct_chart_latest"), size: 16, bold: true))
        let elapsed = String(format: "%.1f", locale: AppNumberNotation.locale, latest.elapsed)
        let summary = TrainingText.format(game.mode == 2 ? "ct_timed_result_body" : "ct_result_body",
                                          TrainingFormula.number(latest.score), latest.solved, latest.errors, latest.level, elapsed)
        content.addArrangedSubview(look.caption(summary))
    } else {
        content.addArrangedSubview(look.caption(TrainingText.text("ct_history_empty"), size: 15))
    }

    dialog.setTrainingContent(content, headerAccessory: clear)
    screen.present(dialog, animated: false)
}

private func trainingHistoryChart(results: [TrainingResult], game: TrainingGame, look: TrainingAppearance) -> UIView {
    let metrics = (0..<5).map { TrainingText.text("ct_chart_metric_\($0)") }
    let chart = AppLineChart()
    chart.settings = look.settings
    chart.smoothed = look.settings.graphSmoothed ?? false
    chart.lineTint = look.text
    chart.heightAnchor.constraint(equalToConstant: 280).isActive = true
    let selector = look.button("", size: 17, icon: UIImage(systemName: "arrowtriangle.down.fill",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 10)), bordered: false) {}
    var style = selector.configuration
    style?.imagePlacement = .trailing
    style?.titleAlignment = .leading
    selector.configuration = style
    selector.contentHorizontalAlignment = .fill
    selector.showsMenuAsPrimaryAction = true
    selector.changesSelectionAsPrimaryAction = false
    let formatter = DateFormatter()
    formatter.locale = AppNumberNotation.locale
    formatter.dateFormat = "yyyy.MM.dd - HH:mm:ss"

    let update: (Int) -> Void = { [weak selector, weak chart] index in
        guard let selector, let chart else { return }
        let name = metrics[game.mode == 2 && index == 0 ? 4 : index]
        selector.setCaption(name)
        selector.accessibilityLabel = TrainingText.text("ct_chart_metric")
        selector.accessibilityValue = name
        chart.fractional = index == 0 || index == 4
        chart.points = results.reversed().enumerated().map { position, result in
            let number: Double
            switch index {
            case 1: number = Double(result.solved)
            case 2: number = Double(result.errors)
            case 3: number = Double(result.level)
            case 4: number = result.elapsed
            default: number = game.mode == 2 ? result.elapsed : NSDecimalNumber(decimal: result.score).doubleValue
            }
            return AppGraphPoint(label: formatter.string(from: result.date), value: number, position: Double(position + 1))
        }
        chart.accessibilityLabel = name
    }

    let indices = game.mode == 2 ? [4, 1, 2, 3] : Array(metrics.indices)
    // The menu is rebuilt through its provider, so the selection stays marked after reopening.
    var selection = indices[0]
    let menu = UIDeferredMenuElement.uncached { [weak selector, weak chart] completion in
        guard selector != nil, chart != nil else { completion([]); return }
        completion(indices.map { index in
            UIAction(title: metrics[index], state: selection == index ? .on : .off) { _ in
                selection = index
                update(index)
            }
        })
    }
    selector.menu = UIMenu(children: [menu])
    update(selection)
    return trainingColumn([selector, chart])
}
