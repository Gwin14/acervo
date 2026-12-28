import CloudKit
import Foundation

/// Address of a CloudKit zone, stored on items as plain text.
/// `""` is the personal library, `p:` a collection shared by me, `s:` one shared with me.
public struct ZoneAddress: Hashable, Sendable {
    public static let libraryName = "Library"
    public var key: String

    public init(key: String) { self.key = key }

    public static func owned(collection: UUID) -> ZoneAddress { ZoneAddress(key: "p:Shared-\(collection.uuidString)") }

    public init(zoneID: CKRecordZone.ID, isSharedDatabase: Bool) {
        if isSharedDatabase { key = "s:\(zoneID.zoneName):\(zoneID.ownerName)" }
        else { key = zoneID.zoneName == Self.libraryName ? "" : "p:\(zoneID.zoneName)" }
    }

    public var isInSharedDatabase: Bool { key.hasPrefix("s:") }

    public var zoneID: CKRecordZone.ID {
        let parts = key.split(separator: ":", maxSplits: 2).map(String.init)
        if key.hasPrefix("s:"), parts.count == 3 { return CKRecordZone.ID(zoneName: parts[1], ownerName: parts[2]) }
        if key.hasPrefix("p:"), parts.count == 2 { return CKRecordZone.ID(zoneName: parts[1], ownerName: CKCurrentUserDefaultName) }
        return CKRecordZone.ID(zoneName: Self.libraryName, ownerName: CKCurrentUserDefaultName)
    }
}

