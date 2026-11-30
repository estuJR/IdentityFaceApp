import SwiftUI

/// Foto de una persona. Si hay imagen real la muestra; si no, dibuja una silueta.
struct PersonPortrait: View {
    var imageData: Data?
    var subject: PhotoSubject = .owner

    var body: some View {
        if let imageData, let image = UIImage(data: imageData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            Silhouette(subject: subject)
        }
    }
}

/// Foto dentro de un marco del ancho disponible. La imagen llena el marco y se recorta,
/// así una foto muy ancha (como la de la cámara de la Mac) no empuja el resto de la pantalla.
struct PhotoFrame: View {
    var imageData: Data?
    var subject: PhotoSubject = .unknown
    var aspect: CGFloat = 4 / 3
    var corner: CGFloat = 16

    var body: some View {
        Color.appCard
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { PersonPortrait(imageData: imageData, subject: subject) }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct Silhouette: View {
    var subject: PhotoSubject

    private var skin: Color { subject == .unknown ? Color(hex: 0x8A6A55) : Color(hex: 0xB98D6E) }
    private var hair: Color { subject == .unknown ? Color(hex: 0x2A2A2E) : Color(hex: 0x1B1510) }
    private var shirt: Color { subject == .unknown ? Color(hex: 0x5A3D3A) : Color(hex: 0x2F4B7C) }
    private var wall: [Color] { subject == .unknown ? [Color(hex: 0x3A2422), Color(hex: 0x15161A)] : [Color(hex: 0x1E2B44), Color(hex: 0x15161A)] }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let head = min(w, h) * 0.34
            ZStack {
                LinearGradient(colors: wall, startPoint: .top, endPoint: .bottom)
                // Hombros
                Ellipse()
                    .fill(shirt)
                    .frame(width: w * 0.82, height: h * 0.5)
                    .position(x: w / 2, y: h * 1.0)
                // Cuello
                RoundedRectangle(cornerRadius: 6)
                    .fill(skin.opacity(0.9))
                    .frame(width: head * 0.36, height: head * 0.4)
                    .position(x: w / 2, y: h * 0.7)
                // Cabeza
                Ellipse()
                    .fill(skin)
                    .frame(width: head, height: head * 1.18)
                    .position(x: w / 2, y: h * 0.47)
                // Pelo
                Ellipse()
                    .fill(hair)
                    .frame(width: head * 1.04, height: head * 0.55)
                    .position(x: w / 2, y: h * 0.47 - head * 0.42)
                // Ojos
                HStack(spacing: head * 0.26) {
                    Circle().fill(Color.black.opacity(0.7)).frame(width: head * 0.08)
                    Circle().fill(Color.black.opacity(0.7)).frame(width: head * 0.08)
                }
                .position(x: w / 2, y: h * 0.47)
            }
        }
        .clipped()
        .accessibilityLabel(subject == .unknown ? "Foto de persona desconocida" : "Foto")
    }
}

/// Mini escritorio de la Mac (para "Actividad · En vivo").
struct DesktopPreview: View {
    var activeApp: String
    var activeWindow: String
    var dimmed = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(hex: 0x1D3A6E), Color(hex: 0x6A3D7C), Color(hex: 0xD9805F)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // Barra de menú
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo").font(.system(size: 8))
                    Text(activeApp).font(.system(size: 8, weight: .bold))
                    Text("Archivo  Editar  Ver").font(.system(size: 8))
                    Spacer()
                    Text(DateText.clock(.now)).font(.system(size: 8))
                }
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 8)
                .frame(height: 14)
                .frame(maxWidth: .infinity)
                .background(.black.opacity(0.25))

                // Ventana activa
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Circle().fill(Color.appRed).frame(width: 6)
                        Circle().fill(Color.appAmber).frame(width: 6)
                        Circle().fill(Color.appGreen).frame(width: 6)
                        Spacer()
                        Text(activeWindow).font(.system(size: 7)).foregroundStyle(.white.opacity(0.7))
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 14)
                    .background(Color(hex: 0x2A2C32))
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<6) { i in
                            Capsule()
                                .fill([Color.appPink, .appBlue, .appGreen, .appAmber, .appCyan, .appBlue][i].opacity(0.7))
                                .frame(width: w * [0.35, 0.5, 0.28, 0.44, 0.3, 0.4][i], height: 4)
                                .padding(.leading, CGFloat(i % 3) * 8)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(hex: 0x1C1D22))
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .frame(width: w * 0.72, height: h * 0.62)
                .offset(x: w * 0.14, y: h * 0.2)

                // Dock
                HStack(spacing: 4) {
                    ForEach([Color.appBlue, .appGreen, .appOrange, .appPink, .appCyan], id: \.self) { c in
                        RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 10, height: 10)
                    }
                }
                .padding(4)
                .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
                .position(x: w / 2, y: h - 12)
            }
            .saturation(dimmed ? 0.2 : 1)
            .brightness(dimmed ? -0.35 : 0)
        }
    }
}

/// Etiqueta flotante tipo "● En vivo".
struct LiveBadge: View {
    var text: String
    var color: Color = .black.opacity(0.55)
    var showDot = true

    var body: some View {
        HStack(spacing: 6) {
            if showDot { Circle().fill(Color.appGreen).frame(width: 7, height: 7) }
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color, in: Capsule())
        .padding(10)
    }
}
