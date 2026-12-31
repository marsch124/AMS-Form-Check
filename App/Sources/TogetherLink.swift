import Foundation
import CloudKit
import SwiftUI
import AVFoundation
import Network
import FormCheckCore

/// Two people see each other's clips. One of them (the owner) has a private place in their iCloud, "Together", and
/// lets exactly one other person in, by that person's Apple email. Each side puts its own clips there: a small,
/// already cut copy of the video, a still, and what belongs to the clip. The other side only looks at them.
/// Nothing of it ever enters `formcheck.json`; without the link the app is what it was.
@MainActor
final class TogetherLink: ObservableObject {
    static let shared = TogetherLink()
    enum Role: String { case none = "", owner, member }

    @Published private(set) var role: Role
    @Published private(set) var busy = false
    @Published private(set) var problem = ""
    @Published private(set) var lastSynced: Date?
    @Published private(set) var shareURL: URL?
    /// His own clips that are not with the other person yet.
    @Published private(set) var waiting = 0
    /// Videos wait for Wi-Fi: this device is on a mobile connection.
    @Published private(set) var waitsForWiFi = false
    /// Some of his clips cannot be sent: Photos is closed to the app, their video is not on this device, or it failed.
    @Published private(set) var photosClosed = false
    @Published private(set) var elsewhere = 0
    @Published private(set) var stopping = false
    /// What came of inviting, joining or stopping; a sync does not wipe it away.
    @Published private(set) var notice = ""
    /// Stop was confirmed but could not be finished yet (no internet, the app was closed): nothing is sent any more,
    /// and it is tried again until it is done.
    @Published private(set) var leaving = false { didSet { defaults.set(leaving, forKey: "togetherLeaving") } }
    /// The one who invited sees what became of the invitation.
    enum Other { case unknown, invited, joined, left }
    @Published private(set) var other: Other = .unknown
    @Published private(set) var guests: [SharedClip] = []

    weak var store: Store?
    /// 🚨 Only touched on a real device in real use: tests and the demo never reach iCloud.
    private lazy var container = CKContainer(identifier: StoreFiles.containerID)
    private let defaults = UserDefaults.standard
    private let net = NWPathMonitor()
    private var onWiFi = false
    private var loop: Task<Void, Never>?
    private var again = false
    private var runner: Task<Void, Never>?
    /// Inviting, joining and stopping change whose place is looked at: no syncing meanwhile.
    private var halted = false
    /// The Film page is open: making and sending videos would take pictures away from the camera.
    var filming = false { didSet { if filming { runner?.cancel() } else if oldValue, role != .none { sync() } } }
    /// Clips that could not be made ready are tried again after ten minutes, not every minute.
    private var tryAgain: [String: Date] = [:]
    private var joinedAt: Date? { get { defaults.object(forKey: "togetherJoined") as? Date } set { defaults.set(newValue, forKey: "togetherJoined") } }
    private var justJoined: Bool { joinedAt.map { Date().timeIntervalSince($0) < 600 } ?? false }
    private static let zoneName = "Together", type = "SharedClip"
    private nonisolated static var off: Bool { Store.isDemo || Store.isUITesting }

    /// What is known of a record in the shared place.
    private struct Known: Codable { var by: String; var part: String; var shared: SharedClip }
    private struct Kept: Codable { var role: String; var known: [String: Known]; var token: Data? }
    private var known: [String: Known] = [:]
    private var token: CKServerChangeToken?

