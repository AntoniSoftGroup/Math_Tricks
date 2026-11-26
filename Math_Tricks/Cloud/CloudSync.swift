import Foundation
import Combine
@preconcurrency import FirebaseFirestore
import UIKit
import Network
import FirebaseCore
import AuthenticationServices
import GoogleSignIn
@preconcurrency import FirebaseAuth

@MainActor
final class CloudSync {
    static let shared = CloudSync()
    static let changed = Notification.Name("CloudSyncChanged")
    enum Action { case automatic, save, restore, reset }
    struct Conflict {
        let id = UUID()
        let local: CloudProgress
        let remote: CloudProgress
        let revision: Int64
        let localRevision: Int64
        let customGeneration: Int64
        let action: Action
        let walletConflict: Bool
        let customConflict: Bool
        var localCustom: Bool? = nil

        var choosingCustom: Bool { customConflict && localCustom == nil }
    }
    private struct ConflictSelection {
        let conflict: Conflict
        let localWallet: Bool?
        let localCustom: Bool?
    }
    private(set) var busy = false
    private(set) var blocksInteraction = false
    private(set) var fileOperationActive = false
    private(set) var status = CloudText.text("signedOut")
    private(set) var progressError: CloudError?
    private(set) var conflict: Conflict?
    private var offeredConflictID: UUID?
    private(set) var capacityFraction: Double = 0
    private let profiles = CloudProfiles()
    private let identity = CloudIdentity()
    private var database: CloudFirestore?
    private var authObservation: AuthStateDidChangeListenerHandle?
    private var timer: Task<Void,Never>?
    private weak var host: UIViewController?
    private var safeScreen = false
    private var manualScreen = false
    private var lastRevision: Int64 = -1
    private var lastSync = Date.distantPast
    private let automaticSyncInterval: TimeInterval = 30
    private var automaticRetryAfter: TimeInterval = 0
    private var lastAttemptUID: String?
    private var lastCustomGeneration: Int64 = -1
    private var remoteDirty = false
    private var remoteRevision: Int64 = 0
    private var observedRemoteRevision: Int64 = 0
    private var listener: ListenerRegistration?
    private var listeningUID: String?
    private var customDebounce: Task<Void,Never>?
    private var observations = Set<AnyCancellable>()
    private let networkMonitor = NWPathMonitor()
    private init() {
        networkMonitor.start(queue: DispatchQueue(label: "CloudSync.network"))
        NotificationCenter.default.publisher(for:TrainingStore.changed).sink { [weak self] _ in
            guard let self else { return }
            self.customDebounce?.cancel()
            self.customDebounce = Task { [weak self] in
                do { try await Task.sleep(nanoseconds:2_000_000_000) } catch { return }
                self?.synchronize(.automatic)
            }
        }.store(in:&observations)
        NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification).sink { [weak self] _ in self?.stopListening() }.store(in:&observations)
    }
    private func stopListening() { listener?.remove(); listener = nil; listeningUID = nil }
    private func watchRemote() {
        guard UIApplication.shared.applicationState == .active, let uid = user?.uid, let database else { stopListening(); return }
        guard listeningUID != uid else { return }; stopListening(); listeningUID = uid; remoteRevision = 0; observedRemoteRevision = 0; remoteDirty = true
        listener = database.watch(uid:uid) { [weak self] revision in
            guard let self, self.user?.uid == uid else { return }
            self.observedRemoteRevision = max(self.observedRemoteRevision,revision)
            guard revision > self.remoteRevision else { return }
            self.remoteDirty = true; self.synchronize(.automatic)
        }
    }
    private var task: Task<Void,Never>?
    private let data = AppDataStore.shared
    var user: User? {
        guard AppStoreRegion.allowsServices, FirebaseApp.app() != nil else { return nil }
        return Auth.auth().currentUser
    }
    var accountName: String { user?.displayName ?? user?.email ?? CloudText.text("account") }
    var hasGoogle: Bool { user?.providerData.contains { $0.providerID == "google.com" } == true }
    var hasApple: Bool { user?.providerData.contains { $0.providerID == "apple.com" } == true }
    private func hasModal(_ controller: UIViewController) -> Bool {
        controller.presentedViewController != nil || controller.children.contains(where:hasModal)
    }
    private var safe: Bool {
        !fileOperationActive && safeScreen && UIApplication.shared.applicationState == .active && host?.viewIfLoaded?.window != nil
            && host.map({ !hasModal($0) }) == true && !AppAdvertising.shared.isGatheringConsent
    }
    var canPresentConflict: Bool { !busy && safe && conflict != nil }
    var hasUnofferedConflict: Bool {
        guard let conflict else { return false }
        return conflict.id != offeredConflictID && !isConflictWarningSuppressed(choosingCustom: conflict.choosingCustom)
    }
    private func conflictWarningKey(choosingCustom: Bool) -> String {
        choosingCustom ? "cloud.hideCustomConflict" : "cloud.hideWalletConflict"
    }
    func isConflictWarningSuppressed(choosingCustom: Bool) -> Bool {
        UserDefaults.standard.bool(forKey: conflictWarningKey(choosingCustom: choosingCustom))
    }
    func suppressConflictWarning(choosingCustom: Bool) {
        UserDefaults.standard.set(true, forKey: conflictWarningKey(choosingCustom: choosingCustom))
    }
    func markConflictOffered() { offeredConflictID = conflict?.id }
    enum AutomaticSyncPauseReason: String { case progressReset, fileRestore, previous }

    var automaticSyncPauseReason: AutomaticSyncPauseReason? {
        guard let uid = user?.uid else { return nil }
        return pauseReason(for: uid)
    }
    private func pauseReason(for uid: String) -> AutomaticSyncPauseReason? {
        let defaults = UserDefaults.standard
        let key = pauseKey(uid)
        if let value = defaults.string(forKey: key), let reason = AutomaticSyncPauseReason(rawValue: value) {
            return reason
        }
        return defaults.bool(forKey: key) ? .previous : nil
    }
    private func pauseKey(_ uid: String) -> String { "cloud.localResetOnly." + uid }
    private func notify() { NotificationCenter.default.post(name:Self.changed,object:self) }
    private func setBusy(_ value: Bool, blocking: Bool = true) {
        busy = value; blocksInteraction = value && blocking; notify()
    }
    func beginFileOperation() -> Bool {
        guard !busy, !fileOperationActive else { return false }
        fileOperationActive = true; notify(); return true
    }
    func endFileOperation() {
        fileOperationActive = false; notify()
    }
    private func validateSession(_ uid: String) throws { guard user?.uid == uid else { throw CloudError.accountChanged } }
    private func isConnectionFailure(_ error: Error) -> Bool {
        var underlying: NSError? = error as NSError
        while let current = underlying {
            if current.domain == AuthErrorDomain && current.code == AuthErrorCode.networkError.rawValue {
                return true
            }
            if current.domain == NSURLErrorDomain,
               [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost,
                NSURLErrorDNSLookupFailed, NSURLErrorCannotConnectToHost, NSURLErrorTimedOut].contains(current.code) {
                return true
            }
            if current.domain == FirestoreErrorDomain, current.code == FirestoreErrorCode.unavailable.rawValue,
               networkMonitor.currentPath.status == .unsatisfied
                || current.localizedDescription == "Failed to get document because the client is offline." {
                return true
            }
            underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private func identityError(_ error: Error, previous: String) -> String {
        let e = error as NSError
        if (e.domain == ASAuthorizationError.errorDomain && e.code == ASAuthorizationError.canceled.rawValue)
            || (e.domain == kGIDSignInErrorDomain && e.code == GIDSignInError.canceled.rawValue) { return previous }
        if e.domain == AuthErrorDomain && [AuthErrorCode.credentialAlreadyInUse.rawValue,AuthErrorCode.accountExistsWithDifferentCredential.rawValue].contains(e.code) {
            progressError = .linkedElsewhere
            return CloudError.linkedElsewhere.localizedDescription
        }
        NSLog("Cloud authentication: %@",e.localizedDescription)
        let problem = error as? CloudError ?? .signIn
        if !isConnectionFailure(error) { progressError = problem }
        return problem.localizedDescription
    }
    private func recordCapacity(_ value: Double, uid: String) {
        capacityFraction = value
        if value <= 1 { UserDefaults.standard.removeObject(forKey:"cloud.capacityExceededWarning." + uid) }
    }
    func offerCapacityWarning(from presenter: UIViewController, export: @escaping () -> Void) {
        let suppressionKey = "cloud.hideCapacityWarning"
        guard !busy, safe, capacityFraction > 1, let uid = user?.uid,
              !UserDefaults.standard.bool(forKey: suppressionKey),
              !UserDefaults.standard.bool(forKey:"cloud.capacityExceededWarning." + uid), presenter.presentedViewController == nil else { return }
        UserDefaults.standard.set(true,forKey:"cloud.capacityExceededWarning." + uid)
        presenter.present(AppDialogViewController(title:CloudText.text("capacityTitle"),message:CloudText.text("capacityWarning"),actions:[
            .init(title: CloudText.text("later"), handler: {}, isSecondary: true),
            .init(title: CloudText.text("dontShowAgain"), handler: {
                UserDefaults.standard.set(true, forKey: suppressionKey)
            }, isSecondary: true),
            .init(title: CloudText.text("exportFile"), handler: export)
        ],data:data),animated:false)
    }
    func activate(from host: UIViewController, safeScreen: Bool, manualScreen: Bool) {
        guard AppStoreRegion.allowsServices else { return }
        let becameSafe = !self.safeScreen && safeScreen
        self.host = host; self.safeScreen = safeScreen
        self.manualScreen = manualScreen
        guard FirebaseApp.app() != nil else {
            if progressError != .unavailable {
                progressError = .unavailable
                status = CloudText.text("unavailable")
                notify()
            }
            return
        }
        if database == nil {
            database = CloudFirestore()
            authObservation = Auth.auth().addStateDidChangeListener { [weak self] _,_ in
                Task { @MainActor in
                    guard let self, !self.busy else { return }
                    self.conflict = nil; self.progressError = nil; self.capacityFraction = 0
                    self.lastRevision = -1; self.lastSync = .distantPast
                    self.status = self.user == nil ? CloudText.text("signedOut") : CloudText.text("pending")
                    self.watchRemote(); self.notify(); self.synchronize(.automatic)
                }
            }
            timer = Task { [weak self] in
                guard let interval = self?.automaticSyncInterval else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) } catch { return }
                    guard let self else { return }
                    if canPresentConflict && hasUnofferedConflict { notify() }
                    synchronize(.automatic)
                }
            }
            #if DEBUG
            Task.detached(priority:.utility) {
                do { try CloudProgress.checkPolicy() } catch { assertionFailure("Invalid cloud serialization: \(error)") }
            }
            #endif
        }
        watchRemote(); synchronize(.automatic)
        if becameSafe && conflict != nil { notify() }
    }
    func localProgressReplaced(_ reason: AutomaticSyncPauseReason) {
        guard let uid = user?.uid else { return }
        UserDefaults.standard.set(reason.rawValue, forKey: pauseKey(uid))
        conflict = nil; progressError = nil; status = CloudText.text("paused"); notify()
    }
    func signIn(_ provider: CloudIdentity.Provider, from presenter: UIViewController, link: Bool = false) {
        guard AppStoreRegion.allowsServices, !busy, !fileOperationActive, FirebaseApp.app() != nil else { return }
        let previous = status
        setBusy(true); status = CloudText.text("connecting")
        task = Task {
            do {
                let original = user?.uid
                let (credential,_) = try await identity.credential(provider,from:presenter)
                if link {
                    guard let current = user, current.uid == original else { throw CloudError.accountChanged }
                    _ = try await current.link(with:credential)
                } else { _ = try await Auth.auth().signIn(with:credential) }
                status = CloudText.text(link ? "linked" : "pending")
                conflict = nil; progressError = nil; capacityFraction = 0; lastSync = .distantPast; lastRevision = -1
            } catch {
                status = identityError(error,previous:previous)
            }
            setBusy(false)
            watchRemote(); performSync(.automatic, afterSignIn: true)
        }
    }
    func signOut() {
        guard AppStoreRegion.allowsServices, !busy, !fileOperationActive, FirebaseApp.app() != nil else { return }
        do { try identity.signOut(); stopListening(); conflict = nil; progressError = nil; capacityFraction = 0; status = CloudText.text("signedOut"); notify() }
        catch { status = error.localizedDescription; notify() }
    }
    private func currentArchive() async throws -> ProgressArchive {
        let bytes = try await data.exportProgressArchive()
        return try await Task.detached(priority:.utility) { try ProgressArchive.decode(bytes) }.value
    }
    private func selectProfile(_ uid: String) async throws {
        let owner = try await data.cloudOwner()
        guard owner != uid else { return }
        let previous = try await currentArchive()
        try await profiles.save(previous,uid:owner)
        try validateSession(uid)
        if var profile = try await profiles.load(uid) {
            if owner.isEmpty {
                profile.customTraining = try TrainingCloudContent.merge(previous.customTraining,profile.customTraining,base:nil,localReset:previous.state.statisticsResetAt ?? 0,remoteReset:profile.state.statisticsResetAt ?? 0)
            }
            guard safe, data.snapshot?.revision == previous.state.revision else { throw CloudError.changed }
            try await data.importProgressArchive(profile,expectedRevision:previous.state.revision,cloudOwner:uid)
        } else if owner.isEmpty {
            guard safe, data.snapshot?.revision == previous.state.revision else { throw CloudError.changed }
            try await data.setCloudOwner(uid)
        } else {
            // A different account starts with its own empty progress, never another user's wallet.
            var state = ProgressState(legacy:try LegacyPreferences(domain:[:]))
            state.coins = 0; state.settings = previous.state.settings
            let empty = ProgressArchive(state:state,tricks:TrickCatalog.shared.tricks.map { .init(id:$0.id,selected:true,unlocked:$0.initiallyUnlocked) },levels:[],sessions:[],multiplayer:[],historicalGraphs:[],customTraining:TrainingCloudContent())
            guard safe, data.snapshot?.revision == previous.state.revision else { throw CloudError.changed }
            try await data.importProgressArchive(empty,expectedRevision:previous.state.revision,cloudOwner:uid)
        }
    }
    func resolveConflict(keepLocal: Bool, choosingCustom: Bool) {
        guard !busy, safe, var conflict, conflict.choosingCustom == choosingCustom else { return }
        if choosingCustom {
            conflict.localCustom = keepLocal
            if conflict.walletConflict {
                self.conflict = conflict
                status = CloudText.text("conflict")
                notify()
                return
            }
        }
        let selection = ConflictSelection(conflict: conflict, localWallet: conflict.walletConflict ? keepLocal : nil,
                                          localCustom: conflict.localCustom)
        performSync(conflict.action, selection: selection)
    }

    func synchronize(_ action: Action = .save, completion: ((Result<Void,Error>) -> Void)? = nil) {
        performSync(action, completion: completion)
    }

    private func performSync(_ action: Action, selection: ConflictSelection? = nil, afterSignIn: Bool = false,
                             completion: ((Result<Void,Error>) -> Void)? = nil) {
        guard !busy, let uid = user?.uid, let database, safe else {
            completion?(.failure(CloudError.changed)); return
        }
        if action == .automatic && selection == nil {
            guard !manualScreen || afterSignIn else { return }
            guard conflict == nil else { return }
            if pauseReason(for: uid) != nil { status = CloudText.text("paused"); notify(); return }
            let customChanged = lastCustomGeneration != TrainingStore.shared.generation
            guard afterSignIn || lastAttemptUID != uid || ProcessInfo.processInfo.systemUptime >= automaticRetryAfter,
                  (remoteDirty || customChanged || Date().timeIntervalSince(lastSync) >= automaticSyncInterval),
                  remoteDirty || customChanged || lastRevision != data.snapshot?.revision || Date().timeIntervalSince(lastSync) >= 300 else { return }
        }
        conflict = nil
        setBusy(true,blocking:action != .automatic); status = CloudText.text("syncing"); notify()
        task = Task {
            let began = ProcessInfo.processInfo.systemUptime
            var result: Result<Void,Error> = .failure(CloudError.changed)
            defer {
                // Firestore may notify us about our own write before its revision is recorded.
                lastAttemptUID = uid
                automaticRetryAfter = ProcessInfo.processInfo.systemUptime + automaticSyncInterval
                NSLog("Cloud sync (%@): %.3f s",action == .automatic ? "automatic" : "manual",ProcessInfo.processInfo.systemUptime - began)
                completion?(result)
                setBusy(false)
            }
            do {
                try await TrainingStore.shared.flushPending(using:data)
                try await selectProfile(uid)
                let localCustomGeneration = TrainingStore.shared.generation
                let localArchive = try await currentArchive()
                let (local,capacity) = try await Task.detached(priority:.utility) {
                    let p = try CloudProgress(archive:localArchive)
                    do { return (p,try CloudPayload(p).fraction) }
                    catch CloudError.tooLarge { return (p,1.0) }
                }.value
                recordCapacity(capacity,uid:uid)
                var metadata = try await profiles.metadata(uid)
                let remote = try await database.read(uid:uid)
                try validateSession(uid)
                guard safe, data.snapshot?.revision == localArchive.state.revision, TrainingStore.shared.generation == localCustomGeneration else { throw CloudError.changed }
                if let choice = selection?.conflict {
                    guard choice.revision == remote.revision, choice.localRevision == localArchive.state.revision,
                          choice.customGeneration == localCustomGeneration else { throw CloudError.changed }
                }
                var target: CloudProgress
                var preferredCustom: TrainingCloudContent?
                if action == .restore {
                    guard let progress = remote.progress else {
                        throw metadata.base == nil ? CloudError.missing : CloudError.missingKnownBackup
                    }
                    target = progress
                    preferredCustom = progress.customTraining
                } else if action == .reset {
                    target = CloudProgress()
                    let now = Int64(Date().timeIntervalSince1970*1000)
                    target.stats["statisticsResetAt"] = max(now,max(local.stats["statisticsResetAt"] ?? 0,remote.progress?.stats["statisticsResetAt"] ?? 0) + 1)
                    for key in ["target","exitBehavior","alarmPromoShown"] { target.stats[key] = local.stats[key] }
                    target.stats["dayDate"] = now
                    target.customTraining = local.customTraining?.withoutStatistics(at:target.stats["statisticsResetAt"] ?? now)
                } else if let cloud = remote.progress {
                    let base = metadata.base
                    let firstSync = base == nil && local.isEmpty
                    let cloudWalletChanged = base.map { !cloud.sameWallet($0) } ?? true
                    let localCustom = local.customTraining ?? TrainingCloudContent()
                    let cloudCustom = cloud.customTraining ?? TrainingCloudContent()
                    let cloudCustomChanged = !cloudCustom.sameDefinitions(base?.customTraining)
                    if selection == nil && !firstSync {
                        let localWalletChanged = base.map { !local.sameWallet($0) } ?? true
                        let walletConflict = localWalletChanged && cloudWalletChanged && !local.sameWallet(cloud)
                        let customConflict = action == .automatic && cloudCustomChanged
                            && !localCustom.sameDefinitions(base?.customTraining) && !localCustom.sameDefinitions(cloudCustom)
                        if walletConflict || customConflict {
                            conflict = Conflict(local: local, remote: cloud, revision: remote.revision,
                                                localRevision: localArchive.state.revision, customGeneration: localCustomGeneration,
                                                action: action, walletConflict: walletConflict, customConflict: customConflict)
                            status = customConflict ? TrainingText.text("ct_sync_conflict_title") : CloudText.text("conflict")
                            return
                        }
                    }
                    if firstSync {
                        target = cloud
                    } else {
                        let localWallet = selection?.localWallet ?? !cloudWalletChanged
                        target = try await Task.detached(priority: .utility) {
                            try CloudProgress.merge(local, cloud, localWallet: localWallet, base: base)
                        }.value
                    }
                    if let keepLocal = selection?.localCustom {
                        preferredCustom = keepLocal ? localCustom : cloudCustom
                    } else if action == .save {
                        preferredCustom = local.customTraining
                    } else {
                        preferredCustom = cloudCustomChanged ? cloud.customTraining : local.customTraining
                    }
                } else {
                    guard metadata.base == nil else { throw CloudError.missingKnownBackup }
                    target = local
                }
                if action != .reset, let cloud = remote.progress {
                    let combined = try TrainingCloudContent.merge(local.customTraining,cloud.customTraining,base:metadata.base?.stats["statisticsResetAt"] == local.stats["statisticsResetAt"] ? metadata.base?.customTraining : nil,localReset:local.stats["statisticsResetAt"] ?? 0,remoteReset:cloud.stats["statisticsResetAt"] ?? 0)
                    target.customTraining = combined?.replacingDefinitions(with: preferredCustom)
                }
                let accepted: CloudRemote
                let prepared = target
                let (wireTarget,combinedCapacity) = try await Task.detached(priority:.utility) {
                    let payload = try CloudPayload(prepared)
                    return (payload.progress,payload.fraction)
                }.value
                recordCapacity(action == .restore || action == .reset ? combinedCapacity : max(capacity,combinedCapacity),uid:uid)
                guard safe, data.snapshot?.revision == localArchive.state.revision, TrainingStore.shared.generation == localCustomGeneration else { throw CloudError.changed }
                if wireTarget == remote.progress { accepted = remote }
                else { accepted = try await database.write(target,uid:uid,expectedRevision:remote.revision) }
                try validateSession(uid)
                metadata.base = accepted.progress; metadata.revision = accepted.revision
                guard safe, data.snapshot?.revision == localArchive.state.revision, TrainingStore.shared.generation == localCustomGeneration else { throw CloudError.changed }
                var synchronizedRevision = localArchive.state.revision
                if target != local || action == .restore || action == .reset {
                    if action == .automatic {
                        let applied = try await data.mergeCloudProgress(target,expectedRevision:localArchive.state.revision,cloudOwner:uid)
                        synchronizedRevision = applied.revision
                    } else {
                        let restoring = action == .restore || action == .reset
                        let applied = target
                        let result = try await Task.detached(priority:.utility) { try applied.archive(keeping:localArchive,restoring:restoring) }.value
                        guard safe, data.snapshot?.revision == localArchive.state.revision, TrainingStore.shared.generation == localCustomGeneration else { throw CloudError.changed }
                        try await data.importProgressArchive(result,expectedRevision:localArchive.state.revision,cloudOwner:uid)
                        synchronizedRevision = data.snapshot?.revision ?? localArchive.state.revision
                    }
                    try await DailyNotificationService.shared.schedule(data.snapshot)
                }
                // Advance the merge baseline only after the cloud result has been applied locally.
                try await profiles.saveMetadata(metadata,uid:uid)
                try await profiles.save(currentArchive(),uid:uid)
                UserDefaults.standard.removeObject(forKey:pauseKey(uid))
                progressError = nil
                lastRevision = synchronizedRevision; lastCustomGeneration = TrainingStore.shared.generation
                remoteRevision = accepted.revision; remoteDirty = observedRemoteRevision > accepted.revision; lastSync = Date(); status = CloudText.text("synced")
                result = .success(())
            } catch {
                result = .failure(error)
                let interrupted = action == .automatic && (error as? CloudError == .changed || error as? ProgressError == .staleSession)
                lastSync = interrupted ? .distantPast : Date()
                if error as? CloudError == .tooLarge { recordCapacity(.infinity,uid:uid) }
                if !interrupted && !isConnectionFailure(error) {
                    progressError = error as? CloudError ?? (error as? ProgressError == .staleSession ? .changed : .unavailable)
                }
                status = interrupted ? CloudText.text("pending") : error is CloudError || error is ProgressError ? error.localizedDescription : CloudText.text("unavailable")
                NSLog("Cloud sync: %@",error.localizedDescription)
            }
        }
    }
    func deleteAccount(from presenter: UIViewController) {
        guard !busy, !fileOperationActive, let current = user, let database else { return }
        let uid = current.uid, provider: CloudIdentity.Provider = hasApple ? .apple : .google
        let previous = status
        setBusy(true)
        task = Task {
            defer { setBusy(false) }
            do {
                let (credential,code) = try await identity.credential(provider,from:presenter)
                _ = try await current.reauthenticate(with:credential)
                try validateSession(uid)
                let remote = try await database.read(uid:uid)
                if remote.progress != nil {
                    var empty = CloudProgress(); empty.customTraining = TrainingCloudContent()
                    empty.stats["statisticsResetAt"] = Int64(Date().timeIntervalSince1970*1000)
                    _ = try await database.write(empty,uid:uid,expectedRevision:remote.revision)
                }
                if let code { try await Auth.auth().revokeToken(withAuthorizationCode:code) }
                try await current.delete()
                try await data.setCloudOwner("")
                try await profiles.forget(uid)
                conflict = nil; progressError = nil; status = CloudText.text("signedOut")
            } catch { status = identityError(error,previous:previous) }
        }
    }
}
