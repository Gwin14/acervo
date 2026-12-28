import AcervoDesign
import AcervoKit
import CloudKit
import SwiftData
import SwiftUI

struct CollectionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.isCovered) private var isCovered
    @Query(sort: [SortDescriptor(\ItemCollection.sortIndex), SortDescriptor(\ItemCollection.createdAt)]) private var collections: [ItemCollection]
    @Query(filter: #Predicate<Item> { $0.deletedAt == nil && !$0.isArchived }, sort: \Item.createdAt, order: .reverse) private var items: [Item]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if collections.isEmpty {
                    EmptyShelf(kind: .link, title: String(localized: "Monte sua primeira coleção"), message: String(localized: "Junte itens de qualquer tipo. Uma viagem, uma reforma, os discos do ano. Dá para compartilhar com outra pessoa.")) {
                        Button("Nova coleção") { app.router.sheet = .editCollection(nil) }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
                    }
                    .padding(.top, 40)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 18, alignment: .top)], spacing: 26) {
                        ForEach(collections) { c in
                            Button { app.router.show(.collection(c.id)) } label: { CollectionTile(collection: c, items: members(c)) }
                                .buttonStyle(PressStyle())
                                .contextMenu { CollectionMenu(collection: c) }
                                .dropDestination(for: ItemDrag.self) { drags, _ in
                                    guard !c.isSmart else { return }
                                    app.library.add(drags.compactMap { app.library.item($0.id) }, to: c)
                                    Haptic.success.play()
                                }
                        }
                    }
                }
                let tags = tagList
                if !tags.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("Tags")
                        FlowLayout { ForEach(tags, id: \.self) { t in Button { app.router.show(.tag(t)) } label: { Chip(t) }.buttonStyle(PressStyle()).contextMenu { TagMenu(tag: t) } } }
                    }
                }
            }
            .padding(app.router.isCompact ? 16 : 28)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fadesUnderToolbar()
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle(String(localized: "Coleções"))
        .largeTitle()
        .toolbar {
            if !isCovered { ToolbarItem(placement: .primaryAction) {
                Menu("Nova", systemImage: "plus") {
                    Button("Coleção", systemImage: "square.stack") { app.router.sheet = .editCollection(nil) }
                    Button("Coleção inteligente", systemImage: "gearshape.2") { app.router.sheet = .editSmart(nil) }
                }
            } }
        }
    }

    private func members(_ c: ItemCollection) -> [Item] {
        if let r = c.rule { return items.filter { r.matches($0) } }
        let token = JoinedKeys.token(c.id.uuidString)
        return items.filter { $0.collectionKeys.contains(token) }
    }

    private var tagList: [String] {
        var n: [String: Int] = [:]
        for i in items { for t in i.tags { n[t, default: 0] += 1 } }
        return n.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(30).map(\.key)
    }
}

/// Three newest things inside, piled up.
struct CollectionTile: View {
    let collection: ItemCollection
    let items: [Item]

    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Ink.panel)
                if items.isEmpty {
                    Image(systemName: collection.symbol).font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
                } else {
                    let top = Array(items.prefix(3))
                    ForEach(Array(top.enumerated()).reversed(), id: \.element.id) { i, item in
                        ObjectThumb(CardModel.cached(item), side: 92)
                            .rotationEffect(.degrees([-3, 9, -13][i]))
                            .offset(x: top.count == 1 ? 0 : [-12, 34, -44][i], y: [10, -4, -8][i])
                    }
                }
            }
            .frame(height: 148)
            .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(collection.name).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).multilineTextAlignment(.leading).foregroundStyle(.primary)
                    Text("\(items.count) itens").font(.caption).foregroundStyle(Ink.quiet).monospacedDigit()
                }
                Spacer(minLength: 0)
                if collection.isShared { Image(systemName: "person.2.fill").font(.caption).foregroundStyle(Ink.quiet).accessibilityLabel(Text("Compartilhada")) }
                if collection.isSmart { Image(systemName: "gearshape.2").font(.caption).foregroundStyle(Ink.quiet).accessibilityLabel(Text("Inteligente")) }
            }
            .padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
    }
}

