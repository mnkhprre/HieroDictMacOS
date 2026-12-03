import AppKit
import SwiftUI

struct FlashStreakCalendarCard: View {
    let streak: FlashStreakSummary
    let calendar: FlashMonthCalendar
    let onSelectGoal: (Int) -> Void
    let onPreviousMonth: () -> Void
    let onNextMonth: () -> Void

    private static let weekdayHeaders: [String] = {
        let symbols = Calendar.current.shortWeekdaySymbols
        guard symbols.count == 7 else {
            return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        }
        return Array(symbols[1...6]) + [symbols[0]]
    }()

    private var statusText: String {
        if streak.goalCompletedToday {
            return "Daily goal complete · \(streak.todayAttempts)/\(streak.dailyGoal) cards (\(streak.todayCorrect) correct)"
        } else if streak.isStreakAtRisk {
            let rem = streak.remainingForDailyGoal
            let word = rem == 1 ? "card" : "cards"
            return "\(rem) more \(word) before midnight to keep your \(streak.currentDayStreak)-day streak (\(streak.todayAttempts)/\(streak.dailyGoal))"
        } else if streak.isStreakBroken {
            let rem = streak.remainingForDailyGoal
            let word = rem == 1 ? "card" : "cards"
            if streak.todayAttempts > 0 {
                return "Streak broken (was \(streak.lastBrokenStreak)d) · \(streak.todayAttempts)/\(streak.dailyGoal) cards · \(rem) more \(word) to restart"
            } else {
                return "Streak broken (was \(streak.lastBrokenStreak)d) · Complete \(streak.dailyGoal) cards today to start a new streak"
            }
        } else if streak.todayAttempts > 0 {
            let rem = streak.remainingForDailyGoal
            let word = rem == 1 ? "card" : "cards"
            return "\(streak.todayAttempts)/\(streak.dailyGoal) cards today · \(rem) more \(word) to earn a streak"
        } else {
            return "Complete \(streak.dailyGoal) cards today to start your daily streak"
        }
    }

