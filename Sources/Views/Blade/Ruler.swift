import SwiftUI

/// The road the bike would ride on, stood on end: a ruler in inches, and the way around the app. Its marks carry the last
/// minute of battery amps, newest at the top by the front wheel.
struct Ruler: View {
    @Environment(\.drawLimit) private var limit
    let layout: BladeLayout
    let place: Place
    let accent: Color
    /// The light on the marks is nil while the bike is apart.
    let power: PowerLog?
    /// False when nothing was heard for a minute: then nothing moves.
    let isLive: Bool
    let clock: () -> Double
    let onGo: (Place) -> Void
    /// "Map", the road ahead of the bike.
    let onMap: () -> Void

    static let names: [(place: Place, name: String)] = [
        (.rides, "Rides"), (.wheelie, "Wheelie"), (.battery, "Battery"), (.controller, "Controller"), (.power, "Power"),
        (.bike, "Bike"),
    ]

    @State private var isDrawn = false

    /// Where the marks begin. The names stand 17 points further.
    private var x: Double { layout.rulerX + 8 }
    private var bottom: Double { layout.rulerY(-0.318) }
    private var top: Double { layout.rulerY(1.476) }

    var body: some View {
        ZStack {
            // On the drawing of a part, the names need quiet behind them.
            if place != .bike {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Blade.veil, location: 0.35)],
                               startPoint: .leading, endPoint: .trailing)
                    .padding(.leading, layout.rulerX - 12)
                    .allowsHitTesting(false)
            }
            light
            marks
            marker
            word("Map", at: layout.mapStation, band: layout.mapBand, action: onMap)
                .accessibilityHint("Opens the riding page with the map")
            ForEach(Self.names, id: \.place) { entry in
                word(entry.name, at: layout.station(entry.place), band: layout.touchBand(entry.place), isHere: entry.place == place) { onGo(entry.place) }
            }
        }
        .onAppear { withAnimation(Blade.Motion.draw) { isDrawn = true } }
    }

    // MARK: Marks

    private var marks: some View {
        Canvas { canvas, _ in
            canvas.stroke(line(x, bottom, x, top), with: .color(Blade.line), lineWidth: 1)
            for i in 0...70 {
                let y = layout.rulerY(-0.318 + Double(i) * 0.0254)
                let isLong = i % 10 == 0
                canvas.stroke(line(x, y, x + (isLong ? 11 : i % 5 == 0 ? 7 : 4), y),
                              with: .color(isLong ? Blade.longMark : Blade.shortMark), lineWidth: isLong ? 1.2 : 0.8)
            }
        }
        // It is drawn from the ground up, once.
        .mask(alignment: .bottom) {
            Rectangle().frame(height: isDrawn ? layout.height - top + 4 : 0).frame(maxHeight: .infinity, alignment: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The light moves 8 points a second, so 20 pictures a second are as smooth as more. A warm phone gets fewer.
    private var light: some View {
        TimelineView(.animation(minimumInterval: limit.rulerStep, paused: !isLive || power == nil)) { time in
            let _ = time.date
            let marks = power.map { RulerLight.marks($0, now: clock()) } ?? []
            Canvas { canvas, _ in
                // Past the bike in the Bike place, short beside a part (dirs.js, "a little of Wake").
                let reach = place == .bike ? 58.0 : 26.0, strength = place == .bike ? 1.0 : 0.55
                canvas.blendMode = .plusLighter
                for (i, mark) in marks.enumerated() {
                    guard let mark else { continue }
                    let y = layout.rulerY(-0.318 + Double(i) * 0.0127), a = mark.amount, f = strength * mark.fade
                    let glow = Gradient(colors: [accent.opacity(0), accent.opacity((0.35 + 0.6 * a) * f)])
                    canvas.stroke(line(x - reach * a, y, x, y),
                                  with: .linearGradient(glow, startPoint: CGPoint(x: x - reach * a, y: y),
                                                        endPoint: CGPoint(x: x, y: y)),
                                  style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                    canvas.stroke(line(x, y, x + 3 + 9 * a, y), with: .color(Blade.spark.opacity((0.25 + 0.75 * a) * f)),
                                  style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                }
            }
        }
        .opacity(isDrawn ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Places

    private var marker: some View {
        Path { p in
            p.move(to: CGPoint(x: 9, y: 5))
            p.addLine(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 0, y: 10))
        }
        .fill(accent)
        .frame(width: 9, height: 10)
        .position(x: x - 5.5, y: layout.station(place))
        .animation(Blade.Motion.marker, value: place)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func word(_ text: String, at y: Double, band: (top: Double, bottom: Double), isHere: Bool = false,
                      action: @escaping () -> Void) -> some View {
        // Battery and Controller are closer than two fingers on a small phone: each has the half that is nearer.
        // Names do not grow, like the words of a tab bar: hold one to see it large.
        Button(action: action) {
            Color.clear.overlay(alignment: .topLeading) {
                Text(text)
                    .font(Blade.font(Blade.Size.place, isHere ? .semiBold : .regular))
                    .foregroundStyle(isHere ? accent : Blade.ink)
                    .fixedSize()
                    .padding(.leading, x + 17 - layout.rulerX)
                    .frame(height: Blade.touch)
                    .offset(y: y - Blade.touch / 2 - band.top)
            }
            .frame(width: layout.width - layout.rulerX, height: band.bottom - band.top)
        }
        .buttonStyle(EngravedStyle(height: band.bottom - band.top))
        .accessibilityLabel(text)
        .accessibilityAddTraits(isHere ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(text) }
        .position(x: (layout.rulerX + layout.width) / 2, y: (band.top + band.bottom) / 2)
    }
}

func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> Path {
    Path { p in
        p.move(to: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x1, y: y1))
    }
}
