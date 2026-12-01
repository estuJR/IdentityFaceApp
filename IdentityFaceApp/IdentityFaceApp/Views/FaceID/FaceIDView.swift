import SwiftUI

/// Quién puede entrar a la Mac: el dueño (ID Owner) y la Familia.
struct FaceIDView: View {
    @Environment(AppStore.self) private var store
    @State private var showAdd = false
    @State private var editing: Person?
    @State private var enrolling: Person?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(caption: "Quién puede entrar", title: "Face ID")

                    SectionHeader("ID Owner")
                    if let owner = store.owner {
                        Button {
                            if owner.hasCurrentFace { editing = owner } else { enrolling = owner }
                        } label: {
                            HStack(spacing: 14) {
                                FaceThumb(person: owner, size: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(owner.name).font(.system(size: 17, weight: .semibold))
                                    Text(owner.hasCurrentFace ? "Dueño · \(owner.featurePrints.count) ángulos guardados"
                                         : owner.needsRescan ? "Dueño · mejoramos el reconocimiento" : "Dueño · rostro sin configurar")
                                        .font(.footnote).foregroundStyle(Color.appMuted)
                                    Pill(text: owner.hasCurrentFace ? "Rostro activo" : owner.needsRescan ? "Vuelve a escanear" : "Configurar rostro",
                                         style: owner.hasCurrentFace ? .ok : .neutral)
                                }
                                Spacer()
                                Image(systemName: owner.hasCurrentFace ? "chevron.right" : "faceid")
                                    .foregroundStyle(owner.hasCurrentFace ? Color.appMuted : Color.appBlue)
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
                                        Text(person.relation).font(.caption).foregroundStyle(Color.appMuted)
                                    }
                                    Spacer()
                                    if person.needsRescan {
                                        Pill(text: "Vuelve a escanear", style: .neutral)
                                    } else {
                                        Pill(text: person.canEnter ? "Puede entrar" : "Sin acceso", style: person.canEnter ? .ok : .bad)
                                    }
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

                    Text("Los rostros se guardan cifrados solo en tu iPhone y en tu Mac.")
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
            .sheet(item: $editing) { person in PersonDetailSheet(personID: person.id) }
            .fullScreenCover(item: $enrolling) { person in
                FaceEnrollmentView(personName: person.name) { prints, thumb in
                    store.setFace(for: person.id, prints: prints, thumbnail: thumb)
                }
            }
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
        } else {
            LetterAvatar(letter: person.name, color: person.palette.color, size: size)
        }
    }
}

// MARK: - Agregar a Familia

struct AddFaceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var relation = "Familia"
    @State private var scanning = false

    private let relations = ["Familia", "Mamá", "Papá", "Hermano", "Hermana", "Pareja", "Amigo"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $name)
                    Picker("Relación", selection: $relation) {
                        ForEach(relations, id: \.self) { Text($0) }
                    }
                } footer: {
                    Text("Después, esa persona se pone frente a tu iPhone y mueve la cabeza en círculo, como al configurar Face ID.")
                }
                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("Escanear rostro", systemImage: "faceid")
                    }
                    .disabled(cleanName.isEmpty)
                }
            }
            .navigationTitle("Agregar a Familia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .fullScreenCover(isPresented: $scanning, onDismiss: {
                if store.family.contains(where: { $0.name == cleanName && !$0.featurePrints.isEmpty }) { dismiss() }
            }) {
                FaceEnrollmentView(personName: cleanName) { prints, thumb in
                    store.addFamilyMember(name: cleanName, relation: relation, prints: prints, thumbnail: thumb)
                }
            }
        }
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }
}

// MARK: - Detalle de persona

struct PersonDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let personID: UUID

    @State private var scanning = false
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
                        LabeledContent("Rostro", value: person.hasCurrentFace ? "\(person.featurePrints.count) ángulos guardados"
                                       : person.needsRescan ? "Hay que volver a escanear" : "Sin configurar")
                        if person.role == .family {
                            Toggle("Puede entrar a la Mac", isOn: Binding(
                                get: { person.canEnter },
                                set: { store.setCanEnter(person, $0) }
                            ))
                            .tint(.appGreen)
                        }
                    }
                    Section {
                        Button {
                            scanning = true
                        } label: {
                            Label(person.hasCurrentFace ? "Volver a escanear rostro" : person.needsRescan ? "Volver a escanear (versión mejorada)" : "Configurar rostro", systemImage: "faceid")
                        }
                    } footer: {
                        Text("Si la Mac no te reconoce bien (por ejemplo con otra luz o con lentes), vuelve a escanear el rostro.")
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
                .fullScreenCover(isPresented: $scanning) {
                    FaceEnrollmentView(personName: person.name) { prints, thumb in
                        store.setFace(for: person.id, prints: prints, thumbnail: thumb)
                    }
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
}
