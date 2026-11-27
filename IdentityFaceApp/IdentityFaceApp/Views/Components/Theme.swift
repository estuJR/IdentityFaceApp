import SwiftUI

// Colores tomados del prototipo (identity-faceapp.html).
extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    static let appBackground = Color(hex: 0x0B0C0F)
    static let appCard = Color(hex: 0x17191E)
    static let appCard2 = Color(hex: 0x1F2228)
    static let appLine = Color(hex: 0x2A2D35)
    static let appInk = Color(hex: 0xF2F3F5)
    static let appMuted = Color(hex: 0x959BA7)

    static let appBlue = Color(hex: 0x4F8CFF)
    static let appGreen = Color(hex: 0x30D158)
    static let appRed = Color(hex: 0xFF453A)
    static let appAmber = Color(hex: 0xFFD60A)
    static let appOrange = Color(hex: 0xFF9F0A)
    static let appCyan = Color(hex: 0x64D2FF)
    static let appPink = Color(hex: 0xFF6482)
}

/// Paleta con nombre, para poder guardarla en los modelos.
enum Palette: String, Codable, CaseIterable {
    case blue, green, red, orange, cyan, pink, amber

    var color: Color {
        switch self {
        case .blue: .appBlue
        case .green: .appGreen
        case .red: .appRed
        case .orange: .appOrange
        case .cyan: .appCyan
        case .pink: .appPink
        case .amber: .appAmber
        }
    }
}

extension Font {
    static let screenTitle = Font.system(size: 28, weight: .bold, design: .default)
    static let sectionHeader = Font.system(size: 13, weight: .semibold)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 14
    var background: AnyShapeStyle = AnyShapeStyle(Color.appCard)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View {
        modifier(CardModifier(padding: padding))
    }

    func card<S: ShapeStyle>(padding: CGFloat = 14, background: S) -> some View {
        modifier(CardModifier(padding: padding, background: AnyShapeStyle(background)))
    }
}

/// Encabezado de sección gris ("Entradas recientes", "Familia · 3 personas"…).
struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.sectionHeader)
            .foregroundStyle(Color.appMuted)
            .padding(.horizontal, 4)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Encabezado grande de cada pestaña.
struct ScreenHeader<Trailing: View>: View {
    let caption: String
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(Color.appMuted)
                Text(title)
                    .font(.screenTitle)
            }
            Spacer()
            trailing
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(caption: String, title: String) {
        self.caption = caption
        self.title = title
        self.trailing = EmptyView()
    }
}

struct Pill: View {
    enum Style { case ok, bad, neutral }
    let text: String
    var style: Style = .ok

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(foreground)
            .background(foreground.opacity(0.16), in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }

    private var foreground: Color {
        switch style {
        case .ok: .appGreen
        case .bad: .appRed
        case .neutral: .appBlue
        }
    }
}

/// Ícono cuadrado redondeado de color (como los de las filas del prototipo).
struct IconBadge: View {
    let systemName: String
    var color: Color = .appBlue
    var size: CGFloat = 34
    var corner: CGFloat = 10

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct LetterAvatar: View {
    let letter: String
    var color: Color = .appBlue
    var size: CGFloat = 40

    var body: some View {
        Text(letter.prefix(1).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.2), in: Circle())
    }
}

/// Botón grande de ancho completo (azul, rojo o gris).
struct WideButtonStyle: ButtonStyle {
    enum Kind { case blue, red, gray, green }
    var kind: Kind = .blue

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }

    private var background: Color {
        switch kind {
        case .blue: .appBlue
        case .red: .appRed
        case .gray: .appCard2
        case .green: .appGreen
        }
    }

    private var foreground: Color {
        switch kind {
        case .green: Color(hex: 0x05230F)
        default: .white
        }
    }
}

extension ButtonStyle where Self == WideButtonStyle {
    static func wide(_ kind: WideButtonStyle.Kind = .blue) -> WideButtonStyle { WideButtonStyle(kind: kind) }
}

/// Barra de progreso horizontal (uso de apps, gastos por categoría).
struct ProgressBar: View {
    let fraction: Double
    var color: Color = .appBlue

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.appCard2)
                Capsule().fill(color)
                    .frame(width: max(6, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
    }
}

/// Divisor de filas dentro de una tarjeta.
struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Color.appLine).frame(height: 1)
    }
}
