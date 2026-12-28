import Foundation

/// Keeps the local Continue Watching and Library stores in sync with the Stremio account's
/// cloud `libraryItem` collection.
///
/// Pushes replace whole cloud items, so they are only ever built on top of a known cloud
/// state: until a pull succeeds for the current account session (or while one is in flight),
/// local changes are queued and flushed by the pull's own merge. Pulls are single-flight;
/// pushes are serialized, dropped if the account session changed, and silently ignored on
/// failure (the next pull reconciles).
@MainActor
final class StremioLibrarySyncer {
    /// Minimum time between progress pushes for the same title while playing.
    static let progressPushInterval: TimeInterval = 30

    struct PendingLibraryChange: Equatable {
        var item: CatalogItem
        var isSaved: Bool
    }

    /// Last known cloud items by id, so pushes preserve fields this app doesn't edit.
    private(set) var remoteItems: [String: StremioLibraryItem] = [:]
    /// Whether a pull succeeded for the current account session.
    private(set) var hasPulled = false
    /// Progress waiting for a known cloud state, latest per title.
    private(set) var pendingProgress: [String: WatchProgress] = [:]
    /// Library saves/removals waiting for a known cloud state, latest per title.
    private(set) var pendingLibrary: [String: PendingLibraryChange] = [:]

    /// Called after a sync changed the local stores.
    var onStoresChanged: (@MainActor () -> Void)?

    /// Identifies the state queued work was created in; anything from an older epoch is dropped.
    private struct Epoch: Equatable {
        var generation: Int
        var session: Int
    }

    private let account: StremioAccountManager
    private let continueWatching: ContinueWatchingStore
    private let library: LibraryStore
    private let now: () -> Date
    private var syncTask: Task<Bool, Never>?
    private var pushTask: Task<Void, Never>?
    private var isFetching = false
    private var lastProgressPush: [String: Date] = [:]
    private var generation = 0
    private var session: Int

    init(
        account: StremioAccountManager,
        continueWatching: ContinueWatchingStore,
        library: LibraryStore,
        now: @escaping () -> Date = { Date() }
    ) {
        self.account = account
        self.continueWatching = continueWatching
        self.library = library
        self.now = now
        self.session = account.sessionGeneration
    }

    /// Pulls the cloud library, merges it (and any queued local changes) into the local stores
    /// and pushes what the cloud is missing. Concurrent callers share the in-flight sync.
    /// Returns whether local stores changed.
    @discardableResult
    func sync() async -> Bool {
        adoptAccountSession()
        if let syncTask {
            return await syncTask.value
        }
        guard account.isSignedIn else { return false }
        let epoch = currentEpoch
        let task = Task { await self.performSync(epoch: epoch) }
        syncTask = task
        let changed = await task.value
        // A reset (or newer sync) may have replaced the task meanwhile; leave that one alone.
        if syncTask == task {
            syncTask = nil
        }
        return changed
    }

    /// Called whenever playback saves progress. Throttled per title unless `force` (stop/close/end).
    func progressSaved(_ progress: WatchProgress, force: Bool) {
        adoptAccountSession()
        guard account.isSignedIn else { return }
        let date = now()
        if !force, let last = lastProgressPush[progress.id], date.timeIntervalSince(last) < Self.progressPushInterval {
            return
        }
        lastProgressPush[progress.id] = date
        guard canPushDirectly else {
            if let queued = pendingProgress[progress.id], queued.updatedAt > progress.updatedAt {
                return
            }
            pendingProgress[progress.id] = progress
            requestPull()
            return
        }
        push(StremioLibrarySync.changes(progress: [progress], known: remoteItems, now: date))
    }

    /// Called after the user saves or removes a title locally.
    func libraryChanged(_ item: CatalogItem, isSaved: Bool) {
        adoptAccountSession()
        guard account.isSignedIn else { return }
        guard canPushDirectly else {
            pendingLibrary[item.id] = PendingLibraryChange(item: item, isSaved: isSaved)
            requestPull()
            return
        }
        push(StremioLibrarySync.changes(
            saved: isSaved ? [item] : [],
            unsaved: isSaved ? [] : [item],
            known: remoteItems,
            now: now()
        ))
    }

    /// Forgets cached cloud state and queued changes (on sign-out). In-flight pulls and
    /// queued pushes from before the reset are discarded.
    func reset() {
        generation += 1
        session = account.sessionGeneration
        syncTask = nil
        isFetching = false
        hasPulled = false
        remoteItems = [:]
        pendingProgress = [:]
        pendingLibrary = [:]
        lastProgressPush = [:]
    }

    /// A sync is in flight for the current session.
    var isSyncing: Bool {
        syncTask != nil
    }

