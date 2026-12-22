import SwiftUI

/// An offer the provider announced. It is shown as a notice beside the quota
/// and nothing more: it lives with the views, out of reach of the statistics,
/// whose sources and tests are built without this file.
struct QuotaPromotion: Hashable {
    let interval: DateInterval
    let multiplier: Double
    let source: URL

    /// 21 December 2026, 11:00 PT to 3 January 2027, 16:00 PT.
    static let claudeHoliday2026 = QuotaPromotion(
        interval: DateInterval(start: Date(timeIntervalSince1970: 1_797_879_600), end: Date(timeIntervalSince1970: 1_799_020_800)),
        multiplier: 2,
        source: URL(string: "https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion")!)

    static func announced(for provider: String, at date: Date = Date()) -> QuotaPromotion? {
        [claudeHoliday2026].first { provider == "claude" && $0.interval.start <= date && date < $0.interval.end }
    }
}

/// "Announced: 2× until Jan 4, 08:00", linked to the provider's page.
struct QuotaPromotionChip: View {
    let promotion: QuotaPromotion
    @Environment(\.openURL) private var openURL
    @State private var hovering = false

    var body: some View {
        Button(action: { openURL(promotion.source) }) {
            HStack(spacing: 4) {
                Image(systemName: "gift.fill").font(.system(size: 8.5, weight: .semibold))
                Text(L("Announced: %@× until %@", InsightFormat.multiple(promotion.multiplier),
                       DS.dateFormatter(template: "MdHHmm").string(from: promotion.interval.end)))
            }
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundColor(QuotaInsightStyle.slow)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(QuotaInsightStyle.slow.opacity(hovering ? 0.2 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .fixedSize()
        .help(L("A notice from the provider, for information only. It does not enter any figure, chart or forecast here; those come from your own readings. Click for the announcement."))
    }
}

/// What the limits hold, measured: how far the quota goes against the usual,
/// what a full window and a week come to, day by day, by model, and last the
/// ratio of the two limits.
struct QuotaAllowanceSection: View {
    let allowance: QuotaAllowance
    let trend: QuotaScaleTrend
    var brand: Color = QuotaInsightStyle.brand

    private var changed: Bool { allowance.change != nil }
    private var tint: Color { !changed ? .primary : allowance.reach > 1 ? QuotaInsightStyle.slow : QuotaInsightStyle.usedUp }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DSSectionLabel(title: L("Quota size"), trailing: L("Measured on this Mac"))
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(String(format: "%.1f", allowance.reach))
                            .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                        Text("×").font(.system(size: 18, weight: .light, design: .rounded))
                    }
                    .foregroundColor(tint)
                    Text(changed ? L("as far as usual") : L("as usual")).font(.system(size: 10)).foregroundColor(.secondary)
                }
                Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 0.5, height: 44)
                if let window = allowance.windowValue {
                    value(window, caption: L("A full 5-hour window"))
                }
                if let week = allowance.weekValue {
                    value(week, caption: L("A full week"))
                }
                Spacer(minLength: 0)
            }
            QuotaReachChart(allowance: allowance, brand: brand).frame(height: 88)
            Text(caption).font(.system(size: 10)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if allowance.families.count > 1 { families.padding(.top, 4) }
            ratio.padding(.top, 4)
        }
    }

    /// An API-equivalent amount now, with the usual one under it.
    @MainActor private func value(_ amount: Double, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("≈ " + InsightFormat.money(amount))
                .font(.system(size: 16, weight: .medium, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
            if changed {
                Text(L("usually %@", InsightFormat.money(amount / allowance.reach)))
                    .font(.system(size: 9.5).monospacedDigit()).foregroundColor(.secondary.opacity(0.8)).lineLimit(1)
            }
        }
    }

    private var caption: String {
        var parts: [String] = []
        if let change = allowance.change {
            parts.append(L("Since %@ the same quota has covered %@× the use it usually does, by the cost of Claude Code on this Mac.",
                           InsightFormat.day(change.day), String(format: "%.1f", change.after)))
            parts.append(L("Use on the web or other devices makes it measure lower."))
            if let model = change.newModel {
                parts.append(L("The main model changed to %@ as well, which can account for part of it.", QuotaAllowance.title(ofModel: model)))
            }
        } else {
            parts.append(L("Steady: the quota covers as much use as it has over the last weeks."))
        }
        parts.append(L("Hollow dots: days with much use elsewhere."))
        return parts.joined(separator: L10n.usesChinese ? "" : " ")
    }

    /// A full 5-hour window in each model family, as bars on one scale.
    @MainActor private var families: some View {
        let top = allowance.families.map(\.windowValue).max() ?? 1
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(L("A full 5-hour window, by model")).font(.system(size: 10, weight: .medium)).foregroundColor(.secondary)
                InfoGlyph(text: L("API-equivalent use one full 5-hour window covers in each model. A shorter bar uses the quota up faster for the same cost. Measured on days when the model was used enough."))
            }
            ForEach(allowance.families) { family in
                HStack(spacing: 8) {
                    Text(family.title).font(.system(size: 10.5)).frame(width: 46, alignment: .leading)
                    GeometryReader { geometry in
                        Capsule().fill(brand.opacity(family.id == allowance.families.first?.id ? 0.85 : 0.45))
                            .frame(width: max(4, geometry.size.width * CGFloat(family.windowValue / top)))
                    }
                    .frame(height: 5)
                    Text("≈ " + InsightFormat.money(family.windowValue * allowance.reach))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                        .frame(width: 78, alignment: .trailing)
                }
                .help(L("Measured over %d days", family.days))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The weekly limit in 5-hour windows, which only moves when the two limits part.
    @ViewBuilder private var ratio: some View {
        if let current = trend.current, trend.points.count >= 2 {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(InsightFormat.count(current)).font(.system(size: 16, weight: .medium, design: .rounded).monospacedDigit())
                    Text(L("full 5-hour windows per week")).font(.system(size: 10)).foregroundColor(.secondary)
                    Spacer(minLength: 0)
                    InfoGlyph(text: L("The weekly limit divided by the 5-hour limit. When both grow or shrink together it stays the same, so it says nothing about how much either holds."))
                }
                QuotaScaleChart(trend: trend, brand: brand).frame(height: 64)
                Text(QuotaScaleSection.caption(for: trend)).font(.system(size: 10)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// How far the quota went each day against the usual (1×): solid dots where
/// local use explains it, hollow ones where much came from elsewhere, the
/// level since the last change on a shaded ground.
struct QuotaReachChart: View {
    let allowance: QuotaAllowance
    var brand: Color = QuotaInsightStyle.brand
    /// The days shown: enough for the usual level to be seen beside a change.
    private static let span: TimeInterval = 42 * 86_400

    private enum Label: Hashable { case first, last, usual, level }

    private var days: [QuotaAllowance.Day] {
        guard let last = allowance.days.last?.day else { return [] }
        return allowance.days.filter { last.timeIntervalSince($0.day) <= Self.span }
    }

    var body: some View {
        let days = self.days
        Canvas(renderer: { context, size in
            draw(days, in: &context, size: size)
        }, symbols: {
            Text(days.first.map { InsightFormat.day($0.day) } ?? "").font(.system(size: 8).monospacedDigit()).foregroundColor(.secondary).tag(Label.first)
            Text(days.last.map { InsightFormat.day($0.day) } ?? "").font(.system(size: 8).monospacedDigit()).foregroundColor(.secondary).tag(Label.last)
            Text("1×").font(.system(size: 8).monospacedDigit()).foregroundColor(.secondary).tag(Label.usual)
            Text(String(format: "%.1f×", allowance.reach)).font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundColor(allowance.reach >= 1 ? QuotaInsightStyle.slow : QuotaInsightStyle.usedUp).tag(Label.level)
        })
        .accessibilityElement()
        .accessibilityLabel(Text(L("Quota size")))
        .accessibilityValue(Text(String(format: "%.1f×", allowance.reach)))
    }

    private func draw(_ days: [QuotaAllowance.Day], in context: inout GraphicsContext, size: CGSize) {
        guard let first = days.first?.day, let last = days.last?.day else { return }
        let plot = CGRect(x: 4, y: 6, width: max(1, size.width - 36), height: max(1, size.height - 20))
        let top = max(1.5, (days.map(\.reach).max() ?? 1) * 1.12)
        let span = max(86_400, last.timeIntervalSince(first))
        func x(_ day: Date) -> CGFloat { plot.minX + CGFloat(min(1, max(0, day.timeIntervalSince(first) / span))) * plot.width }
        func y(_ value: Double) -> CGFloat { plot.maxY - CGFloat(min(top, value) / top) * plot.height }
        func line(_ from: CGPoint, _ to: CGPoint) -> Path { Path { $0.move(to: from); $0.addLine(to: to) } }

        let level = allowance.reach >= 1 ? QuotaInsightStyle.slow : QuotaInsightStyle.usedUp
        if let change = allowance.change {
            let start = max(plot.minX, x(change.day) - 5)
            context.fill(Path(roundedRect: CGRect(x: start, y: plot.minY - 4, width: plot.maxX + 5 - start, height: plot.height + 4), cornerRadius: 3),
                         with: .linearGradient(Gradient(colors: [level.opacity(0.16), level.opacity(0.03)]),
                                               startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
            context.stroke(line(CGPoint(x: start, y: y(change.after)), CGPoint(x: plot.maxX + 5, y: y(change.after))),
                           with: .color(level), lineWidth: 1.4)
        }
        context.stroke(line(CGPoint(x: plot.minX, y: plot.maxY), CGPoint(x: plot.maxX, y: plot.maxY)),
                       with: .color(Color.primary.opacity(0.12)), lineWidth: 0.5)
        context.stroke(line(CGPoint(x: plot.minX, y: y(1)), CGPoint(x: plot.maxX, y: y(1))),
                       with: .color(Color.secondary.opacity(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 2]))
        // A stem from the usual level, so days read as above or below it.
        for day in days where day.isLocal {
            context.stroke(line(CGPoint(x: x(day.day), y: y(1)), CGPoint(x: x(day.day), y: y(day.reach))),
                           with: .color(brand.opacity(0.35)), lineWidth: 1)
        }
        for day in days {
            // Busier days weigh more, and show larger.
            let radius = 1.8 + 1.6 * CGFloat(min(1, day.fiveHourPoints / 300))
            let dot = Path(ellipseIn: CGRect(x: x(day.day) - radius, y: y(day.reach) - radius, width: radius * 2, height: radius * 2))
            if day.isLocal {
                context.fill(dot, with: .color(brand))
            } else {
                context.stroke(dot, with: .color(Color.secondary.opacity(0.55)), lineWidth: 0.9)
            }
        }
        func draw(_ label: Label, at point: CGPoint, anchor: UnitPoint = .center) {
            if let symbol = context.resolveSymbol(id: label) { context.draw(symbol, at: point, anchor: anchor) }
        }
        draw(.first, at: CGPoint(x: plot.minX, y: size.height - 5), anchor: .leading)
        draw(.last, at: CGPoint(x: plot.maxX, y: size.height - 5), anchor: .trailing)
        draw(.usual, at: CGPoint(x: plot.maxX + 9, y: y(1)), anchor: .leading)
        if allowance.change != nil { draw(.level, at: CGPoint(x: plot.maxX + 9, y: y(allowance.reach)), anchor: .leading) }
    }
}