    var body: some View {
        let isGoalMet = streak.goalCompletedToday
        let hasActiveStreak = streak.currentDayStreak > 0
        let isBroken = streak.isStreakBroken
        let flameTint: Color = {
            if isGoalMet { return Color.orange.opacity(0.85) }
            if hasActiveStreak { return Color.orange.opacity(0.6) }
            if isBroken { return Color.red.opacity(0.65) }
            return .secondary
        }()

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isGoalMet ? Color.orange.opacity(0.11) : (isBroken ? Color.red.opacity(0.06) : AppTheme.glyphTileBackground))
                            .frame(width: 44, height: 44)
                            .overlay(
                                Circle()
                                    .stroke(isGoalMet ? Color.orange.opacity(0.3) : (isBroken ? Color.red.opacity(0.24) : AppTheme.subtleBorder), lineWidth: 1)
                            )
                        Image(systemName: isGoalMet ? "flame.fill" : "flame")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(flameTint)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(streak.currentDayStreak)")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundStyle(.primary)
                                .contentTransition(.numericText())
                            Text(streak.currentDayStreak == 1 ? "Day Streak" : "Days Streak")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }

                        Text(statusText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        ProgressView(value: streak.todayProgress, total: 1.0)
                            .tint(isGoalMet ? Color.green.opacity(0.75) : AppTheme.slateAccent)
                            .frame(maxWidth: 260)
                    }
                }

                Spacer(minLength: 10)

                HStack(spacing: 8) {
                    miniStat(
                        title: "Best Daily",
                        value: "\(streak.bestDayStreak)d",
                        subtitle: "\(streak.totalGoalDays) goal \(streak.totalGoalDays == 1 ? "day" : "days")"
                    )
                    miniStat(
                        title: "Answer Streak",
                        value: "\(streak.currentAnswerStreak)",
                        subtitle: "Best \(streak.bestAnswerStreak)"
                    )
                    miniStat(
                        title: "Total XP",
                        value: "\(streak.totalXp)",
                        subtitle: "+\(streak.todayXp) today"
                    )
                }
            }

            HStack(spacing: 8) {
                Text("Daily Streak Goal")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 5) {
                    ForEach(FlashStreakSummary.goalOptions, id: \.self) { option in
                        let isSelected = streak.dailyGoal == option
                        Button {
                            onSelectGoal(option)
                        } label: {
                            Text("\(option) cards")
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? AppTheme.slateAccent : .secondary)
                                .padding(.horizontal, 9)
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

                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Button(action: onPreviousMonth) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11.5, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AppTheme.glyphTileBackground)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Previous month")

                        Text(calendar.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .frame(minWidth: 124, alignment: .center)

                        Button(action: onNextMonth) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AppTheme.glyphTileBackground)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!calendar.canNavigateForward)
                        .opacity(calendar.canNavigateForward ? 1 : 0.35)
                        .help("Next month")
                    }

                    Spacer()

                    Text("\(calendar.goalMetDays) goal \(calendar.goalMetDays == 1 ? "day" : "days") · \(calendar.totalAttempts) cards · \(calendar.totalXp) XP")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7),
                    spacing: 6
                ) {
                    ForEach(Self.weekdayHeaders, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 2)
                    }

                    ForEach(calendar.days) { day in
                        calendarCell(day)
                    }
                }

                HStack(spacing: 14) {
                    legendItem(
                        color: Color.orange.opacity(0.8),
                        fill: Color.orange.opacity(0.12),
                        icon: "flame.fill",
                        label: "Goal met (streak)"
                    )
                    legendItem(
                        color: AppTheme.slateAccent.opacity(0.75),
                        fill: AppTheme.slateAccent.opacity(0.08),
                        icon: nil,
                        label: "Partial practice"
                    )
                    legendItem(
                        color: AppTheme.subtleBorder,
                        fill: AppTheme.glyphTileBackground.opacity(0.6),
                        icon: nil,
                        label: "No practice"
                    )
                    Spacer()
                }
                .padding(.top, 2)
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

    private func miniStat(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppTheme.glyphTileBackground)
        )
    }

    @ViewBuilder
    private func calendarCell(_ day: FlashCalendarDay) -> some View {
        if !day.isInMonth {
            Color.clear
                .frame(height: 44)
        } else {
            let fill: Color = {
                if day.goalMet {
                    return Color.orange.opacity(0.11)
                } else if day.hasPractice {
                    return AppTheme.slateAccent.opacity(0.08)
                } else {
                    return AppTheme.glyphTileBackground.opacity(day.isFuture ? 0.35 : 0.65)
                }
            }()

            let stroke: Color = {
                if day.isToday {
                    return day.goalMet ? Color.orange.opacity(0.65) : AppTheme.slateAccent.opacity(0.7)
                } else if day.goalMet {
                    return Color.orange.opacity(0.32)
                } else if day.hasPractice {
                    return AppTheme.slateAccent.opacity(0.22)
                } else {
                    return AppTheme.subtleBorder.opacity(day.isFuture ? 0.5 : 0.9)
                }
            }()

            let tooltip: String = {
                if day.goalMet {
                    return "\(day.dayKey) · Goal met (\(day.attempts)/\(day.goalTarget) cards, \(day.correctCount) correct, \(day.xpEarned) XP)"
                } else if day.hasPractice {
                    return "\(day.dayKey) · Partial (\(day.attempts)/\(day.goalTarget) cards, \(day.correctCount) correct, \(day.xpEarned) XP)"
                } else if day.isFuture {
                    return day.dayKey
                } else {
                    return "\(day.dayKey) · No practice"
                }
            }()

            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    Text("\(day.dayNumber)")
                        .font(.system(size: 11, weight: (day.isToday || day.goalMet) ? .semibold : .regular, design: .rounded))
                        .foregroundStyle(day.isFuture ? Color.secondary.opacity(0.45) : (day.goalMet || day.isToday ? Color.primary : Color.secondary))
                    if day.goalMet {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.orange.opacity(0.85))
                    }
                }

                if day.hasPractice {
                    Text(day.goalMet ? "\(day.attempts)" : "\(day.attempts)/\(day.goalTarget)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(day.goalMet ? Color.primary.opacity(0.75) : Color.secondary)
                        .lineLimit(1)
                } else {
                    Text(" ")
                        .font(.system(size: 9.5))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(stroke, lineWidth: day.isToday ? 1.5 : 1)
            )
            .help(tooltip)
        }
    }

    private func legendItem(color: Color, fill: Color, icon: String?, label: String) -> some View {
        HStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(fill)
                    .frame(width: 14, height: 14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(color.opacity(0.55), lineWidth: 1)
                    )
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 8))
                        .foregroundStyle(color)
                }
            }
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }
}

struct QuizKeyMonitorView: NSViewRepresentable {
    let onKeyDown: @MainActor (NSEvent) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(onKeyDown: onKeyDown)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.start()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onKeyDown = onKeyDown
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        var onKeyDown: @MainActor (NSEvent) -> Bool
        private var monitor: Any?

        init(onKeyDown: @escaping @MainActor (NSEvent) -> Bool) {
            self.onKeyDown = onKeyDown
        }

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                let handled = MainActor.assumeIsolated {
                    self.onKeyDown(event)
                }
                return handled ? nil : event
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            stop()
        }
    }
}
