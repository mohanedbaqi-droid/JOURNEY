import SwiftUI
import Charts

// 2.4.252: the cards at the top of the redrawn pages.

/// Fuel as a dial, and how far it goes.
struct FuelGaugeCard: View {
    let percent: Int?
    let liters: Double?
    let rangeKm: Double?

    private var tint: Color {
        guard let percent else { return .gray }
        return percent <= 15 ? .red : (percent <= 30 ? .orange : .green)
    }

    var body: some View {
        VStack(spacing: 6) {
            if HomeTheme.current == .cluster {
                DodgeFuelDial(percent: percent)
                if let liters { Text(CarCareFormat.liters(liters)).font(.caption).foregroundStyle(.secondary) }
            } else {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(JourneyTheme.ink.opacity(0.10), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * Double(min(max(percent ?? 0, 0), 100)) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(135))
                VStack(spacing: 2) {
                    Text(percent.map { "\($0)%" } ?? "—").font(.system(size: 38, weight: .heavy, design: .rounded))
                    if let liters { Text(CarCareFormat.liters(liters)).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .frame(width: 170, height: 170)
            }
            if let rangeKm {
                Text(String(format: JL("يكفي %.0f كم", "About %.0f km left"), rangeKm)).font(.title2.bold())
            } else {
                Text(JL("مستوى البانزين ينقرا أول ما يشتغل المحرك.", "The fuel level is read once the engine runs."))
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

/// What was spent on petrol in each of the last six months.
struct FuelMonthsChart: View {
    let entries: [FuelEntry]

    private struct Month: Identifiable { let id: Date; let cost: Double }

    private var months: [Month] {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return (0..<6).reversed().compactMap { back in
            guard let month = cal.date(byAdding: .month, value: -back, to: start) else { return nil }
            let cost = entries.filter { cal.isDate($0.date, equalTo: month, toGranularity: .month) }.reduce(0.0) { $0 + $1.cost }
            return Month(id: month, cost: cost)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(JL("مصروف البانزين بالشهر", "Petrol spend by month")).font(.subheadline.bold())
            Chart(months) { m in
                BarMark(x: .value("month", m.id, unit: .month), y: .value("cost", m.cost))
                    .foregroundStyle(JourneyTheme.highlight)
                    .cornerRadius(6)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits), centered: true)
                }
            }
            .frame(height: 130)
        }
        .padding(.vertical, 4)
    }
}

/// A big answer at the top of a page: all right, or what is wrong.
struct StatusHeroCard: View {
    let good: Bool
    let title: String
    let note: String

    var body: some View {
        let color: Color = good ? .green : .orange
        VStack(spacing: 8) {
            Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 44)).foregroundStyle(.white)
            Text(title).font(.title2.bold()).foregroundStyle(.white)
            Text(note).font(.caption).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 12)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.06, green: 0.08, blue: 0.11))
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [color.opacity(0.75), color.opacity(0.35)], startPoint: .top, endPoint: .bottom))
            }
        }
    }
}

/// A row of big numbers with a word under each.
struct BigStats: View {
    let items: [(value: String, title: String)]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    Text(items[i].value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    Text(items[i].title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }
}
