import SwiftUI

/// A picked place, or the destination, where the slider is while the bike moves. The map above it stays whole.
struct PlaceSheet: View {
    @Environment(\.wordScale) private var wordScale
    @ObservedObject var way: RoadWay
    let grid: RoadGrid
    let from: Spot?
    let isMetric: Bool
    let accent: Color
    let onClear: () -> Void

    private var scale: Double { min(wordScale, TextFit.mostPlaced) }
    /// Nil when it is the destination.
    private var spot: Destination? { way.pick.spot }

    var body: some View {
        if let place = spot ?? way.shown.destination {
            let room = grid.sheetClear.left - Blade.margin - 8
            ZStack {
                Color.black.contentShape(Rectangle()).onTapGesture {}.filling(grid.sheet).accessibilityHidden(true)
                Text(place.title).font(Blade.font(Blade.Size.sheetTitle * scale, .semiBold)).foregroundStyle(Blade.white)
                    .lineLimit(1).frame(width: max(1, room), alignment: .leading)
                    .pinned(Blade.margin, grid.sheetTitle)
                Text(info(place)).font(Blade.font(Blade.Size.sheetInfo * scale, .medium)).foregroundStyle(Blade.sun)
                    .lineLimit(1).frame(width: grid.sheet.width - 2 * Blade.margin, alignment: .leading)
                    .pinned(Blade.margin, grid.sheetInfo)
                Button {
                    Feel.click()
                    onClear()
                } label: { Words("Clear", Blade.Size.action, .medium, Blade.white).environment(\.wordScale, scale) }
                    .buttonStyle(EngravedStyle(alignment: .trailing))
                    .padding(.trailing, Blade.margin)
                    .filling(grid.sheetClear, alignment: .trailing)
                    .accessibilityLabel(spot == nil ? "Clear the destination" : "Clear the picked place")
                if spot != nil {
                    plate("Go here", isMain: true, grid.sheetGo) { way.go(to: place) }
                } else if way.shown.hasFailed {
                    plate("Try again", isMain: true, grid.sheetGo) { way.go(to: place) }
                } else {
                    plate("OK", isMain: true, grid.sheetGo) { way.putAway() }
                }
                plate("Open in Apple Maps", isMain: false, grid.sheetMaps) { way.openInAppleMaps(place) }
            }
        }
    }

    private func info(_ place: Destination) -> String {
        guard spot != nil else { return way.shown.info }
        let far = from.map { NextTurn.distance($0.meters(to: place.spot), isMetric: isMetric) + " from here" }
        return [far, place.address].compactMap { $0 }.joined(separator: ", ")
    }

    private func plate(_ text: String, isMain: Bool, _ area: RoadArea, _ action: @escaping () -> Void) -> some View {
        Button {
            Feel.tap()
            action()
        } label: {
            Text(text).font(Blade.font(Blade.Size.sheetAct * scale, .semiBold)).foregroundStyle(isMain ? .black : Blade.white).fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { CutPlate().fill(isMain ? accent : .black) }
                .overlay { CutPlate().stroke(isMain ? Blade.white : Blade.line, lineWidth: isMain ? 1.5 : 1) }
        }
        .buttonStyle(EngravedStyle(alignment: .center))
        .filling(area)
    }
}

/// Looking for a place, on black over the riding page. Only while the bike stands: `RoadPick` takes it away when it moves.
struct SearchPage: View {
    @Environment(\.wordScale) private var scale
    @ObservedObject var way: RoadWay
    let from: Spot?
    let isMetric: Bool
    @State private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BackButton(text: RoadWords.back) {
                Feel.tap()
                way.putAway()
            }
            HStack(spacing: 14) {
                TextField("Where to", text: $text, prompt: Text("Where to").foregroundStyle(Blade.muted))
                    .font(Blade.font(Blade.Size.sheetTitle * min(scale, 1.6), .medium)).foregroundStyle(Blade.white).tint(Blade.white)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isTyping)
                    .onSubmit(find)
                    .frame(minHeight: 56)
                    .overlay(alignment: .bottom) { (isTyping ? Blade.white : Blade.line).frame(height: 1) }
                    .contentShape(Rectangle())
                    .onTapGesture { isTyping = true }
                Act("Search", action: find)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let words = way.search.words {
                        Words(words, Blade.Size.place, .regular, words == PlaceSearch.hint ? Blade.muted : Blade.ink).padding(.top, 16)
                    }
                    ForEach(Array(way.search.found.enumerated()), id: \.offset) { _, place in
                        Button {
                            Feel.click()
                            way.choose(place)
                        } label: { row(place) }
                            .buttonStyle(EngravedStyle())
                        Blade.rule.frame(height: 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .modifier(SinkingEdge())
        }
        .environment(\.wordsWrap, true)
        .padding(.horizontal, Blade.margin)
        .background(Color.black.ignoresSafeArea().onTapGesture {})
        .onAppear {
            text = way.search.text
            if way.search.found.isEmpty { isTyping = true }
        }
        .accessibilityAction(.escape) { way.putAway() }
    }

    private func find() {
        isTyping = false
        way.find(text)
    }

    private func row(_ place: Destination) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Words(place.title, Blade.Size.sheetAct, .medium, Blade.white)
            Words([from.map { NextTurn.distance($0.meters(to: place.spot), isMetric: isMetric) }, place.address].compactMap { $0 }.joined(separator: ", "),
                  Blade.Size.caption, .regular, Blade.sun)
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