    private init() {
        role = Self.off ? .none : Role(rawValue: UserDefaults.standard.string(forKey: "togetherRole") ?? "") ?? .none
        shareURL = Self.off ? nil : UserDefaults.standard.string(forKey: "togetherURL").flatMap(URL.init(string:))
        guard !Self.off else { return }
        leaving = role != .none && defaults.bool(forKey: "togetherLeaving")
        if role != .none, let d = try? Data(contentsOf: Self.file), let k = try? JSONDecoder.app.decode(Kept.self, from: d), k.role == role.rawValue {
            known = k.known
            token = k.token.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
            tellGuests()
        }
        net.pathUpdateHandler = { path in
            let good = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            Task { @MainActor in
                let link = TogetherLink.shared, came = good && !link.onWiFi
                link.onWiFi = good
                if came, link.waitsForWiFi { link.sync() }
            }
        }
        net.start(queue: DispatchQueue(label: "com.schabbauer.AMSFormCheck.net"))
    }

    private static var folder: URL { StoreFiles.localRoot().appendingPathComponent("Together") }
    private static var file: URL { folder.appendingPathComponent("known.json") }
    private func keep() {
        let k = Kept(role: role.rawValue, known: known, token: token.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) })
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder.app.encode(k) { try? d.write(to: Self.file, options: .atomic) }
    }
    private func tellGuests() {
        let new = known.values.filter { $0.by != role.rawValue }.map(\.shared).sorted { $0.id < $1.id }
        if new != guests { guests = new; store?.guests = new }
    }
    func attach(_ store: Store) {
        guard self.store == nil else { return }
        self.store = store
        guard !Self.off else { return }
        // Another Apple account on this device: the link belonged to the one before.
        if store.accountChanged { forget() }
        store.guests = guests
    }

    /// The other person's name, as it stands in this app's list.
    var otherName: String {
        // Whose clips came, not a guess from the order of the names.
        let count = Dictionary(grouping: store?.guests ?? [], by: \.clip.personID).mapValues(\.count)
        guard let most = count.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { return "the other person" }
        return store?.all.person(most)?.name ?? "the other person"
    }

    // MARK: Running

    private var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: Self.zoneName, ownerName: role == .member ? (defaults.string(forKey: "togetherOwner") ?? CKCurrentUserDefaultName) : CKCurrentUserDefaultName) }
    private var db: CKDatabase { role == .member ? container.sharedCloudDatabase : container.privateCloudDatabase }

    func cameToFront() {
        guard !Self.off else { return }
        sync()
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); if !Task.isCancelled, self?.role != Role.none { self?.sync() } }
        }
    }
    func wentToBack() { loop?.cancel(); loop = nil }

    /// Down first, then up. One at a time; asked again meanwhile, it runs once more afterwards.
    func sync() {
        // Before the list was read, what his clips borrow from the shared ones could not be kept.
        guard !Self.off, !halted, !filming, store?.hasReadSharedFile == true else { return }
        if busy { again = true; return }
        busy = true
        let hold = BackgroundHold("Share clips")
        runner = Task {
            defer { busy = false; hold.end(); if again { again = false; sync() } }
            do {
                if role == .none { try await findOut() }
                guard role != .none else { return }
                if leaving { await end(); return }
                try await pull()
                try await push()
                lastSynced = Date()
                problem = ""
            } catch {
                // Broken off by this app itself: nothing is wrong.
                if !Task.isCancelled { heard(error) }
            }
        }
    }
    /// Ends a sync that is running and keeps new ones away until `body` is done.
    private func alone(_ body: () async -> Void) async {
        guard !halted else { return }
        halted = true
        runner?.cancel()
        await runner?.value
        again = false
        await body()
        halted = false
        if role != .none, !leaving { sync() }
    }
    /// The button: clips that failed are tried at once, not after their pause.
    func syncNow() { tryAgain = [:]; sync(); Task { await lookWhoIsThere() } }

    func lookWhoIsThere() async {
        guard !Self.off, role == .owner else { return }
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        guard let share = try? await container.privateCloudDatabase.record(for: id) as? CKShare, role == .owner else { return }
        let them = share.participants.filter { $0.role != .owner }
        other = them.contains { $0.acceptanceStatus == .accepted } ? .joined : them.contains { $0.acceptanceStatus == .pending } ? .invited : .left
    }

    /// The link was made on another device of his: this one finds it by itself.
    private func findOut() async throws {
        guard (try? await container.accountStatus()) == .available else { return }
        let own = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: own)
        if let share = try? await container.privateCloudDatabase.record(for: shareID) as? CKShare {
            become(.owner, url: share.url)
        } else if let zone = try? await container.sharedCloudDatabase.allRecordZones().first(where: { $0.zoneID.zoneName == Self.zoneName }) {
            defaults.set(zone.zoneID.ownerName, forKey: "togetherOwner")
            become(.member, url: nil)
        }
    }
    private func become(_ new: Role, url: URL?) {
        role = new; shareURL = url; notice = ""
        known = [:]; token = nil
        defaults.set(new.rawValue, forKey: "togetherRole")
        defaults.set(url?.absoluteString, forKey: "togetherURL")
        keep(); tellGuests()
    }
    private func forget() {
        role = .none; shareURL = nil; known = [:]; token = nil; waiting = 0; waitsForWiFi = false; lastSynced = nil
        for k in ["togetherRole", "togetherURL", "togetherOwner", "togetherJoined", "togetherMade"] { defaults.removeObject(forKey: k) }
        photosClosed = false; elsewhere = 0; tryAgain = [:]; leaving = false; other = .unknown
        try? FileManager.default.removeItem(at: Self.folder)
        try? FileManager.default.removeItem(at: Self.videoFile("").deletingLastPathComponent())
        Library.shared.forgetPictures()
        guests = []; store?.guests = []
    }

    private func heard(_ whole: Error) {
        let error = Self.root(whole)
        if let e = error as? CKError {
            switch e.code {
            case .changeTokenExpired: token = nil; known = [:]; again = true; return
            case .zoneNotFound, .userDeletedZone:
                guard role != .none else { break }
                // Just joined: iCloud can need a moment until the shared place shows here.
                if justJoined { problem = ""; return }
                forget(); notice = "Sharing was stopped. The clips from the other iPhone are gone from this device; yours are all here."
                return
            default: break
            }
        }
        problem = Self.words(error)
    }

    // MARK: Down

    private static let small = ["by", "part", "info", "still"]
    private func pull() async throws {
        var more = true
        while more {
            let r = try await db.recordZoneChanges(inZoneWith: zoneID, since: token, desiredKeys: Self.small)
            for (id, result) in r.modificationResultsByID {
                guard case .success(let mod) = result, mod.record.recordType == Self.type else { continue }
                take(mod.record, id.recordName)
            }
            for gone in r.deletions { known[gone.recordID.recordName] = nil; Self.drop(gone.recordID.recordName) }
            token = r.changeToken
            more = r.moreComing
        }
        keep(); tellGuests()
    }
    private func take(_ record: CKRecord, _ name: String) {
        guard let raw = record["info"] as? Data, var shared = try? JSONDecoder.app.decode(SharedClip.self, from: raw).cleaned, shared.clip.id == name, let by = record["by"] as? String else { return }
        // Whatever the other side wrote: here it is a clip to look at, and nothing else.
        shared.clip.cloudID = Clip.guestMark + name
        shared.clip.sample = ""
        let part = record["part"] as? String ?? ""
        if known[name]?.part != part { Self.drop(name) }
        known[name] = Known(by: by, part: part, shared: shared)
        if by != role.rawValue, let still = (record["still"] as? CKAsset)?.fileURL { Self.put(still, Self.stillFile(name)) }
    }

    // MARK: Up

    private func push() async throws {
        // Before the list was really read, this device may hold an old one.
        guard let store, store.hasReadSharedFile, !store.needsUpdate else { return }
        let data = store.data, me = role.rawValue
        let sent = known.filter { $0.value.by == me }.map(\.key)
        let back = Together.toTakeBack(sent: sent, in: data)
        if !back.isEmpty {
            let r = try await db.modifyRecords(saving: [], deleting: back.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }, atomically: false)
            for (id, one) in r.deleteResults { if case .success = one { known[id.recordName] = nil } }
            keep()
        }
        let all = store.all
        let todo = Together.toShare(in: data).filter { clip in
            guard let k = known[clip.id] else { return true }
            return k.by == me && (Together.packed(clip, in: all).changedAt > k.shared.changedAt)
        }
        waiting = todo.count
        waitsForWiFi = false; photosClosed = false; elsewhere = 0
        var firstProblem: Error?
        for clip in todo {
            guard role.rawValue == me else { return }
            try Task.checkCancellation()
            if let t = tryAgain[clip.id], t > Date() { continue }
            let shared = Together.packed(clip, in: all), part = Together.partName(of: clip)
            do {
                if let k = known[clip.id], k.part == part {
                    // The video is there already: only the lines, the star, the words.
                    try await save(shared, part: part, video: nil, still: nil)
                } else {
                    guard onWiFi else { waitsForWiFi = true; continue }
                    guard let video = try await copy(of: clip) else {
                        // Not on this device: another one of his sends it.
                        if !photosClosed { elsewhere += 1; waiting -= 1 }
                        continue
                    }
                    defer { try? FileManager.default.removeItem(at: video) }
                    let still = await stillCopy(video, at: shared.clip.moment ?? 0)
                    defer { if let still { try? FileManager.default.removeItem(at: still) } }
                    try await save(shared, part: part, video: video, still: still)
                }
                waiting -= 1
            } catch let e as CKError where [.networkUnavailable, .networkFailure, .notAuthenticated, .quotaExceeded, .zoneNotFound, .userDeletedZone, .requestRateLimited, .serviceUnavailable, .permissionFailure].contains(e.code) {
                throw e         // the next one would fail as well
            } catch {
                try Task.checkCancellation()
                tryAgain[clip.id] = Date().addingTimeInterval(600)
                if firstProblem == nil { firstProblem = error }
            }
        }
        if let firstProblem { throw firstProblem }
    }

    private func save(_ shared: SharedClip, part: String, video: URL?, still: URL?) async throws {
        let id = CKRecord.ID(recordName: shared.id, zoneID: zoneID)
        let record = CKRecord(recordType: Self.type, recordID: id)
        record["by"] = role.rawValue
        record["part"] = part
        record["info"] = try JSONEncoder.app.encode(shared)
        if let video { record["video"] = CKAsset(fileURL: video) }
        if let still { record["still"] = CKAsset(fileURL: still) }
        // Only the named fields are written, so a change of words leaves the video where it is.
        let r = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
        _ = try r.saveResults[id]?.get()
        known[shared.id] = Known(by: role.rawValue, part: part, shared: shared)
        keep()
    }

    /// A smaller copy of the part that is sent. Nil when the video is not on this device or cannot be read here.
    private func copy(of clip: Clip) async throws -> URL? {
        let asset: AVAsset
        switch await Library.shared.video(for: clip) {
        case .asset(let a): asset = a
        case .missing: return nil
        case .noAccess: photosClosed = true; return nil
        case .failed(let why): throw Library.LibraryError.failed(why)
        }
        let p = Together.part(of: clip)
        // Only the picture travels: a video from Photos can hold talk, or the place where it was filmed.
        let part = AVMutableComposition()
        guard let track = try await asset.loadTracks(withMediaType: .video).first, let into = part.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let whole = try await track.load(.timeRange)
        let range = CMTimeRange(start: CMTime(seconds: p.start, preferredTimescale: 600), end: CMTime(seconds: p.end, preferredTimescale: 600)).intersection(whole)
        guard range.duration.seconds > 0.1 else { throw Library.LibraryError.failed("A clip could not be made ready for sharing.") }
        try into.insertTimeRange(range, of: track, at: .zero)
        into.preferredTransform = try await track.load(.preferredTransform)
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("Share \(UUID().uuidString.prefix(8)).mov")
        for preset in [AVAssetExportPresetHEVC1920x1080, AVAssetExportPresetPassthrough] {
            guard let export = AVAssetExportSession(asset: part, presetName: preset) else { continue }
            export.metadataItemFilter = .forSharing()
            do { try await export.export(to: to, as: .mov); return to } catch { try? FileManager.default.removeItem(at: to); try Task.checkCancellation() }
        }
        throw Library.LibraryError.failed("A clip could not be made ready for sharing.")
    }
    private func stillCopy(_ video: URL, at t: Double) async -> URL? {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 640, height: 640)
        guard let image = try? await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image else { return nil }
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("Share \(UUID().uuidString.prefix(8)).jpg")
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(d) ? to : nil
    }

    // MARK: The other person's videos on this device

    private nonisolated static func stillFile(_ name: String) -> URL { StoreFiles.localRoot().appendingPathComponent("Together/\(StoreFiles.sha256(Data(name.utf8)).prefix(24)).jpg") }
    private nonisolated static func videoFile(_ name: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Together/\(StoreFiles.sha256(Data(name.utf8)).prefix(24)).mov")
    }
    private static func put(_ from: URL, _ to: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: to)
        try? fm.copyItem(at: from, to: to)
    }
    private static func drop(_ name: String) { for f in [stillFile(name), videoFile(name)] { try? FileManager.default.removeItem(at: f) } }

    func still(_ name: String) -> PlatformImage? { PlatformImage(contentsOfFile: Self.stillFile(name).path) }

    /// Fetched when he opens the clip, then kept on this device until iOS needs the room.
    func video(_ name: String, progress: (@MainActor (Double) -> Void)?) async -> Library.Found {
        let file = Self.videoFile(name)
        if FileManager.default.fileExists(atPath: file.path) { return .asset(AVURLAsset(url: file)) }
        guard !Self.off, role != .none else { return .failed("This clip is no longer shared.") }
        do {
            let id = CKRecord.ID(recordName: name, zoneID: zoneID)
            let record: CKRecord = try await withCheckedThrowingContinuation { c in
                let op = CKFetchRecordsOperation(recordIDs: [id])
                op.desiredKeys = ["video"]
                op.qualityOfService = .userInitiated
                if let progress { op.perRecordProgressBlock = { _, p in Task { @MainActor in progress(p) } } }
                let once = Once<Result<CKRecord, Error>>()
                op.perRecordResultBlock = { _, r in once.give(r) }
                op.fetchRecordsResultBlock = { r in
                    if case .failure(let e) = r { once.give(.failure(e)) } else { once.give(.failure(CKError(.unknownItem))) }
                }
                db.add(op)
                Task { c.resume(with: await withCheckedContinuation { once.wait($0) }) }
            }
            // Ended or taken back while it was on its way.
            guard role != .none, !leaving, known[name] != nil else { return .failed("This clip is no longer shared.") }
            guard let from = (record["video"] as? CKAsset)?.fileURL else { return .failed("The video of this clip has not arrived in iCloud yet.") }
            Self.put(from, file)
            guard FileManager.default.fileExists(atPath: file.path) else { return .failed("There is not enough free storage. Free some, then try again.") }
            return .asset(AVURLAsset(url: file))
        } catch { return .failed(Self.words(error)) }
    }

    // MARK: Inviting, joining, stopping

    func invite(_ email: String) async {
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Self.off, role == .none, !halted else { return }
        guard mail.contains("@") else { notice = "Write the Apple email of the other person first."; return }
        notice = ""; problem = ""
        await alone { await makeInvitation(mail) }
    }
    private func makeInvitation(_ mail: String) async {
        // Meanwhile the link may have been found, made on another of his devices.
        guard role == .none else { return }
        busy = true
        defer { busy = false }
        do {
            let zone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
            let own = container.privateCloudDatabase
            let who = try await container.shareParticipant(forEmailAddress: mail)
            who.permission = .readWrite
            for one in try await own.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: []).saveResults.values { _ = try one.get() }
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
            let share = (try? await own.record(for: shareID)) as? CKShare ?? CKShare(recordZoneID: zone)
            share[CKShare.SystemFieldKey.title] = "Form Check clips"
            share.publicPermission = .none
            share.addParticipant(who)
            let r = try await own.modifyRecords(saving: [share], deleting: [])
            // Only now is it really shared.
            guard let saved = try r.saveResults[share.recordID]?.get() as? CKShare, let url = saved.url else { throw CKError(.internalError) }
            become(.owner, url: url)
        } catch { notice = Self.words(error, inviting: true) }
    }

    /// The invitation was opened on this device.
    func accept(_ invitation: CKShare.Metadata) async {
        guard !Self.off, invitation.share.recordID.zoneID.zoneName == Self.zoneName else { return }
        // His own invitation, opened on one of his own devices.
        if invitation.participantRole == .owner { sync(); return }
        notice = ""; problem = ""
        await alone { await join(invitation) }
    }
    private func join(_ invitation: CKShare.Metadata) async {
        let owner = invitation.share.recordID.zoneID.ownerName
        if leaving {
            await end()
            if role != .none { notice += " Open the invitation again afterwards."; return }
        }
        // Two links at once would send the clips to where the other one no longer looks.
        if role == .owner || (role == .member && defaults.string(forKey: "togetherOwner") != owner) {
            notice = "This device already shares clips. Press Stop sharing first, then open the invitation again."
            return
        }
        guard role == .none else { return }
        do {
            _ = try await container.accept(invitation)
            defaults.set(owner, forKey: "togetherOwner")
            joinedAt = Date()
            defaults.set(invitation.share.creationDate, forKey: "togetherMade")
            become(.member, url: nil)
        } catch { notice = Self.words(error, later: false) }
    }

    /// The owner ends it for both and empties the shared place; the other one leaves it.
    func stop() async {
        guard !Self.off, role != .none, !halted else { return }
        stopping = true; leaving = true; notice = ""; problem = ""
        await alone { await end() }
        stopping = false
    }
    private func currentShare() async throws -> CKShare? {
        do { return try await db.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)) as? CKShare }
        catch let e as CKError where e.code == .unknownItem { return nil }
    }
    private func end() async {
        busy = true
        defer { busy = false }
        do {
            // A Stop from long ago must not end a sharing that was made anew since, on another device.
            let share = try await currentShare()
            if role == .owner, let now = share?.url, let then = shareURL, now != then { leaving = false; become(.owner, url: now); return }
            if role == .member, let now = share?.creationDate, let then = defaults.object(forKey: "togetherMade") as? Date, abs(now.timeIntervalSince(then)) > 1 {
                leaving = false; defaults.set(now, forKey: "togetherMade"); become(.member, url: nil); return
            }
            if role == .member {
                // The place belongs to the other one: what was put there is taken out before leaving it.
                // Another device of the same person may still be sending: looked at again until nothing is left.
                for _ in 0..<5 {
                try await pull()
                let mine = known.filter { $0.value.by == role.rawValue }.map { CKRecord.ID(recordName: $0.key, zoneID: zoneID) }
                if mine.isEmpty { break }
                for from in stride(from: 0, to: mine.count, by: 200) {
                    let r = try await db.modifyRecords(saving: [], deleting: Array(mine[from..<min(from + 200, mine.count)]), atomically: false)
                    for one in r.deleteResults.values {
                        do { try one.get() } catch let e as CKError where e.code == .unknownItem {}
                    }
                }
                }
            }
            for one in try await db.modifyRecordZones(saving: [], deleting: [zoneID]).deleteResults.values { try one.get() }
            forget(); problem = ""; notice = ""
        } catch {
            let code = (Self.root(error) as? CKError)?.code
            if code == .changeTokenExpired { token = nil; known = [:] }
            // Gone already. Right after joining it may only not show here yet: then it is tried again.
            if code == .zoneNotFound || code == .userDeletedZone, !(role == .member && justJoined) { forget(); problem = ""; notice = ""; return }
            notice = "Sharing is not ended yet. Nothing more is sent, and Form Check keeps trying while it is open."
        }
    }

    /// The real reason inside "some of it failed".
    private static func root(_ error: Error) -> Error {
        guard let e = error as? CKError, e.code == .partialFailure else { return error }
        return e.partialErrorsByItemID?.values.first { ($0 as? CKError)?.code != .batchRequestFailed } ?? error
    }
    static func words(_ whole: Error, inviting: Bool = false, later: Bool = true) -> String {
        let error = root(whole)
        if case .failed(let why)? = error as? Library.LibraryError { return why }
        if let e = error as? CKError {
            switch e.code {
            case .notAuthenticated: return "Sign in to iCloud on this \(Device.word) first."
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy: return "iCloud cannot be reached just now. " + (later && !inviting ? "It goes on by itself later." : "Try once more later.")
            case .quotaExceeded: return "The iCloud storage of the one who shares is full."
            case .unknownItem where inviting: return "Apple knows nobody with this email. Use the one they sign in to their iPhone with."
            case .invalidArguments, .serverRejectedRequest: return "Apple does not allow sharing for Form Check yet: \(e.localizedDescription)"
            default: break
            }
        }
        return (inviting ? "The invitation could not be made. " : "Sharing did not work just now. ") + error.localizedDescription
    }
}

