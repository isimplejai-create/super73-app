import SwiftUI

enum Palette {
    static let ok = Color(red: 0.22, green: 0.85, blue: 0.54)
    static let warn = Color(red: 1.0, green: 0.69, blue: 0.13)
    static let danger = Color(red: 1.0, green: 0.30, blue: 0.30)
    static let accent = Color(red: 0.17, green: 0.70, blue: 1.0)
    static let panel = Color(white: 0.11)
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(text).font(.footnote).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Palette.panel))
    }
}

struct Tile: View {
    let title: String
    let value: String
    var unit: String = ""
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                if !unit.isEmpty { Text(unit).font(.footnote).foregroundColor(.secondary) }
            }
            if let n = note { Text(n).font(.caption2).foregroundColor(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.panel))
    }
}

struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.panel))
    }
}

extension LinkPhase {
    var color: Color {
        switch self {
        case .ready: return Palette.ok
        case .connecting, .discovering, .signingIn, .scanning, .starting: return Palette.warn
        case .signInRefused, .failed, .poweredOff, .unauthorized, .unsupported: return Palette.danger
        case .idle: return .gray
        }
    }
}

func assistLabel(_ a: Int) -> String { a == 0 ? "0" : "+\(a)" }

func fmt(_ v: Double?, _ digits: Int = 0) -> String {
    guard let v = v, v.isFinite else { return "--" }
    return String(format: "%.\(digits)f", v)
}
