import SwiftUI

/// The most battery amps, as a block in a milled slot. The block stands where the bike says that the limit is, and only the bike moves
/// it. A finger moves a hollow plate, and that stays at the wanted step until the bike reports it. The new step is told once, when
/// the finger lifts. Grey, nothing moves and nothing is sent. `AmpLimit` decides which it is and what the line above says.
struct LimitSlider: View {
    @Environment(\.wordScale) private var scale
    let grid: RoadGrid
    let state: AmpLimit.State
    /// The battery amps now, in the bike's words. Nil without a reading.
    let amps: String?
    let accent: Color
    let onTouch: (Bool) -> Void
    let onSet: (Int) -> Void
    @State private var slide = LimitSlide()

    private var track: LimitTrack { LimitTrack(width: grid.limit.width) }
    /// Where VoiceOver's next step counts from.
    private var goal: Int { state.wanted ?? state.step }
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
            Text(state.note).font(Blade.font(Blade.Size.roadCaption * min(scale, RoadGrid.mostNote), .medium))
                .foregroundStyle(state.isOn ? Blade.white : Blade.sun)
                .pinned(margin, grid.limitNote)
        }
        .allowsHitTesting(false)
    }

    private var slot: some View {
        let height = grid.limit.height, at = track.x(state.step), isOn = state.isOn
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
            block.accessibilityHidden(true).position(x: at, y: height / 2).animation(Blade.Motion.shift, value: at).zIndex(1)
            if let wanted {
                plate(track.step(at: wanted)).accessibilityHidden(true).position(x: wanted, y: height / 2)
                    // With a finger on it, it goes over the block. At rest the block is never covered.
                    .zIndex(slide.finger == nil ? 0.5 : 1.5)
                    .animation(slide.finger == nil ? Blade.Motion.shift : nil, value: wanted)
            }
            TouchPad { touch in
                switch touch {
                case let .down(x):
                    onTouch(true)
                    slide.down(x, isOn: state.isOn)
                case let .moved(x): slide.moved(x)
                case .up:
                    if let i = slide.up(track, from: state.chosen) {
                        Feel.lock()
                        onSet(i)
                    }
                    onTouch(false)
                case .taken:
                    slide.taken()
                    onTouch(false)
                }
            }
            .zIndex(2)
            // For VoiceOver the slider is exactly this large, so the map above it stays in reach.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Amp limit")
            .accessibilityValue((state.wanted.map { "\(AmpLimit.words($0)) wanted. " } ?? "") + state.note)
            .accessibilityAdjustableAction { direction in
                let next = goal + (direction == .increment ? 1 : -1)
                if state.isOn && AmpLimit.steps.indices.contains(next) { onSet(next) }
            }
        }
        .filling(grid.limit)
    }

    /// Where the hollow plate is, if there is one: under the finger, or at the step that the bike has not reported yet.
    private var wanted: Double? { slide.finger.map { track.thumb(at: $0) } ?? state.wanted.map { track.x($0) } }

    private func plate(_ step: Int) -> some View {
        Text(AmpLimit.name(AmpLimit.steps[step])).font(Blade.font(Blade.Size.limitStep, .semiBold)).foregroundStyle(Blade.white)
            .frame(width: LimitTrack.thumb - 6, height: grid.limit.height - 11)
            .background { CutPlate().fill(.black) }
            .overlay { CutPlate().stroke(accent, lineWidth: 2) }
    }

    private var block: some View {
        let isOn = state.isOn
        return Text(AmpLimit.name(AmpLimit.steps[state.step])).font(Blade.font(Blade.Size.limitStep, .semiBold))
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
