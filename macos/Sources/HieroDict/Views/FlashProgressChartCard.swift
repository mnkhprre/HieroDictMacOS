import Charts
import SwiftUI

struct FlashProgressChartCard: View {
    let series: [FlashProgressPoint]
    let dailyGoal: Int
    let totalXp: Int

    @State private var selectedMetric: FlashProgressMetric = .cumulativeXp
    @State private var selectedRange: FlashProgressRange = .days30
    @State private var hoveredDayKey: String? = nil

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private var windowPoints: [FlashProgressPoint] {
        guard !series.isEmpty else { return [] }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        let byKey = Dictionary(uniqueKeysWithValues: series.map { ($0.dayKey, $0) })

        let targetSpan: Int
        if let days = selectedRange.dayCount {
            targetSpan = days
        } else {
            let firstDate = series.first?.date ?? todayStart
            let elapsed = (calendar.dateComponents([.day], from: firstDate, to: todayStart).day ?? 0) + 1
            targetSpan = max(7, elapsed)
        }

        guard let windowStart = calendar.date(byAdding: .day, value: -(targetSpan - 1), to: todayStart) else {
            return series
        }

        let baselineXp = series.last(where: { $0.date < windowStart })?.cumulativeXp ?? 0
        var runningXp = baselineXp
        var result: [FlashProgressPoint] = []
        result.reserveCapacity(targetSpan)

        for offset in 0..<targetSpan {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: windowStart) else { continue }
            let comps = calendar.dateComponents([.year, .month, .day], from: dayDate)
            let key = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 1, comps.day ?? 1)
            if let existing = byKey[key] {
                runningXp = existing.cumulativeXp
                result.append(existing)
            } else {
                result.append(
                    FlashProgressPoint(
                        date: dayDate,
                        dayKey: key,
                        attempts: 0,
                        correctCount: 0,
                        xpEarned: 0,
                        cumulativeXp: runningXp,
                        goalTarget: max(1, dailyGoal),
                        goalMet: false
                    )
                )
            }
        }

        return result
    }

    private var accuracyPoints: [FlashProgressPoint] {
        windowPoints.filter { $0.accuracyPercent != nil }
    }

    private var hoveredPoint: FlashProgressPoint? {
        guard let key = hoveredDayKey else { return nil }
        return windowPoints.first(where: { $0.dayKey == key })
    }

    private var periodXpEarned: Int {
        windowPoints.reduce(0) { $0 + $1.xpEarned }
    }

    private var periodAttempts: Int {
        windowPoints.reduce(0) { $0 + $1.attempts }
    }

    private var periodCorrect: Int {
        windowPoints.reduce(0) { $0 + $1.correctCount }
    }

    private var periodGoalDays: Int {
        windowPoints.filter(\.goalMet).count
    }

    private var periodActiveDays: Int {
        windowPoints.filter { $0.attempts > 0 }.count
    }

    private var periodAverageAccuracy: Int? {
        guard periodAttempts > 0 else { return nil }
        return Int((Double(periodCorrect) / Double(periodAttempts) * 100.0).rounded())
    }

    private var subtitleText: String {
        if let point = hoveredPoint {
            let dateLabel = Self.shortDateFormatter.string(from: point.date)
            switch selectedMetric {
            case .cumulativeXp:
                let gain = point.xpEarned > 0 ? " (+\(point.xpEarned) XP)" : ""
                return "\(dateLabel) · \(point.cumulativeXp) total XP\(gain)"
            case .accuracy:
                if let acc = point.accuracyPercent {
                    return "\(dateLabel) · \(Int(acc.rounded()))% accuracy (\(point.correctCount)/\(point.attempts))"
                } else {
                    return "\(dateLabel) · No practice"
                }
            case .dailyCards:
                let status = point.goalMet ? " · Goal met" : ""
                return "\(dateLabel) · \(point.attempts)/\(point.goalTarget) cards\(status)"
            }
        }

        guard !series.isEmpty else {
            return "Complete flash cards to track your learning growth over time"
        }

        switch selectedMetric {
        case .cumulativeXp:
            return "+\(periodXpEarned) XP in \(selectedRange.rawValue) · \(totalXp) total XP"
        case .accuracy:
            if let avg = periodAverageAccuracy {
                return "\(avg)% average accuracy across \(periodActiveDays) active \(periodActiveDays == 1 ? "day" : "days")"
            } else {
                return "No practiced days in \(selectedRange.rawValue)"
            }
        case .dailyCards:
            return "\(periodAttempts) cards · \(periodGoalDays) goal \(periodGoalDays == 1 ? "day" : "days") in \(selectedRange.rawValue)"
        }
    }

    private var metricSummaryBadge: String {
        switch selectedMetric {
        case .cumulativeXp:
            return "+\(periodXpEarned) XP"
        case .accuracy:
            if let avg = periodAverageAccuracy {
                return "\(avg)% avg"
            }
            return "—"
        case .dailyCards:
            return "\(periodAttempts) cards"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Progress & Growth")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(subtitleText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    ForEach(FlashProgressRange.allCases) { range in
                        let isSelected = selectedRange == range
                        Button {
                            selectedRange = range
                            hoveredDayKey = nil
                        } label: {
                            Text(range.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(isSelected ? AppTheme.slateAccent : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSelected ? AppTheme.slateAccent.opacity(0.12) : AppTheme.glyphTileBackground.opacity(0.7))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isSelected ? AppTheme.slateAccent.opacity(0.45) : AppTheme.subtleBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(FlashProgressMetric.allCases) { metric in
                    let isSelected = selectedMetric == metric
                    Button {
                        selectedMetric = metric
                        hoveredDayKey = nil
                    } label: {
                        Text(metric.rawValue)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? AppTheme.glyphTileBackground : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? AppTheme.subtleBorder : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if !series.isEmpty {
                    Text(metricSummaryBadge)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(AppTheme.glyphTileBackground)
                        )
                }
            }

            if series.isEmpty {
                emptyChartState
            } else {
                chartView
                    .frame(height: 196)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.subtleBorder, lineWidth: 1)
                )
        )
    }

    private var emptyChartState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.secondary.opacity(0.6))
            Text("Complete a few flash cards to see your growth curve.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppTheme.glyphTileBackground.opacity(0.5))
        )
    }

    @ViewBuilder
    private var chartView: some View {
        let points = windowPoints
        switch selectedMetric {
        case .cumulativeXp:
            xpGrowthChart(points: points)
        case .accuracy:
            accuracyChart(points: points)
        case .dailyCards:
            dailyCardsChart(points: points)
        }
    }

    private func xpGrowthChart(points: [FlashProgressPoint]) -> some View {
        let maxXp = max(50, points.map(\.cumulativeXp).max() ?? 50)
        let minXp = points.map(\.cumulativeXp).min() ?? 0
        let yLower = max(0, minXp - max(10, (maxXp - minXp) / 8))
        let yUpper = maxXp + max(10, (maxXp - yLower) / 10)
        let showDots = points.count <= 31

        return Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Date", point.date, unit: .day),
                    yStart: .value("Baseline", yLower),
                    yEnd: .value("Total XP", point.cumulativeXp)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.orange.opacity(0.20), Color.orange.opacity(0.01)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", point.date, unit: .day),
                    y: .value("Total XP", point.cumulativeXp)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(Color.orange.opacity(0.85))

                if (showDots && point.xpEarned > 0) || hoveredDayKey == point.dayKey {
                    PointMark(
                        x: .value("Date", point.date, unit: .day),
                        y: .value("Total XP", point.cumulativeXp)
                    )
                    .symbolSize(hoveredDayKey == point.dayKey ? 46 : 22)
                    .foregroundStyle(Color.orange.opacity(0.9))
                }
            }

            if let hovered = hoveredPoint {
                RuleMark(x: .value("Selected", hovered.date, unit: .day))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.45))
            }
        }
        .chartYScale(domain: yLower...yUpper)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel()
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .chartOverlay { proxy in
            hoverOverlay(proxy: proxy, points: points)
        }
    }

    private func accuracyChart(points: [FlashProgressPoint]) -> some View {
        let practiced = accuracyPoints
        let firstDate = points.first?.date ?? Date()
        let lastDate = points.last?.date ?? Date()

        return Chart {
            RuleMark(y: .value("Mastery", 80.0))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.green.opacity(0.35))

            ForEach(practiced) { point in
                if let acc = point.accuracyPercent {
                    AreaMark(
                        x: .value("Date", point.date, unit: .day),
                        yStart: .value("Base", 0.0),
                        yEnd: .value("Accuracy", acc)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.green.opacity(0.18), Color.green.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Date", point.date, unit: .day),
                        y: .value("Accuracy", acc)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.green.opacity(0.82))

                    PointMark(
                        x: .value("Date", point.date, unit: .day),
                        y: .value("Accuracy", acc)
                    )
                    .symbolSize(hoveredDayKey == point.dayKey ? 48 : 24)
                    .foregroundStyle(acc >= 80 ? Color.green.opacity(0.9) : Color.orange.opacity(0.85))
                }
            }

            if let hovered = hoveredPoint {
                RuleMark(x: .value("Selected", hovered.date, unit: .day))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.45))
            }
        }
        .chartXScale(domain: firstDate...lastDate)
        .chartYScale(domain: 0.0...100.0)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 25.0, 50.0, 75.0, 100.0]) { value in
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel {
                    if let pct = value.as(Double.self) {
                        Text("\(Int(pct.rounded()))%")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            hoverOverlay(proxy: proxy, points: points)
        }
    }

    private func dailyCardsChart(points: [FlashProgressPoint]) -> some View {
        let maxAttempts = max(dailyGoal, points.map(\.attempts).max() ?? dailyGoal)
        let yUpper = max(10, Int(ceil(Double(maxAttempts) * 1.15)))

        return Chart {
            RuleMark(y: .value("Daily Goal", dailyGoal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.orange.opacity(0.55))

            ForEach(points) { point in
                BarMark(
                    x: .value("Date", point.date, unit: .day),
                    y: .value("Cards", point.attempts)
                )
                .cornerRadius(3)
                .foregroundStyle(
                    point.goalMet
                        ? Color.orange.opacity(hoveredDayKey == point.dayKey ? 0.95 : 0.72)
                        : AppTheme.slateAccent.opacity(hoveredDayKey == point.dayKey ? 0.85 : 0.52)
                )
            }

            if let hovered = hoveredPoint {
                RuleMark(x: .value("Selected", hovered.date, unit: .day))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(Color.secondary.opacity(0.45))
            }
        }
        .chartYScale(domain: 0...yUpper)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                AxisGridLine().foregroundStyle(AppTheme.subtleBorder.opacity(0.45))
                AxisValueLabel()
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .chartOverlay { proxy in
            hoverOverlay(proxy: proxy, points: points)
        }
    }

    private func hoverOverlay(proxy: ChartProxy, points: [FlashProgressPoint]) -> some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        guard let plotAnchor = proxy.plotFrame else { return }
                        let frame = geometry[plotAnchor]
                        let relativeX = location.x - frame.origin.x
                        guard relativeX >= 0, relativeX <= frame.width,
                              let date = proxy.value(atX: relativeX, as: Date.self) else {
                            hoveredDayKey = nil
                            return
                        }
                        if let nearest = points.min(by: {
                            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                        }) {
                            hoveredDayKey = nearest.dayKey
                        }
                    case .ended:
                        hoveredDayKey = nil
                    }
                }
        }
    }
}
