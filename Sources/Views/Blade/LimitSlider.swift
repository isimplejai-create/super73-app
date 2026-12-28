import SwiftUI

/// The most battery amps, as a block in a milled slot. Grey, it stands at "Full", does not move and sends nothing. `AmpLimit`
/// decides which it is, and a firmware with the limit only has to be named there. The new step is told once, when the finger lifts.
struct LimitSlider: View {
    @Environment(\.wordScale) private var scale
    let grid: RoadGrid
    let state: AmpLimit.State
    /// The limit the bike has. Nil is "Full".
    let value: Int?
    /// The battery amps now, in the bike's words. Nil without a reading.
    let amps: String?
    let accent: Color
    let onTouch: (Bool) -> Void
    let onSet: (Int?) -> Void
    @State private var slide = LimitSlide()

    private var track: LimitTrack { LimitTrack(width: grid.limit.width) }
    private var step: Int { AmpLimit.steps.firstIndex(of: value) ?? AmpLimit.steps.count - 1 }
    private var margin: Double { Blade.margin }

    var body: some View {
        ZStack {
            words.accessibilityHidden(true)
            slot
        }
        .onChange(of: state.isOn) { _, isOn in slide.follow(isOn: isOn) }
    }

    private var words: some View {
        let now = NumberWords(amps ?? "")
        return ZStack {
            Text("Amp limit").font(Blade.font(Blade.Size.limitTitle, .semiBold)).foregroundStyle(Blade.white)
                .pinned(margin, grid.limitTitle)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if amps == nil {
                    Text("no amps reading").font(Blade.font(Blade.Size.roadHold, .medium)).foregroundStyle(Blade.sun)
                } else {
                    Text(now.before.map { "now \($0)" } ?? "now").font(Blade.font(Blade.Size.roadHold, .medium)).foregroundStyle(Blade.sun)
                    Text(now.number).font(Blade.font(Blade.Size.limitAmps, .semiBold)).foregroundStyle(Blade.white)
                }
            }
            .pinned(grid.limit.width - margin, grid.limitTitle, .trailing)
            if let note = state.note {
                Text(note).font(Blade.font(Blade.Size.roadCaption * min(scale, RoadGrid.mostNote), .medium)).foregroundStyle(Blade.sun)
                    .pinned(margin, grid.limitNote)
            }
        }
        .allowsHitTesting(false)
    }

    private var slot: some View {
        let height = grid.limit.height, at = track.thumb(at: slide.finger ?? track.x(step)), isOn = state.isOn
        return ZStack {
            Canvas { canvas, size in
                let left = margin, right = size.width - margin
                // The slot, with a mark for each step and four between them.
                canvas.stroke(Path(CGRect(x: left, y: 8.5, width: right - left, height: height - 17)), with: .color(isOn ? Blade.line : Blade.mark), lineWidth: 1)
                let first = track.x(0), wide = track.x(1) - first
                for i in 0...(4 * 5) {
                    let x = first + Double(i) * wide / 5, long = i % 5 == 0 ? 9.0 : 5
                    canvas.stroke(line(x, 8.5, x, 8.5 + long), with: .color(isOn ? Blade.longMark : Blade.mark), lineWidth: 1)
                    canvas.stroke(line(x, height - 8.5, x, height - 8.5 - long), with: .color(isOn ? Blade.longMark : Blade.mark), lineWidth: 1)
                }
                if isOn { canvas.fill(Path(CGRect(x: left, y: height - 13, width: at - left, height: 4)), with: .color(accent)) }
            }
            .accessibilityHidden(true)
            ForEach(AmpLimit.steps.indices, id: \.self) { i in
                Text(AmpLimit.name(AmpLimit.steps[i])).font(Blade.font(Blade.Size.limitStep, .medium))
                    .foregroundStyle(isOn ? Blade.ink : Blade.line)
                    .position(x: track.x(i), y: height / 2)
            }
            .accessibilityHidden(true)
            thumb.accessibilityHidden(true).position(x: at, y: height / 2)
                .animation(slide.finger == nil ? Blade.Motion.jaws : nil, value: at)
            TouchPad { touch in
                switch touch {
                case let .down(x):
                    onTouch(true)
                    slide.down(x, isOn: state.isOn)
                case let .moved(x): slide.moved(x)
                case .up:
                    if let i = slide.up(track, from: step) {
                        Feel.lock()
                        onSet(AmpLimit.steps[i])
                    }
                    onTouch(false)
                case .taken:
                    slide.taken()
                    onTouch(false)
                }
            }
            // For VoiceOver the slider is exactly this large, so the map above it stays in reach.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Amp limit")
            .accessibilityValue(AmpLimit.name(AmpLimit.steps[step]))
            .accessibilityHint(state.note ?? "")
            .accessibilityAdjustableAction { direction in
                let next = step + (direction == .increment ? 1 : -1)
                if state.isOn && AmpLimit.steps.indices.contains(next) { onSet(AmpLimit.steps[next]) }
            }
        }
        .filling(grid.limit)
    }

    private var thumb: some View {
        let isOn = state.isOn, held = slide.finger.map { track.step(at: $0) } ?? step
        return Text(AmpLimit.name(AmpLimit.steps[held])).font(Blade.font(Blade.Size.limitStep, .semiBold))
            .foregroundStyle(isOn ? .black : Blade.sun)
            .frame(width: LimitTrack.thumb, height: grid.limit.height - 11)
            .background { CutPlate().fill(isOn ? accent : Blade.rule) }
            .overlay { CutPlate().stroke(isOn ? Blade.white : Blade.line, lineWidth: 1.5) }
    }
}

/// A plate with two corners cut off, like the blade's guard.
struct CutPlate: Shape {
    var cut = 9.0

    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.minX + cut, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - cut),
                        CGPoint(x: r.maxX - cut, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + cut)])
            p.closeSubpath()
        }
    }
}
