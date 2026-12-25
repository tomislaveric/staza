import SwiftUI

/// Circular avatar showing initials, or a person glyph when no name is known.
struct ProfileAvatar: View {
    var name: String?
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle().fill(StazaColor.accent.opacity(0.16))
            Circle().strokeBorder(StazaColor.accent.opacity(0.5), lineWidth: 1)
            if let initials {
                Text(verbatim: initials)
                    .font(.system(size: size * 0.38, weight: .bold).width(.condensed))
                    .foregroundStyle(StazaColor.accent)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(StazaColor.accent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var initials: String? {
        guard let name else { return nil }
        let base = name.split(separator: "@").first.map(String.init) ?? name
        let words = base.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
        let letters = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? nil : letters.joined()
    }
}

/// List row with a tinted leading icon badge.
struct ProfileRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = StazaColor.accent
    var titleColor: Color = StazaColor.textPrimary

    var body: some View {
        HStack(spacing: StazaSpacing.md) {
            IconBadge(systemImage: systemImage, tint: tint, size: 32)
            Text(title).font(StazaFont.body).foregroundStyle(titleColor)
        }
        .padding(.vertical, StazaSpacing.xxs)
    }
}
