import SwiftUI

/// The lines that belong to the drawing but are not part of the bike: the opening's scan line, the cutting line with its
/// grip, the measurement lines, and the names of the parts when the bike is apart. They follow the drawing frame by frame,
/// and stand still when it does.
struct SceneMarks: View {
    @Environment(\.drawLimit) private var limit
    @ObservedObject var pit: Cockpit
    let layout: BladeLayout
    let accent: Color
    /// Nothing of it can be seen, so nothing moves.
    let isCovered: Bool
    @State private var measured = Snap()

    /// How far the measurement lines have come, 0 to 1. Plain, because it changes with every frame.
    private final class Snap {
        var shown = 0.0
        var last: Date?
    }

    var body: some View {
        // As often as the drawing itself.
        TimelineView(.animation(minimumInterval: limit.rate < 120 ? 1 / limit.touchRate : nil, paused: !pit.isMoving || isCovered)) { time in
            ZStack {
                Canvas { canvas, _ in draw(&canvas, at: time.date) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if pit.isApart && pit.place == .bike { names }
            }
        }
    }

    private func draw(_ canvas: inout GraphicsContext, at date: Date) {
        let engine = pit.engine
        if let y = engine.scanLineY {
            canvas.stroke(line(0, y, layout.width, y), with: .color(Blade.white), lineWidth: 1.5)
        }
        measure(&canvas, at: date)
        // Not over the clock, and not through "Take apart".
        if let y = engine.cutLineY, y - 15 >= layout.stageTop && y < layout.height {
            let isBesideWords = abs(y - layout.stageTop - 24) < 14
            let end = isBesideWords ? min(layout.rulerX, layout.width - Blade.margin - 96) : layout.rulerX
            let along = Gradient(colors: [accent, accent.opacity(0.35)])
            canvas.stroke(line(30, y, end, y),
                          with: .linearGradient(along, startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: layout.rulerX, y: y)),
                          lineWidth: 1.2)
            let grip = Path { p in
                p.addLines([CGPoint(x: 6, y: y - 15), CGPoint(x: 22, y: y - 15), CGPoint(x: 32, y: y),
                            CGPoint(x: 22, y: y + 15), CGPoint(x: 6, y: y + 15)])
                p.closeSubpath()
            }
            canvas.fill(grip, with: .color(.black))
            canvas.stroke(grip, with: .color(accent), lineWidth: 1.4)
            for o in [-5.0, 0, 5] { canvas.stroke(line(11, y + o, 20, y + o), with: .color(accent), lineWidth: 1.2) }
        }
    }

    // MARK: - Measurement lines

    /// They snap out from their middle once the bike stands in profile, and are gone as soon as it is turned.
    private func measure(_ canvas: inout GraphicsContext, at date: Date) {
        let isThere = pit.engine.isInProfile
        let dt = measured.last.map { min(0.05, max(0, date.timeIntervalSince($0))) } ?? 0
        measured.last = date
        // The clock stops with the drawing, so on the last frame they are simply there.
        measured.shown = isThere ? (pit.isMoving && !Blade.Motion.isReduced ? min(1, measured.shown + dt / 0.35) : 1) : 0
        let q = measured.shown * measured.shown * (3 - 2 * measured.shown)
        guard q > 0 else { return }

        let grid = ScreenGrid(layout, asksForLink: false)
        let rear = layout.rulerY(0), front = layout.rulerY(1.168), x = layout.rulerX - 15, middle = (rear + front) / 2
        canvas.stroke(line(x, middle.mixed(rear, q), x, middle.mixed(front, q)), with: .color(Blade.measure), lineWidth: 1)
        // The seat line has its room only under a bike with space below it.
        let y = grid.seatLine ?? 0, left = layout.rulerX - 0.8255 * layout.scale, right = layout.rulerX
        let hasSeat = grid.seatLine != nil
        if hasSeat {
            let c = (left + right) / 2
            canvas.stroke(line(c.mixed(left, q), y, c.mixed(right, q), y), with: .color(Blade.measure), lineWidth: 1)
        }
        guard q > 0.95 else { return }
        for y in [rear, front] { canvas.stroke(line(x - 5, y, x + 5, y), with: .color(Blade.measureEnd), lineWidth: 1) }
        let font = Blade.font(Blade.Size.mark)
        var turned = canvas
        turned.translateBy(x: x - 5, y: middle)
        turned.rotate(by: .degrees(-90))
        turned.draw(Text("Wheelbase 46 in").font(font).foregroundStyle(Blade.muted), at: .zero, anchor: .bottom)
        if hasSeat {
            for x in [left, right] { canvas.stroke(line(x, y - 5, x, y + 5), with: .color(Blade.measureEnd), lineWidth: 1) }
            canvas.draw(Text("Seat 32.5 in").font(font).foregroundStyle(Blade.muted),
                        at: CGPoint(x: (left + right) / 2, y: y + 1), anchor: .top)
        }
    }

    // MARK: - Names of the parts

    private struct Tag: Identifiable {
        let id: Place
        let name: String
        let point: V3
        let part: Part
    }

    private static let tags = [
        Tag(id: .battery, name: "Battery", point: V3(0.67, 0.87, 0), part: .shell),
        Tag(id: .controller, name: "Controller", point: V3(0.57, 0.60, 0.03), part: .lid),
        Tag(id: .power, name: "Motor", point: V3(0, 0.318, 0.05), part: .hub),
    ]

    private struct Placed: Identifiable {
        let tag: Tag
        let from: ChartPoint
        let y: Double
        var id: Place { tag.id }
    }

    /// Each name stands at the left edge near its part, never nearer to the next than a finger needs.
    private var placed: [Placed] {
        var last = 0.0
        return Self.tags.map { tag -> (Tag, ChartPoint) in
            let q = pit.engine.project(pit.engine.partPoint(tag.point, tag.part))
            return (tag, ChartPoint(x: q.x, y: q.y))
        }
        .sorted { $0.1.y < $1.1.y }
        .map { (tag, at) -> Placed in
            last = max((at.y - 26).clamped(layout.rulerY(1.476), layout.levelY - 170), last + 46)
            return Placed(tag: tag, from: at, y: last)
        }
    }

    private var names: some View {
        let all = placed
        return ZStack {
            Canvas { canvas, _ in
                for p in all {
                    canvas.stroke(Path { path in
                        path.move(to: CGPoint(x: p.from.x, y: p.from.y))
                        path.addLine(to: CGPoint(x: max(Blade.margin + 62, p.from.x - 18), y: p.y + 5))
                        path.addLine(to: CGPoint(x: Blade.margin, y: p.y + 5))
                    }, with: .color(Blade.line), lineWidth: 1)
                    canvas.fill(Path(CGRect(x: p.from.x - 2, y: p.from.y - 2, width: 4, height: 4)), with: .color(accent))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(all) { p in
                Button { pit.show(p.tag.id) } label: {
                    Text(p.tag.name).font(Blade.font(Blade.Size.action, .medium)).foregroundStyle(Blade.ink)
                        .padding(.horizontal, 4).background(Blade.veil).padding(.horizontal, -4)
                }
                .buttonStyle(EngravedStyle())
                .accessibilityLabel("Go to the \(p.tag.name.lowercased())")
                .pinned(Blade.margin, p.y)
            }
        }
    }
}