private extension CKContainer {
    func shareParticipant(forEmailAddress mail: String) async throws -> CKShare.Participant {
        try await withCheckedThrowingContinuation { c in
            let op = CKFetchShareParticipantsOperation(userIdentityLookupInfos: [CKUserIdentity.LookupInfo(emailAddress: mail)])
            let found = Box<CKShare.Participant>()
            op.perShareParticipantResultBlock = { _, r in if case .success(let p) = r { found.value = p } }
            op.fetchShareParticipantsResultBlock = { r in
                if case .failure(let e) = r { c.resume(throwing: e) } else if let p = found.value { c.resume(returning: p) } else { c.resume(throwing: CKError(.unknownItem)) }
            }
            add(op)
        }
    }
}

// MARK: The invitation comes in through the system

extension Notification.Name { static let togetherInvitation = Notification.Name("togetherInvitation") }

/// An invitation can open the app before any screen is there: it waits here until one is.
@MainActor enum Invitations {
    static var waiting: CKShare.Metadata?
    static func came(_ m: CKShare.Metadata) { waiting = m; NotificationCenter.default.post(name: .togetherInvitation, object: nil) }
    static func take() -> CKShare.Metadata? { defer { waiting = nil }; return waiting }
}

#if os(iOS)
final class LinkAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = LinkSceneDelegate.self
        return c
    }
}
final class LinkSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let m = options.cloudKitShareMetadata { Invitations.came(m) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { Invitations.came(metadata) }
}
#else
final class LinkAppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { Invitations.came(metadata) }
}
#endif

