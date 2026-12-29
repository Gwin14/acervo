import CloudKit
import Foundation
import SwiftData
import Testing
@testable import AcervoKit

@MainActor
@Suite(.serialized)
struct LibraryTests {
    let library: Library

    /// Files go to a throwaway folder, never to the library of whoever runs the tests.
    static let sandbox: Void = {
        guard ProcessInfo.processInfo.environment["ACERVO_HOME"] == nil else { return }
        setenv("ACERVO_HOME", FileManager.default.temporaryDirectory.appending(path: "AcervoTests-\(UUID().uuidString)").path(), 1)
    }()

    init() throws {
        Self.sandbox
        library = Library(container: try Library.makeContainer(inMemory: true))
    }

    private func capture(_ url: String, tags: [String] = []) -> Capture {
        Capture(url: URL(string: url)!, title: "Título", tags: tags)
    }

    @Test func savingTwiceKeepsOneItem() throws {
        let a = try #require(library.save(capture("https://example.com/a?utm_source=x", tags: ["um"])))
        let b = try #require(library.save(capture("https://www.example.com/a/", tags: ["dois"])))
        #expect(a.id == b.id)
        #expect(library.allItems().count == 1)
        #expect(Set(a.tags) == ["um", "dois"])
        #expect(library.lastArrival?.wasDuplicate == true)
    }

    @Test func samePageSharedTwiceIsOneArrival() throws {
        try Inbox.put(capture("https://example.com/partilha"))
        try Inbox.put(capture("https://example.com/partilha?utm_source=y"))
        #expect(library.drainInbox() == 1)
        #expect(library.allItems().count == 1)
        #expect(library.lastArrival?.wasDuplicate == false)
        try Inbox.put(capture("https://example.com/partilha"))
        #expect(library.drainInbox() == 1)
        #expect(library.lastArrival?.wasDuplicate == true)
    }

    @Test func noteSplitsTitle() throws {
        let n = try #require(library.save(Capture.from(text: "Lista de mercado\narroz\nfeijão")))
        #expect(n.kind == .note)
        #expect(n.title == "Lista de mercado")
        #expect(n.body == "arroz\nfeijão")
    }

    @Test func renamingIsSavedAndFindable() throws {
        let n = try #require(library.save(Capture.from(text: "Nome antigo\ntexto")))
        n.needsUpload = false
        let before = n.updatedAt
        library.rename(n, to: "  Nome novo ")
        #expect(n.title == "Nome novo")
        #expect(n.updatedAt > before && n.needsUpload)
        #expect(library.search("nome novo").count == 1)
        let after = n.updatedAt
        library.rename(n, to: "Nome novo")
        #expect(n.updatedAt == after)
    }

    @Test func searchFindsWithoutAccents() throws {
        library.save(Capture.from(text: "Receita de pão de queijo\npolvilho azedo"))
        library.save(Capture.from(text: "Outra coisa\nnada a ver"))
        #expect(library.search("PAO queijo").count == 1)
        #expect(library.search("polvilho").count == 1)
        #expect(library.search("pao carro").isEmpty)
        #expect(library.related(to: "o que eu salvei sobre queijo?").count == 1)
    }

    @Test func trashRestoresAndPurges() throws {
        let n = try #require(library.save(Capture.from(text: "Apagar isto\nagora")))
        library.moveToTrash([n])
        #expect(library.allItems().isEmpty)
        library.restore([n])
        #expect(library.allItems().count == 1)
        library.moveToTrash([n])
        n.deletedAt = .now.addingTimeInterval(-31 * 86_400)
        var removed: [Library.DeletedRecord] = []
        library.onDelete = { removed += $0 }
        library.purgeTrash()
        #expect(library.allItems(includingTrash: true).isEmpty)
        #expect(removed.count == 1)
    }

