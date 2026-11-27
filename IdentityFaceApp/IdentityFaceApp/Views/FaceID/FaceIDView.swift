import PhotosUI
import SwiftUI

/// Quién puede entrar a la Mac: el dueño (ID Owner) y la Familia.
struct FaceIDView: View {
    @Environment(AppStore.self) private var store
    @State private var showAdd = false
    @State private var showTest = false
    @State private var editing: Person?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(caption: "Quién puede entrar", title: "Face ID")

                    SectionHeader("ID Owner")
                    if let owner = store.owner {
                        Button { editing = owner } label: {
                            HStack(spacing: 14) {
                                FaceThumb(person: owner, size: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(owner.name).font(.system(size: 17, weight: .semibold))
                                    Text("Dueño · \(owner.photoCount) fotos registradas")
                                        .font(.footnote).foregroundStyle(Color.appMuted)
                                    Pill(text: owner.featurePrints.isEmpty ? "Registra tu rostro" : "Rostro activo",
                                         style: owner.featurePrints.isEmpty ? .neutral : .ok)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Color.appMuted)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    }

                    SectionHeader("Familia · \(store.family.count) \(store.family.count == 1 ? "persona" : "personas")")
                    VStack(spacing: 0) {
                        if store.family.isEmpty {
                            Text("Agrega rostros para que otros puedan entrar.")
                                .font(.subheadline).foregroundStyle(Color.appMuted).padding(.vertical, 12)
                        }
                        ForEach(Array(store.family.enumerated()), id: \.element.id) { i, person in
                            if i > 0 { RowDivider() }
                            Button { editing = person } label: {
                                HStack(spacing: 12) {
                                    FaceThumb(person: person, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(person.name).font(.subheadline)
                                        Text("\(person.relation) · \(person.photoCount) fotos")
                                            .font(.caption).foregroundStyle(Color.appMuted)
                                    }
                                    Spacer()
                                    Pill(text: person.canEnter ? "Puede entrar" : "Sin acceso", style: person.canEnter ? .ok : .bad)
                                }
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card(padding: 14)

                    Button { showAdd = true } label: {
                        Label("Agregar rostro a Familia", systemImage: "plus")
                    }
                    .buttonStyle(.wide(.blue))
                    .padding(.top, 4)

                    Button { showTest = true } label: {
                        Label("Probar reconocimiento", systemImage: "faceid")
                    }
                    .buttonStyle(.wide(.gray))
                    .padding(.top, 10)

                    Text("Los rostros se guardan cifrados solo en tus dispositivos.")
                        .font(.footnote)
                        .foregroundStyle(Color.appMuted)
                        .padding(.top, 12)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAdd) { AddFaceSheet() }
            .sheet(isPresented: $showTest) { TestRecognitionSheet() }
            .sheet(item: $editing) { person in PersonDetailSheet(personID: person.id) }
        }
    }
}

/// Miniatura del rostro o la inicial con color.
struct FaceThumb: View {
    let person: Person
    var size: CGFloat = 40

    var body: some View {
        if let data = person.thumbnail, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else if person.role == .owner {
            Silhouette(subject: .owner)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else {
            LetterAvatar(letter: person.name, color: person.palette.color, size: size)
        }
    }
}

// MARK: - Agregar rostro

struct AddFaceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var relation = "Familia"
    @State private var images: [UIImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var error: String?
    @State private var saving = false

    private let goal = 6
    private let relations = ["Familia", "Mamá", "Papá", "Hermano", "Hermana", "Pareja", "Amigo"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $name)
                    Picker("Relación", selection: $relation) {
                        ForEach(relations, id: \.self) { Text($0) }
                    }
                }

                Section {
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .stroke(Color.appBlue.opacity(0.4), lineWidth: 3)
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .trim(from: 0, to: min(Double(images.count) / Double(goal), 1))
                                .stroke(Color.appGreen, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            Image(systemName: "faceid").font(.system(size: 48)).foregroundStyle(Color.appBlue)
                        }
                        .frame(width: 110, height: 110)
                        Text("Captura \(images.count) de \(goal)").font(.footnote).foregroundStyle(Color.appMuted)

                        if !images.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    ForEach(images.indices, id: \.self) { i in
                                        Image(uiImage: images[i]).resizable().scaledToFill()
                                            .frame(width: 54, height: 54)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                    if CameraPicker.isAvailable {
                        Button { showCamera = true } label: { Label("Tomar foto con la cámara", systemImage: "camera") }
                    }
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: goal, matching: .images) {
                        Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text("Rostro")
                } footer: {
                    Text("Usa fotos de frente y de lado, con buena luz y una sola persona. Mientras más fotos, mejor reconoce.")
                }

                if let error {
                    Section { Text(error).foregroundStyle(Color.appRed) }
                }
            }
            .navigationTitle("Agregar a Familia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Guardar") { save() }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || images.isEmpty)
                    }
                }
            }
            .onChange(of: pickerItems) { _, items in
                Task {
                    for item in items {
                        if let raw = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: raw) {
                            images.append(image)
                        }
                    }
                    pickerItems = []
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in images.append(image) }
                    .ignoresSafeArea()
            }
        }
    }

    private func save() {
        saving = true
        error = nil
        Task {
            do {
                try await store.addPerson(name: name.trimmingCharacters(in: .whitespaces), relation: relation, images: images)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Detalle de persona

struct PersonDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let personID: UUID

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var error: String?
    @State private var working = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            if let person = store.data.people.first(where: { $0.id == personID }) {
                Form {
                    Section {
                        HStack(spacing: 14) {
                            FaceThumb(person: person, size: 72)
                            VStack(alignment: .leading) {
                                Text(person.name).font(.title3.bold())
                                Text(person.role == .owner ? "Dueño" : person.relation).foregroundStyle(Color.appMuted)
                            }
                        }
                    }
                    Section {
                        LabeledContent("Fotos registradas", value: "\(person.photoCount)")
                        LabeledContent("Huellas biométricas", value: "\(person.featurePrints.count)")
                        if person.role == .family {
                            Toggle("Puede entrar a la Mac", isOn: Binding(
                                get: { person.canEnter },
                                set: { store.setCanEnter(person, $0) }
                            ))
                            .tint(.appGreen)
                        }
                    } footer: {
                        if person.featurePrints.isEmpty {
                            Text("Estos datos son de ejemplo. Agrega fotos reales para que el reconocimiento funcione.")
                        }
                    }
                    Section("Agregar fotos") {
                        if CameraPicker.isAvailable {
                            Button { showCamera = true } label: { Label("Tomar foto con la cámara", systemImage: "camera") }
                        }
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 6, matching: .images) {
                            Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
                        }
                        if working { ProgressView("Analizando rostro…") }
                        if let error { Text(error).foregroundStyle(Color.appRed) }
                    }
                    if person.role == .family {
                        Section {
                            Button("Quitar de Familia", role: .destructive) { confirmDelete = true }
                        }
                    }
                }
                .navigationTitle(person.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
                .onChange(of: pickerItems) { _, items in
                    guard !items.isEmpty else { return }
                    Task {
                        var imgs: [UIImage] = []
                        for item in items {
                            if let raw = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: raw) { imgs.append(img) }
                        }
                        pickerItems = []
                        await add(imgs, to: person)
                    }
                }
                .fullScreenCover(isPresented: $showCamera) {
                    CameraPicker { image in Task { await add([image], to: person) } }
                        .ignoresSafeArea()
                }
                .confirmationDialog("¿Quitar a \(person.name)? Ya no podrá entrar a la Mac.", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Quitar", role: .destructive) {
                        store.remove(person)
                        dismiss()
                    }
                }
            }
        }
    }

    private func add(_ images: [UIImage], to person: Person) async {
        working = true
        error = nil
        do { try await store.addPhotos(to: person, images: images) } catch { self.error = error.localizedDescription }
        working = false
    }
}