struct SymbolPicker: View {
    @Binding var symbol: String
    static let all = ["square.stack", "star", "bookmark", "airplane", "house", "fork.knife", "cup.and.saucer", "cart", "gift", "paintpalette", "camera", "film", "music.note", "headphones", "guitars", "book", "graduationcap", "briefcase", "hammer", "wrench.and.screwdriver", "laptopcomputer", "gamecontroller", "figure.run", "bicycle", "leaf", "pawprint", "heart", "lightbulb", "map", "sofa"]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6, alignment: .top)], spacing: 6) {
            ForEach(Self.all, id: \.self) { s in
                Button { symbol = s; Haptic.tick.play() } label: {
                    Image(systemName: s).font(.title3).frame(width: 44, height: 44).foregroundStyle(symbol == s ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).background(symbol == s ? AnyShapeStyle(Ink.accentFill) : AnyShapeStyle(.clear), in: Circle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(symbol == s ? .isSelected : [])
            }
        }
    }
}

struct CollectionEditor: View {
    let id: UUID?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "square.stack"
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Nome", text: $name).focused($focused).onSubmit(save) }
                Section("Símbolo") { SymbolPicker(symbol: $symbol).padding(.vertical, 6) }
            }
            .formStyle(.grouped)
            .navigationTitle(id == nil ? "Nova coleção" : "Editar coleção")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", systemImage: "checkmark", action: save).disabled(name.nilIfBlank == nil) }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 440)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .onAppear { if let c = id.flatMap(app.library.collection) { name = c.name; symbol = c.symbol } else { focused = true } }
        .onDisappear { if !app.router.isSelecting { app.router.selection = [] } }
    }

    private func save() {
        guard let n = name.nilIfBlank else { return }
        if let c = id.flatMap(app.library.collection) { c.name = n; c.symbol = symbol; app.library.commit(c) } else {
            let c = app.library.createCollection(name: n, symbol: symbol)
            let waiting = app.router.selection.compactMap(app.library.item)
            if !waiting.isEmpty { app.library.add(waiting, to: c); app.router.endSelecting() }
        }
        Haptic.success.play()
        dismiss()
    }
}

struct SmartEditor: View {
    let id: UUID?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "gearshape.2"
    @State private var rule = SmartRule()
    @State private var tags = ""

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Nome", text: $name) } footer: { Text("Itens que combinam com as regras entram e saem sozinhos.") }
                Section("Tipos") {
                    FlowLayout {
                        ForEach(ItemKind.allCases) { k in
                            Button { if rule.kinds.contains(k) { rule.kinds.removeAll { $0 == k } } else { rule.kinds.append(k) }; Haptic.tick.play() } label: { Chip(k.pluralTitle, symbol: k.symbol, isOn: rule.kinds.contains(k)) }.buttonStyle(PressStyle())
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Regras") {
                    TextField("Tags, separadas por vírgula", text: $tags)
                    TextField("Contém o texto", text: $rule.text)
                    TextField("Do site", text: $rule.host)
                    Toggle("Só favoritos", isOn: $rule.onlyFavorites)
                    Toggle("Só Para depois", isOn: $rule.onlyLater)
                    Picker("Guardado nos últimos", selection: $rule.savedWithinDays) {
                        Text("Qualquer data").tag(Int?.none)
                        ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) dias").tag(Optional($0)) }
                    }
                }
                Section { LabeledContent("Itens que combinam", value: count.formatted()) }
            }
            .formStyle(.grouped)
            .navigationTitle(id == nil ? "Coleção inteligente" : "Editar regras")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", systemImage: "checkmark", action: save).disabled(name.nilIfBlank == nil || full.isEmpty) }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 600)
        #endif
        .onAppear { if let c = id.flatMap(app.library.collection) { name = c.name; symbol = c.symbol; rule = c.rule ?? SmartRule(); tags = rule.tags.joined(separator: ", ") } }
    }

    private var full: SmartRule { var r = rule; r.tags = tags.split(separator: ",").map { String($0).asTag }.filter { !$0.isEmpty }; return r }
    private var count: Int { full.isEmpty ? 0 : app.library.allItems().count { full.matches($0) } }

    private func save() {
        if let c = id.flatMap(app.library.collection) { c.name = name; c.rule = full; app.library.commit(c) } else { app.library.createCollection(name: name, symbol: symbol, rule: full) }
        Haptic.success.play()
        dismiss()
    }
}