    @Test func collectionsAndSmartRules() throws {
        let shelf = library.createCollection(name: "Cozinha")
        let n = try #require(library.save(Capture.from(text: "Bolo\nde cenoura")))
        library.add([n], to: shelf)
        #expect(library.items(in: shelf).count == 1)
        let smart = library.createCollection(name: "Notas", rule: SmartRule(kinds: [.note]))
        #expect(library.items(in: smart).count == 1)
        library.delete(shelf)
        #expect(n.collectionIDs.isEmpty)
        #expect(library.allItems().count == 1)
    }

    @Test func renamingATagMerges() throws {
        let n = try #require(library.save(Capture.from(text: "Bolo\nde cenoura")))
        n.tags = ["doce", "receita"]
        library.commit(n)
        library.renameTag("doce", to: "Receita")
        #expect(n.tags == ["receita"])
    }

    // MARK: Sync

    @Test func itemSurvivesTheTripToCloudKit() throws {
        let item = Item(url: URL(string: "https://example.com/livro")!, kind: .book, title: "Dom Casmurro")
        item.subtitle = "Machado de Assis"
        item.tags = ["clássico"]
        item.meta.pageCount = 256
        item.highlights = [Highlight(text: "olhos de ressaca", blockIndex: 3)]
        item.isFavorite = true
        item.progress = 0.4
        let shelf = UUID()
        item.collectionIDs = [shelf]

        let record = RecordMapper.record(for: item)
        #expect(record.recordID.zoneID.zoneName == "Library")
        #expect(record.encryptedValues.allKeys().contains("title"), "contents must be encrypted fields")
        #expect(!record.encryptedValues.allKeys().contains("kind"))

        let copy = Item(id: item.id)
        RecordMapper.apply(record, to: copy, zoneKey: "")
        #expect(copy.title == item.title)
        #expect(copy.subtitle == "Machado de Assis")
        #expect(copy.kind == .book)
        #expect(copy.tags == ["clássico"])
        #expect(copy.meta.pageCount == 256)
        #expect(copy.highlights.first?.text == "olhos de ressaca")
        #expect(copy.isFavorite)
        #expect(copy.collectionIDs == [shelf])
        #expect(copy.normalizedURL == item.normalizedURL)
        #expect(copy.needsUpload == false)
        #expect(copy.searchText.contains("casmurro"))
    }

    @Test func latestEditWins() throws {
        let item = Item(kind: .note, title: "a")
        let record = RecordMapper.record(for: item)
        record["updatedAt"] = Date.now.addingTimeInterval(-60)
        #expect(RecordMapper.keepsLocal(needsUpload: true, localDate: .now, record: record))
        #expect(!RecordMapper.keepsLocal(needsUpload: false, localDate: .now, record: record))
        record["updatedAt"] = Date.now.addingTimeInterval(60)
        #expect(!RecordMapper.keepsLocal(needsUpload: true, localDate: .now, record: record))
    }

    @Test func zoneAddressesRoundTrip() {
        let id = UUID()
        let mine = ZoneAddress.owned(collection: id)
        #expect(ZoneAddress(zoneID: mine.zoneID, isSharedDatabase: false) == mine)
        let theirs = CKRecordZone.ID(zoneName: "Shared-\(id)", ownerName: "_abc123")
        let address = ZoneAddress(zoneID: theirs, isSharedDatabase: true)
        #expect(address.isInSharedDatabase)
        #expect(address.zoneID == theirs)
        #expect(ZoneAddress(key: "").zoneID.zoneName == "Library")
    }

    @Test func movingToASharedShelfChangesZone() throws {
        let shelf = library.createCollection(name: "Viagem")
        shelf.zoneKey = ZoneAddress.owned(collection: shelf.id).key
        let n = try #require(library.save(Capture.from(text: "Hotel\nperto da praia")))
        n.recordSystemFields = Data([1])
        var removed: [Library.DeletedRecord] = []
        library.onDelete = { removed += $0 }
        library.add([n], to: shelf)
        #expect(n.zoneKey == shelf.zoneKey)
        #expect(removed.map(\.zoneKey) == [""])
        library.remove([n], from: shelf)
        #expect(n.zoneKey == "")
        #expect(removed.last?.zoneKey == shelf.zoneKey)
    }