// MARK: - Probar reconocimiento

/// Elige una foto y la app dice a quién se parece (análisis biométrico real con Vision).
struct TestRecognitionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var result: FaceMatch?
    @State private var error: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack {
                        if let image {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            Color.appCard
                            Image(systemName: "faceid").font(.system(size: 44)).foregroundStyle(Color.appMuted)
                        }
                        if working { Color.black.opacity(0.4); ProgressView().tint(.white) }
                    }
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("Elegir una foto", systemImage: "photo")
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.appBlue, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                            .font(.system(size: 16, weight: .semibold))
                    }

                    if let result {
                        HStack(spacing: 12) {
                            IconBadge(systemName: result.isKnown ? "checkmark.shield" : "exclamationmark.shield",
                                      color: result.isKnown ? .appGreen : .appRed, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.isKnown ? "Es \(result.person!.name)" : "No reconocido").font(.headline)
                                Text(result.distance.isFinite
                                     ? "Distancia \(String(format: "%.2f", result.distance)) · límite \(String(format: "%.2f", store.data.matchThreshold))"
                                     : "No hay rostros registrados con fotos reales todavía.")
                                    .font(.caption).foregroundStyle(Color.appMuted)
                            }
                            Spacer()
                        }
                        .card()
                    }
                    if let error {
                        Text(error).foregroundStyle(Color.appRed).font(.subheadline)
                    }
                }
                .padding(18)
            }
            .background(Color.appBackground)
            .navigationTitle("Probar reconocimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    working = true
                    result = nil
                    error = nil
                    if let raw = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: raw) {
                        image = img
                        do { result = try await store.identify(img) } catch { self.error = error.localizedDescription }
                    }
                    working = false
                    pickerItem = nil
                }
            }
        }
    }
}

// MARK: - Cámara

/// Cámara del iPhone (UIImagePickerController). En el simulador no hay cámara.
struct CameraPicker: UIViewControllerRepresentable {
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onCapture(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