/// Invite someone to a collection with an iCloud link.
struct ShareCollectionView: View {
    let id: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var link: URL?
    @State private var people: [CloudSync.Person] = []
    @State private var anyone = true
    @State private var working = false
    @State private var error: String?
    @State private var confirmsStop = false

    var body: some View {
        let shelf = app.library.collection(id)
        NavigationStack {
            Form {
                if let shelf {
                    Section {
                        CollectionTile(collection: shelf, items: Array(app.library.items(in: shelf).prefix(3))).frame(maxWidth: 230).frame(maxWidth: .infinity).listRowBackground(Color.clear)
                    }
                    if let link {
                        Section {
                            ShareLink(item: link, preview: SharePreview(shelf.name)) { Label("Enviar convite", systemImage: "square.and.arrow.up") }
                            Button("Copiar link", systemImage: "link") { Clipboard.copy(link.absoluteString); app.show(Toast(text: String(localized: "Link copiado"))) }
                        } footer: { Text("Quem abrir o link em um aparelho Apple com o Acervo passa a ver e guardar itens nesta coleção.") }
                    } else {
                        Section {
                            Toggle("Qualquer pessoa com o link", isOn: $anyone)
                            Button { create(shelf) } label: { HStack { Text(working ? "Criando o link" : "Criar link do iCloud"); Spacer(); if working { ProgressView().controlSize(.small) } } }.disabled(working)
                        } footer: { Text(error ?? (anyone ? String(localized: "As duas pessoas podem adicionar, editar e remover itens da coleção.") : String(localized: "Só quem você convidar pelo iCloud consegue abrir."))) }
                    }
                    if !people.isEmpty {
                        Section("Pessoas") {
                            ForEach(people) { p in
                                HStack {
                                    Image(systemName: "person.crop.circle.fill").font(.title2).foregroundStyle(Ink.quiet)
                                    Text(p.isMe ? String(localized: "Você") : p.name)
                                    Spacer()
                                    Text(p.isOwner ? "Dono" : p.hasAccepted ? "Participa" : "Convidado").foregroundStyle(Ink.quiet).font(.subheadline)
                                }
                            }
                        }
                    }
                    if shelf.isShared { Section { Button(shelf.isOwnedByMe ? "Parar de compartilhar" : "Sair da coleção", role: .destructive) { confirmsStop = true } } }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Compartilhar")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark") { dismiss() } } }
            .confirmationDialog("Parar de compartilhar esta coleção?", isPresented: $confirmsStop, titleVisibility: .visible) {
                Button("Parar", role: .destructive) { if let shelf { stop(shelf) } }
            } message: { Text("As outras pessoas perdem o acesso. Seus itens continuam com você.") }
        }
        #if os(macOS)
        .frame(width: 440, height: 520)
        #endif
        .task { link = shelf?.shareURL; if let shelf { people = await app.sync.people(in: shelf) } }
    }

    private func create(_ shelf: ItemCollection) {
        working = true
        error = nil
        Task {
            do {
                let share = try await app.sync.share(shelf, access: anyone ? .anyone : .invited)
                withAnimation(Motion.settle) { link = share.url }
                Haptic.success.play()
                people = await app.sync.people(in: shelf)
            } catch { self.error = error.localizedDescription }
            working = false
        }
    }

    private func stop(_ shelf: ItemCollection) {
        Task {
            do { try await app.sync.stopSharing(shelf); dismiss() } catch { self.error = error.localizedDescription }
        }
    }
}
