import SwiftUI

enum VectoTheme {
    static let honey = Color(red: 0.965, green: 0.698, blue: 0.420)
    static let honeyInk = Color(red: 0.133, green: 0.086, blue: 0.039)
    static let night = Color(red: 0.122, green: 0.102, blue: 0.086)
    static let cream = Color(red: 0.957, green: 0.933, blue: 0.906)
    static let warning = Color(red: 1.0, green: 0.824, blue: 0.478)
    static let danger = Color(red: 1.0, green: 0.541, blue: 0.502)
}

struct PageHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 25, weight: .semibold)).tracking(-0.4)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(VectoTheme.honeyInk)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 50)
                        .background(VectoTheme.honey, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

struct EmptyGlass: View {
    let icon: String
    let title: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 24))
                .foregroundStyle(.secondary)
                .frame(width: 56, height: 56)
                .background(.primary.opacity(0.08), in: Circle())
                .overlay(Circle().strokeBorder(.primary.opacity(0.1)))
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 280)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .background(.primary.opacity(0.1), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct HoneyButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(VectoTheme.honeyInk) }
                else if let icon { Image(systemName: icon) }
                Text(title).font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(VectoTheme.honeyInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(VectoTheme.honey, in: Capsule())
        }.buttonStyle(.plain).disabled(busy)
    }
}

struct SegmentedTrack<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                Button {
                    value = option.0
                } label: {
                    Text(option.1)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(value == option.0 ? Color.black.opacity(0.86) : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(value == option.0 ? Color.white.opacity(0.95) : Color.clear, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(.primary.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
    }
}

struct GlassField: View {
    let title: String
    var hint: String? = nil
    @Binding var text: String
    var axis: Axis = .horizontal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
            TextField(hint ?? title, text: $text, axis: axis)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.1)))
        }
    }
}
