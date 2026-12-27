import SwiftUI

/// The last 60 seconds of one battery reading, moving. The line glides, the small squares are what the bike really sent,
/// and where nothing came for 3 seconds there is no line.
struct AmpsChart: View {
    @Environment(\.wordScale) private var wordScale
    @Environment(\.drawLimit) private var limit
    let log: PowerLog
    let series: PowerSeries
    let frame: ChartFrame
    let accent: Color
    let isLive: Bool
    let clock: () -> Double
    /// The reading under the finger.
    @Binding var scrubbed: PowerSample?

    @State private var isTouched = false

    var body: some View {
        ZStack {
            // 5 points a second: 30 pictures are plenty. A finger does not wait for the next one: a new point draws it again.
            TimelineView(.animation(minimumInterval: limit.chartStep, paused: !isLive)) { time in
                let _ = time.date
                let now = clock()
                Canvas { canvas, _ in draw(&canvas, now: now) }
            }
            .allowsHitTesting(false)
            pad
        }
        .task(id: isTouched) {
            // The finger is gone: the point stays for a moment, then the number is live again.
            guard !isTouched, scrubbed != nil else { return }
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { scrubbed = nil }
        }
        .onDisappear { scrubbed = nil }
    }

    private var pad: some View {
        TouchPad { touch in
            switch touch {
            case let .down(x), let .moved(x):
                isTouched = true
                guard let found = ChartShape.reading(log, atX: x + frame.x0 - 8, now: clock(), in: frame) else { return }
                if found != scrubbed {
                    scrubbed = found
                    Feel.point()
                }
            case .up, .taken:
                isTouched = false
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(series.label), chart")
        .accessibilityValue(ChartShape.spoken(log, series: series, now: clock()))
        .frame(width: frame.x1 - frame.x0 + 16, height: frame.y1 - frame.y0 + 12)
        .position(x: (frame.x0 + frame.x1) / 2, y: (frame.y0 + frame.y1) / 2)
    }

    // MARK: - Drawing

    private func draw(_ canvas: inout GraphicsContext, now: Double) {
        let shape = ChartShape(log, series: series, now: now, in: frame)
        let (x0, y0, x1, y1) = (frame.x0, frame.y0, frame.x1, frame.y1)
        var inside = canvas
        inside.clip(to: Path(CGRect(x: x0, y: y0 - 6, width: x1 - x0, height: y1 - y0 + 7)))
        for run in shape.runs where run.count > 1 {
            let curve = Self.curve(run)
            // Section hatching, as on a drawing of a cut part. It moves with the line.
            var cut = inside
            var under = curve
            under.addLine(to: CGPoint(x: run[run.count - 1].x, y: y1))
            under.addLine(to: CGPoint(x: run[0].x, y: y1))
            under.closeSubpath()
            cut.clip(to: under)
            let height = y1 - y0
            let slide = ((now - PowerLog.lag) / ChartFrame.seconds * (x1 - x0)).truncatingRemainder(dividingBy: 7)
            cut.stroke(Path { p in
                for x in stride(from: x0 - height - slide, to: x1 + 7, by: 7) {
                    p.move(to: CGPoint(x: x, y: y1))
                    p.addLine(to: CGPoint(x: x + height, y: y0))
                }
            }, with: .color(accent.opacity(0.5)), lineWidth: 0.9)
            inside.stroke(curve, with: .color(accent), lineWidth: 2)
        }
        for p in shape.points {
            inside.fill(Path(CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(Blade.ink))
        }

        canvas.stroke(line(x0, y1, x1, y1), with: .color(Blade.line), lineWidth: 1)
        let foot = y1 + 4 + 15 * wordScale
        write("60 s ago", &canvas, x0, foot, .bottomLeading)
        write("now", &canvas, x1, foot, .bottomTrailing)
        var limitWidth = 0.0
        if let limit = series.limit {
            let y = frame.y(limit, series)
            canvas.stroke(line(x0, y, x1, y), with: .color(Blade.measureEnd), style: StrokeStyle(lineWidth: 1, dash: [7, 4]))
            limitWidth = write("50 A limit", &canvas, x0, y - 5, .bottomLeading, .medium, Blade.ink)
        }
        if let peak = shape.peak {
            let x = frame.x(at: peak.t, now: now), y = frame.y(series.value(peak), series)
            canvas.stroke(line(x, y - 3, x, y - 13), with: .color(Blade.ink), lineWidth: 1.2)
            // Beside the limit's name, never over it, and inside the chart.
            let half = width("Peak \(series.text(peak))", canvas, .semiBold) / 2
            let low = x0 + half + (limitWidth > 0 ? limitWidth + 10 : 0)
            write("Peak \(series.text(peak))", &canvas, x.clamped(min(low, x1 - half), x1 - half), max(y - 16, y0 - 4), .bottom,
                  .semiBold, Blade.ink)
        }
        if let s = scrubbed {
            let x = frame.x(at: s.t, now: now)
            guard x >= x0 else { return }
            canvas.stroke(line(x, y0 - 6, x, y1), with: .color(Blade.white), lineWidth: 1.2)
            canvas.fill(Path(ellipseIn: CGRect(x: x - 4.5, y: frame.y(series.value(s), series) - 4.5, width: 9, height: 9)),
                        with: .color(Blade.white))
        }
    }

    private func resolved(_ text: String, _ canvas: GraphicsContext, _ weight: Blade.Weight,
                          _ color: Color) -> (GraphicsContext.ResolvedText, CGSize) {
        let words = canvas.resolve(Text(text).font(Blade.font(Blade.Size.chart * wordScale, weight)).foregroundStyle(color))
        return (words, words.measure(in: CGSize(width: 1000, height: 1000)))
    }

    private func width(_ text: String, _ canvas: GraphicsContext, _ weight: Blade.Weight) -> Double {
        resolved(text, canvas, weight, Blade.ink).1.width
    }

    /// `y` is the baseline. Gives back how wide the words are.
    @discardableResult
    private func write(_ text: String, _ canvas: inout GraphicsContext, _ x: Double, _ y: Double, _ anchor: UnitPoint,
                       _ weight: Blade.Weight = .regular, _ color: Color = Blade.muted) -> Double {
        let (words, size) = resolved(text, canvas, weight, color)
        canvas.draw(words, at: CGPoint(x: x, y: y + size.height - words.firstBaseline(in: size)), anchor: anchor)
        return size.width
    }

    /// Flat at each reading, so the line never passes above or below what was read (dirs.js, `tr`).
    private static func curve(_ run: [ChartPoint]) -> Path {
        Path { p in
            p.move(to: CGPoint(x: run[0].x, y: run[0].y))
            for (a, b) in zip(run, run.dropFirst()) {
                let middle = (a.x + b.x) / 2
                p.addCurve(to: CGPoint(x: b.x, y: b.y), control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
            }
        }
    }
}
