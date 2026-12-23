import SwiftUI
import UIKit

struct RailTheme {
    let vintage: Bool

    var desktopBg: Color { vintage ? Color(hex: 0x56304F) : Color(hex: 0x007B80) }
    var paper: Color { vintage ? Color(hex: 0xF0E3D1) : Color(hex: 0xD8D9DC) }
    var accent: Color { vintage ? Color(hex: 0x852E51) : Color(hex: 0x102673) }
    var primaryFill: Color { vintage ? Color(hex: 0x973753) : Color(hex: 0x163FAA) }
    var ink: Color { Color(hex: 0x131F40) }
    var muted: Color { Color(hex: 0x49536A) }
    var green: Color { Color(hex: 0x006646) }
    var red: Color { Color(hex: 0xA2252D) }
    var titleGradient: [Color] {
        vintage
            ? [Color(hex: 0x4A173D), Color(hex: 0x8B3454), Color(hex: 0xD06646)]
            : [Color(hex: 0x041559), Color(hex: 0x17469D), Color(hex: 0x278CAE)]
    }
    var boardGradient: [Color] {
        vintage
            ? [Color(hex: 0x4A173D), Color(hex: 0x973753)]
            : [Color(hex: 0x102673), Color(hex: 0x1665A6)]
    }
    var highlightRow: Color { vintage ? Color(hex: 0xFFE3D1) : Color(hex: 0xDFECFF) }
    var fieldBg: Color { .white }

    // 3D Bevel colors matching Desktop.Edge exactly
    func bevelColors(primary: Bool) -> (darkOuter: Color, lightOuter: Color, darkInner: Color, lightInner: Color) {
        if vintage {
            if primary {
                return (Color(hex: 0x401630), Color(hex: 0xFFB99C), Color(hex: 0x671F40), Color(hex: 0xDB7C41))
            }
            return (Color(hex: 0x4B3441), Color(hex: 0xFFFAF0), Color(hex: 0xA78E83), Color(hex: 0xFFF1DF))
        } else {
            if primary {
                return (Color(hex: 0x071757), Color(hex: 0x9ACBFF), Color(hex: 0x102368), Color(hex: 0x588BE9))
            }
            return (Color(hex: 0x323843), .white, Color(hex: 0x818793), Color(hex: 0xECEEF3))
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct RetroKeyboardToolbarModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("완료") {
                    hideKeyboard()
                }
                .font(.system(size: 15, weight: .bold))
            }
        }
    }
}

struct RetroBevelModifier: ViewModifier {
    let theme: RailTheme
    let inset: Bool
    let primary: Bool
    let fillColor: Color?

    func body(content: Content) -> some View {
        let c = theme.bevelColors(primary: primary)
        let bg = fillColor ?? (primary ? theme.primaryFill : theme.paper)
        let topLeftOuter = inset ? c.darkInner : c.lightOuter
        let topLeftInner = inset ? c.darkOuter : c.lightInner
        let botRightOuter = inset ? c.lightOuter : c.darkOuter
        let botRightInner = inset ? c.lightInner : c.darkInner

        content
            .background(bg)
            .overlay(
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    guard w > 3, h > 3 else { return }
                    // Outer 1.5pt crisp inset border
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: 1.5)), with: .color(topLeftOuter))
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: 1.5, height: h)), with: .color(topLeftOuter))
                    ctx.fill(Path(CGRect(x: 0, y: h - 1.5, width: w, height: 1.5)), with: .color(botRightOuter))
                    ctx.fill(Path(CGRect(x: w - 1.5, y: 0, width: 1.5, height: h)), with: .color(botRightOuter))
                    // Inner 1pt bevel
                    ctx.fill(Path(CGRect(x: 1.5, y: 1.5, width: w - 3, height: 1)), with: .color(topLeftInner))
                    ctx.fill(Path(CGRect(x: 1.5, y: 1.5, width: 1, height: h - 3)), with: .color(topLeftInner))
                    ctx.fill(Path(CGRect(x: 1.5, y: h - 2.5, width: w - 3, height: 1)), with: .color(botRightInner))
                    ctx.fill(Path(CGRect(x: w - 2.5, y: 1.5, width: 1, height: h - 3)), with: .color(botRightInner))
                }
                .allowsHitTesting(false)
            )
    }
}

extension View {
    func retroBevel(_ theme: RailTheme, inset: Bool = false, primary: Bool = false, fill: Color? = nil) -> some View {
        modifier(RetroBevelModifier(theme: theme, inset: inset, primary: primary, fillColor: fill))
    }

    func retroKeyboardToolbar() -> some View {
        modifier(RetroKeyboardToolbarModifier())
    }
}

struct RetroButtonStyle: ButtonStyle {
    let theme: RailTheme
    var primary: Bool = false
    var selected: Bool = false
    var minHeight: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        let isPrimary = primary || selected
        let isDown = configuration.isPressed || selected
        configuration.label
            .font(.system(size: primary ? 16 : (minHeight <= 36 ? 13 : 14), weight: .bold))
            .foregroundColor(isPrimary ? .white : theme.ink)
            .frame(minHeight: minHeight)
            .padding(.horizontal, minHeight <= 38 ? 6 : 10)
            .padding(.vertical, minHeight <= 38 ? 4 : 6)
            .retroBevel(theme, inset: isDown, primary: isPrimary)
    }
}