/// Translates between library objects and CloudKit records. Contents use
/// encrypted fields, so titles, links and notes are unreadable on the server.
public enum RecordMapper {
    public static func systemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func base(type: String, id: UUID, zoneKey: String, systemFields: Data?) -> CKRecord {
        let recordID = CKRecord.ID(recordName: id.uuidString, zoneID: ZoneAddress(key: zoneKey).zoneID)
        if let systemFields, let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) {
            coder.requiresSecureCoding = true
            if let record = CKRecord(coder: coder), record.recordID == recordID { return record }
        }
        return CKRecord(recordType: type, recordID: recordID)
    }

    // MARK: Item

    public static func record(for item: Item) -> CKRecord {
        let r = base(type: "Item", id: item.id, zoneKey: item.zoneKey, systemFields: item.recordSystemFields)
        let e = r.encryptedValues
        e["url"] = item.urlString
        e["title"] = item.title
        e["subtitle"] = item.subtitle
        e["excerpt"] = item.excerpt
        e["summary"] = item.summary
        e["body"] = item.body
        e["remark"] = item.remark
        e["siteName"] = item.siteName
        e["tags"] = item.tagsJoined
        e["collections"] = item.collectionKeys
        e["coverURL"] = item.coverURLString
        e["iconURL"] = item.iconURLString
        e["palette"] = item.paletteHex
        e["meta"] = item.metaData
        e["highlights"] = item.highlightsData
        r["kind"] = item.kindRaw
        r["state"] = item.stateRaw
        r["kindIsManual"] = item.kindIsManual
        r["ownsCover"] = item.ownsCover
        r["coverAspect"] = item.coverAspect
        r["createdAt"] = item.createdAt
        r["updatedAt"] = item.updatedAt
        r["deletedAt"] = item.deletedAt
        r["isFavorite"] = item.isFavorite
        r["isArchived"] = item.isArchived
        r["isLater"] = item.isLater
        r["progress"] = item.progress
        // Networks sign the address of a picture for a few days only, so the picture itself has to go along.
        if item.ownsCover || item.kind == .social, r["cover"] == nil, CoverStore.exists(item.id) { r["cover"] = CKAsset(fileURL: CoverStore.url(for: item.id)) }
        return r
    }

    /// Returns true when the cover must be downloaded from the web.
    @discardableResult
    public static func apply(_ r: CKRecord, to item: Item, zoneKey: String) -> Bool {
        let e = r.encryptedValues
        let oldCover = item.coverURLString
        item.urlString = e["url"]
        item.normalizedURL = item.url.map { URLNormalizer.key(for: $0) }
        item.host = item.url.map { URLNormalizer.displayHost($0) } ?? ""
        item.title = e["title"] ?? ""
        item.subtitle = e["subtitle"] ?? ""
        item.excerpt = e["excerpt"] ?? ""
        item.summary = e["summary"] ?? ""
        item.body = e["body"] ?? ""
        item.remark = e["remark"] ?? ""
        item.siteName = e["siteName"] ?? ""
        item.tagsJoined = e["tags"] ?? ""
        item.collectionKeys = e["collections"] ?? ""
        item.coverURLString = e["coverURL"]
        item.iconURLString = e["iconURL"]
        item.paletteHex = e["palette"] ?? ""
        item.metaData = e["meta"]
        item.highlightsData = e["highlights"]
        item.kindRaw = r["kind"] ?? ItemKind.link.rawValue
        item.stateRaw = r["state"] ?? ItemState.ready.rawValue
        item.kindIsManual = r["kindIsManual"] ?? false
        item.ownsCover = r["ownsCover"] ?? false
        item.coverAspect = r["coverAspect"] ?? 0
        item.createdAt = r["createdAt"] ?? r.creationDate ?? .now
        item.updatedAt = r["updatedAt"] ?? r.modificationDate ?? .now
        item.deletedAt = r["deletedAt"]
        item.isFavorite = r["isFavorite"] ?? false
        item.isArchived = r["isArchived"] ?? false
        item.isLater = r["isLater"] ?? false
        item.progress = r["progress"] ?? 0
        item.zoneKey = zoneKey
        item.recordSystemFields = systemFields(of: r)
        item.needsUpload = false
        item.refreshSearchText()
        if let asset = r["cover"] as? CKAsset, let file = asset.fileURL, let data = try? Data(contentsOf: file) {
            CoverStore.save(data, for: item.id, maxPixel: 2000)
            return false
        }
        return item.coverURLString != nil && (oldCover != item.coverURLString || !CoverStore.exists(item.id))
    }

    // MARK: Collection

    public static func record(for c: ItemCollection) -> CKRecord {
        let r = base(type: "Collection", id: c.id, zoneKey: c.zoneKey, systemFields: c.recordSystemFields)
        r.encryptedValues["name"] = c.name
        r.encryptedValues["rule"] = c.ruleData
        r["symbol"] = c.symbol
        r["sortIndex"] = c.sortIndex
        r["createdAt"] = c.createdAt
        r["updatedAt"] = c.updatedAt
        return r
    }

    public static func apply(_ r: CKRecord, to c: ItemCollection, zoneKey: String) {
        c.name = r.encryptedValues["name"] ?? c.name
        c.ruleData = r.encryptedValues["rule"]
        c.symbol = r["symbol"] ?? c.symbol
        c.sortIndex = r["sortIndex"] ?? c.sortIndex
        c.createdAt = r["createdAt"] ?? c.createdAt
        c.updatedAt = r["updatedAt"] ?? .now
        c.zoneKey = zoneKey
        c.isOwnedByMe = !ZoneAddress(key: zoneKey).isInSharedDatabase
        c.recordSystemFields = systemFields(of: r)
        c.needsUpload = false
    }

    // MARK: Feed

    public static func record(for f: Feed) -> CKRecord {
        let r = base(type: "Feed", id: f.id, zoneKey: "", systemFields: f.recordSystemFields)
        r.encryptedValues["url"] = f.urlString
        r.encryptedValues["title"] = f.title
        r.encryptedValues["detail"] = f.detail
        r.encryptedValues["site"] = f.siteURLString
        r.encryptedValues["icon"] = f.iconURLString
        r["kind"] = f.kindRaw
        r["createdAt"] = f.createdAt
        r["updatedAt"] = f.updatedAt
        return r
    }

    public static func apply(_ r: CKRecord, to f: Feed) {
        f.urlString = r.encryptedValues["url"] ?? f.urlString
        f.title = r.encryptedValues["title"] ?? f.title
        f.detail = r.encryptedValues["detail"] ?? ""
        f.siteURLString = r.encryptedValues["site"]
        f.iconURLString = r.encryptedValues["icon"]
        f.kindRaw = r["kind"] ?? f.kindRaw
        f.createdAt = r["createdAt"] ?? f.createdAt
        f.updatedAt = r["updatedAt"] ?? .now
        f.recordSystemFields = systemFields(of: r)
        f.needsUpload = false
    }

    /// The most recent edit wins. Ties go to the server so devices converge.
    public static func keepsLocal(needsUpload: Bool, localDate: Date, record: CKRecord) -> Bool {
        guard needsUpload, let remote = record["updatedAt"] as? Date else { return false }
        return localDate > remote
    }
}