    // MARK: - Private

    private var currentEpoch: Epoch {
        Epoch(generation: generation, session: account.sessionGeneration)
    }

    private func isCurrent(_ epoch: Epoch) -> Bool {
        epoch == currentEpoch && account.isSignedIn
    }

    /// Pushes need a cloud state from this session, and must not race a pull whose
    /// (older) results would then overwrite them in the local merge.
    private var canPushDirectly: Bool {
        hasPulled && !isFetching
    }

    /// Drops everything tied to a previous account session, even if `reset()` wasn't called.
    private func adoptAccountSession() {
        if session != account.sessionGeneration {
            reset()
        }
    }

    /// Starts a pull unless one is already fetching (it will pick up the queue).
    private func requestPull() {
        guard !isFetching else { return }
        Task { [weak self] in
            _ = await self?.sync()
        }
    }

    private func performSync(epoch: Epoch) async -> Bool {
        guard isCurrent(epoch) else { return false }
        isFetching = true
        let remote: [StremioLibraryItem]
        do {
            remote = try await account.fetchLibraryItems()
        } catch {
            guard isCurrent(epoch) else { return false }
            isFetching = false
            if hasPulled {
                // The cloud state from this session's earlier pull is still known.
                flushPending()
            }
            return false
        }
        guard isCurrent(epoch) else { return false }

        // No suspension points from here on, so playback saves can't interleave with the merge.
        isFetching = false
        hasPulled = true
        remoteItems = StremioLibrarySync.latestByID(remote)
        let queuedProgress = Array(pendingProgress.values)
        let queuedLibrary = Array(pendingLibrary.values)
        pendingProgress = [:]
        pendingLibrary = [:]

        // Queued progress competes with the cloud like any local entry (newest wins).
        let localProgress = continueWatching.all()
        let progressMerge = StremioLibrarySync.mergeProgress(
            local: StremioLibrarySync.overlay(localProgress, with: queuedProgress),
            remote: remote
        )
        // Queued saves/removals were made after the cloud state we know, so they win.
        let queuedSaved = queuedLibrary.filter(\.isSaved).map(\.item)
        let queuedUnsaved = queuedLibrary.filter { !$0.isSaved }.map(\.item)
        let effectiveRemote = Array(StremioLibrarySync.changes(
            saved: queuedSaved,
            unsaved: queuedUnsaved,
            known: remoteItems,
            now: now()
        ).reduce(into: remoteItems) { $0[$1.id] = $1 }.values)
        let localLibrary = library.all()
        let libraryMerge = StremioLibrarySync.mergeLibrary(local: localLibrary, remote: effectiveRemote)

        var changed = false
        if Set(progressMerge.progress) != Set(localProgress) {
            continueWatching.replaceAll(with: progressMerge.progress)
            changed = true
        }
        if libraryMerge.items != localLibrary {
            library.replaceAll(with: libraryMerge.items)
            changed = true
        }
        let queuedIDs = Set(queuedLibrary.map(\.item.id))
        push(StremioLibrarySync.changes(
            progress: progressMerge.pushes,
            saved: libraryMerge.pushes.filter { !queuedIDs.contains($0.id) } + queuedSaved,
            unsaved: queuedUnsaved,
            known: remoteItems,
            now: now()
        ))
        if changed {
            onStoresChanged?()
        }
        return changed
    }

    /// Pushes queued changes on top of the last known cloud state. Only valid once pulled.
    private func flushPending() {
        guard hasPulled, !pendingProgress.isEmpty || !pendingLibrary.isEmpty else { return }
        let queuedLibrary = Array(pendingLibrary.values)
        let changes = StremioLibrarySync.changes(
            progress: Array(pendingProgress.values),
            saved: queuedLibrary.filter(\.isSaved).map(\.item),
            unsaved: queuedLibrary.filter { !$0.isSaved }.map(\.item),
            known: remoteItems,
            now: now()
        )
        pendingProgress = [:]
        pendingLibrary = [:]
        push(changes)
    }

    private func push(_ changes: [StremioLibraryItem]) {
        guard !changes.isEmpty, hasPulled else { return }
        // Cache optimistically so a later change for the same title builds on this one even
        // while the upload is in flight. A failed upload is corrected by the next pull.
        for item in changes {
            remoteItems[item.id] = item
        }
        let previous = pushTask
        let epoch = currentEpoch
        pushTask = Task { [weak self] in
            await previous?.value
            // Re-checked right before sending: the account may have changed while queued.
            guard let self, self.isCurrent(epoch) else { return }
            // Offline or rejected: ignore silently.
            try? await self.account.pushLibraryItems(changes)
        }
    }
}