// MARK: Settings

/// Settings › See each other's clips.
struct TogetherScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @ObservedObject private var link = TogetherLink.shared
    @State private var email = ""
    @State private var asking = false

    /// Pictures show it as it looks once two people are linked.
    private var role: TogetherLink.Role { Store.isDemo && LaunchArg.value("-open") == "togetheron" ? .owner : link.role }

    var body: some View {
        let colour = Theme.together
        Page {
            if role == .none {
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        fact("person.2.fill", "You see each other's clips and can put them beside your own.")
                        fact("eye.fill", "Looking only: nobody can change the other's clips.")
                        fact("pencil.tip", "Your lines, words and notes on a clip go with it.")
                        fact("wifi", "Videos are sent on Wi-Fi, cut, made smaller, without sound.")
                        fact("icloud.fill", "They use the iCloud storage of the one who invites.")
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Their Apple email").font(.subheadline.weight(.semibold))
                        TextField("name@example.com", text: $email).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                            #if os(iOS)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never).textContentType(.emailAddress)
                            #endif
                            .accessibilityIdentifier("together-email")
                        Text("The one they sign in to their iPhone with.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button { Task { await link.invite(email) } } label: { Label(link.busy ? "Making the invitation …" : "Make the invitation", systemImage: "person.badge.plus") }
                    .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("together-invite")
            } else {
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        fact("person.2.fill", who)
                        fact("arrow.up.circle", sending)
                        if let t = link.lastSynced { fact("clock", "Last looked \(t.formatted(date: .omitted, time: .shortened)).") }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Who uses this \(Device.word)?").font(.subheadline.weight(.semibold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Theme.gap)], spacing: Theme.gap) {
                            ForEach(store.all.livePersons) { p in
                                ChoiceButton(title: p.name, symbol: nil, chosen: nav.person(in: store.all)?.id == p.id, colour: Theme.people, id: "together-who-\(p.id)") { nav.personID = p.id }
                            }
                        }
                        Text("New clips here are theirs.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if role == .owner, link.other != .left, !link.leaving, let url = link.shareURL ?? (Store.isDemo ? URL(string: "https://example.com") : nil) {
                    ShareLink(item: url, message: Text("Open this on your iPhone, with Form Check installed, and we see each other's clips.")) {
                        Label("Send the invitation", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("together-send")
                }
                Button { link.syncNow() } label: { Label(link.busy ? "Syncing …" : "Sync now", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(TintButtonStyle(colour: colour)).accessibilityIdentifier("together-sync")
                Button { asking = true } label: { Label(link.stopping ? "Stopping …" : "Stop sharing", systemImage: "person.badge.minus") }
                    .disabled(link.stopping).buttonStyle(TintButtonStyle(colour: Theme.storage)).accessibilityIdentifier("together-stop")
                    .confirmationDialog("Stop sharing clips?", isPresented: $asking, titleVisibility: .visible) {
                        Button("Stop sharing", role: .destructive) { Task { await link.stop() } }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("The other person's clips go from your devices, and yours from theirs. Everybody keeps their own.") }
            }
            if !link.notice.isEmpty { NoticeCard(text: link.notice, alarm: true, id: "together-notice") }
            if !link.problem.isEmpty { NoticeCard(text: link.problem, alarm: true, id: "together-problem") }
        }
        .navigationTitle("See each other's clips").inlineTitle()
        .tint(colour)
        .task { await link.lookWhoIsThere() }
        .screenID("together-screen")
    }
    private var who: String {
        if role == .owner, store.guests.isEmpty || link.other == .left {
            if link.other == .left { return "The other person has left. To share again, stop sharing and make a new invitation." }
            if link.other == .invited { return "The invitation is not opened yet." }
        }
        return "Shared with \(link.otherName). \(Words.clips(store.guests.count)) from them."
    }
    private var sending: String {
        if link.leaving { return "Nothing more is sent." }
        if link.waitsForWiFi { return "\(Words.clips(link.waiting)) of yours \(link.waiting == 1 ? "waits" : "wait") for Wi-Fi." }
        if link.photosClosed { return "\(Words.clips(link.waiting)) of yours cannot be sent: Form Check may not look into Photos." }
        if link.waiting > 0 { return "\(Words.clips(link.waiting)) of yours still to send." }
        return link.elsewhere > 0 ? "\(Words.clips(link.elsewhere)) of yours \(link.elsewhere == 1 ? "has its video" : "have their videos") not on this device." : "Yours of the last 3 months, and starred ones, are there."
    }
    private func fact(_ symbol: String, _ words: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.together).frame(width: 28)
            Text(words).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