struct RetroButton: View {
    let title: String
    let theme: RailTheme
    var icon: String? = nil
    var trailingArrow: Bool = false
    var primary: Bool = false
    var selected: Bool = false
    var destructive: Bool = false
    var minHeight: CGFloat = 44
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    PixelSprite(name: icon, size: primary ? 22 : 19)
                }
                Text(title)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .foregroundColor(disabled ? theme.muted : (destructive && !primary && !selected ? theme.red : (primary || selected ? .white : theme.ink)))
                if trailingArrow {
                    Spacer(minLength: 4)
                    PixelSprite(name: "arrow", size: 18)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(RetroButtonStyle(theme: theme, primary: primary, selected: selected, minHeight: minHeight))
        .disabled(disabled)
        .opacity(disabled ? 0.65 : 1.0)
    }
}

struct RetroCheckbox: View {
    let title: String
    @Binding var isOn: Bool
    let theme: RailTheme
    var disabled: Bool = false

    var body: some View {
        Button {
            if !disabled { isOn.toggle() }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 21, height: 21)
                        .retroBevel(theme, inset: true, fill: .white)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .black))
                            .foregroundColor(theme.accent)
                    }
                }
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(disabled ? theme.muted : theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct RetroRule: View {
    var body: some View {
        VStack(spacing: 0) {
            Color(hex: 0x828896).frame(height: 1)
            Color.white.frame(height: 1)
        }
        .padding(.vertical, 6)
    }
}

struct RetroSectionHeader: View {
    let title: String
    let trailing: String
    let theme: RailTheme

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(theme.accent)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(theme.muted)
            }
        }
    }
}

struct RetroTextField: View {
    let placeholder: String
    @Binding var text: String
    let theme: RailTheme
    var keyboard: UIKeyboardType = .default
    var secure: Bool = false
    var monospace: Bool = false

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
                    .keyboardType(keyboard)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        }
        .font(monospace ? .system(size: 13, design: .monospaced) : .system(size: 15))
        .foregroundColor(theme.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .retroBevel(theme, inset: true, fill: .white)
    }
}

struct RetroWindow<Content: View>: View {
    let title: String
    let icon: String
    let theme: RailTheme
    var onHelp: (() -> Void)? = nil
    var onClose: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            // Retro Titlebar
            HStack(spacing: 7) {
                PixelSprite(name: icon, size: 22)
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let onHelp {
                    Button(action: onHelp) {
                        Text("?")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.ink)
                            .frame(width: 32, height: 28)
                            .retroBevel(theme)
                    }
                    .buttonStyle(.plain)
                }
                if let onClose {
                    Button(action: onClose) {
                        Text("×")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(theme.ink)
                            .frame(width: 32, height: 28)
                            .retroBevel(theme)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                LinearGradient(colors: theme.titleGradient, startPoint: .leading, endPoint: .trailing)
            )

            content()
        }
        .padding(4)
        .retroBevel(theme)
    }
}

struct RetroStatusFooter: View {
    let text: String
    let theme: RailTheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let clock = Self.formatter.string(from: ctx.date)
            HStack(spacing: 4) {
                Text(text)
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .retroBevel(theme, inset: true)
                Text(clock)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(theme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .retroBevel(theme, inset: true)
            }
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

struct RetroTimeline: View {
    let activeStep: Int
    let theme: RailTheme

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(0..<RailStore.stepTitles.count, id: \.self) { i in
                    VStack(spacing: 3) {
                        Text(i < activeStep ? "✓" : "0\(i + 1)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(i <= activeStep ? .white : theme.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(i < activeStep ? theme.green : (i == activeStep ? theme.accent : Color(hex: 0xBFC2C7)))
                        Text(RailStore.stepTitles[i])
                            .font(.system(size: 11, weight: i == activeStep ? .bold : .regular))
                            .foregroundColor(i == activeStep ? theme.accent : theme.muted)
                            .lineLimit(1)
                    }
                    if i < RailStore.stepTitles.count - 1 {
                        Rectangle()
                            .fill(i < activeStep ? theme.green : Color(hex: 0x9398A8))
                            .frame(width: 6, height: 2)
                            .padding(.bottom, 14)
                    }
                }
            }
            RetroRule()
        }
    }
}

struct MenuTrainIcon: View {
    let mode: Int
    let train: ReplayTrain
    let theme: RailTheme
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            PixelSprite(name: train.iconName, size: size)
            if mode == 2 {
                PixelSprite(name: "wrench", size: size * 0.5)
                    .padding(2)
                    .background(
                        Circle()
                            .fill(theme.vintage ? Color(hex: 0xFFF1DC) : Color(hex: 0xF6FBFF))
                            .overlay(Circle().stroke(theme.ink, lineWidth: 1))
                    )
                    .offset(x: 3, y: 2)
            }
        }
        .frame(width: size, height: size)
    }
}