    // MARK: Transfer

    @Test func backupRoundTrip() async throws {
        let shelf = library.createCollection(name: "Cozinha")
        let n = try #require(library.save(Capture.from(text: "Bolo\nde cenoura")))
        n.remark = "da vó"
        library.add([n], to: shelf)
        let data = try Exporter.export(.backup, items: library.allItems(), collections: library.collections(), feeds: [])

        let other = Library(container: try Library.makeContainer(inMemory: true))
        let plan = try Importer.read(data, fileName: "acervo.json")
        #expect(plan.count == 1 && plan.folderCount == 1)
        let r = await other.run(plan)
        #expect(r.added == 1)
        let copy = try #require(other.allItems().first)
        #expect(copy.title == "Bolo" && copy.body == "de cenoura" && copy.remark == "da vó")
        #expect(other.items(in: try #require(other.collections().first)).count == 1)
        let again = await other.run(plan)
        #expect(again.added == 0 && again.skipped == 1)
    }

    @Test func readsBrowserBookmarks() throws {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1><TITLE>Bookmarks</TITLE><H1>Bookmarks</H1>
        <DL><p>
        <DT><H3>Bookmarks bar</H3><DL><p>
          <DT><A HREF="https://a.com" ADD_DATE="1700000000">A</A>
          <DT><H3>Receitas</H3><DL><p>
            <DT><A HREF="https://b.com" TAGS="doce,bolo">B</A><DD>uma nota
          </DL><p>
        </DL><p>
        </DL>
        """
        let r = try Importer.read(Data(html.utf8), fileName: "bookmarks.html").records
        #expect(r.count == 2)
        #expect(r[0].folder == nil)
        #expect(r[0].createdAt == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(r[1].folder == "Receitas")
        #expect(r[1].tags == ["doce", "bolo"])
        #expect(r[1].excerpt == "uma nota")
    }

    @Test func readsRaindropAndPocketCSV() throws {
        let raindrop = "id,title,note,excerpt,url,folder,tags,created,cover,highlights,favorite\n1,\"Olá, \"\"mundo\"\"\",minha nota,resumo,https://a.com/x,Design,\"ui, ios\",2024-01-02T03:04:05.000Z,,,true\n"
        let a = try Importer.read(Data(raindrop.utf8), fileName: "raindrop.csv").records
        #expect(a.count == 1)
        #expect(a[0].title == "Olá, \"mundo\"")
        #expect(a[0].folder == "Design" && a[0].isFavorite && a[0].createdAt != nil)
        #expect(a[0].tags.map(\.asTag) == ["ui", "ios"])
        let pocket = "title,url,time_added,tags,status\nX,https://b.com,1700000000,um|dois,archive\n"
        let b = try Importer.read(Data(pocket.utf8), fileName: "part_0.csv").records
        #expect(b[0].tags == ["um", "dois"] && b[0].isArchived)
    }

    @Test func htmlExportReadsBack() throws {
        let i = Item(url: URL(string: "https://a.com/?q=1&b=2")!, kind: .article, title: "A & B")
        i.tags = ["x"]
        let data = try Exporter.export(.html, items: [i], collections: [], feeds: [])
        let r = try Importer.read(data, fileName: "a.html").records
        #expect(r.count == 1 && r[0].title == "A & B" && r[0].url?.absoluteString == "https://a.com/?q=1&b=2" && r[0].tags == ["x"])
    }

    @Test func opmlRoundTrip() throws {
        let f = Feed(url: URL(string: "https://a.com/feed")!, title: "Blog & cia")
        let plan = try Importer.read(try Exporter.export(.opml, items: [], collections: [], feeds: [f]), fileName: "f.opml")
        #expect(plan.feeds.count == 1 && plan.feeds[0].title == "Blog & cia")
    }

    @Test func keywordsWithoutAppleIntelligence() {
        let tags = Intelligence.keywords(in: "The telescope captured new galaxies. Astronomers used the telescope to measure galaxies far away. The telescope will launch again.")
        #expect(tags.contains("telescope"))
    }
}
