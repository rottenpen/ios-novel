// Swift 实现及修改：Yuedu 项目，2026-09-14。
// 来源与许可见仓库根目录 THIRD_PARTY_NOTICES.md（GPL-3.0）。
import Foundation
import Combine
import os

/// 书架条目：书籍 + 阅读进度
public struct ShelfBook: Codable, Sendable, Identifiable, Hashable {
    public var book: Book
    /// 已缓存的章节总数，用于书架显示「有更新」
    public var lastKnownChapterCount: Int
    public var addedAt: Date
    public var lastReadAt: Date?

    public init(book: Book, lastKnownChapterCount: Int = 0, addedAt: Date = Date()) {
        self.book = book
        self.lastKnownChapterCount = lastKnownChapterCount
        self.addedAt = addedAt
    }

    public var id: String { book.bookUrl }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(book.bookUrl)
    }

    public static func == (lhs: ShelfBook, rhs: ShelfBook) -> Bool {
        lhs.book.bookUrl == rhs.book.bookUrl
    }

    /// 阅读进度百分比（0~1）
    public var progress: Double {
        guard book.totalChapterNum > 0 else { return 0 }
        return min(1, Double(book.durChapterIndex + 1) / Double(book.totalChapterNum))
    }

    public var hasUpdate: Bool {
        book.totalChapterNum > lastKnownChapterCount && lastKnownChapterCount > 0
    }
}

/// 书签：记录章节索引 + 章内文字偏移，复用阅读锚点体系，可精确回跳。
public struct Bookmark: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var chapterIndex: Int
    public var chapterTitle: String
    /// 章内正文 UTF-16 偏移，与 durChapterPos 同一体系
    public var position: Int
    /// 该处正文摘录，便于列表识别
    public var excerpt: String
    public var createdAt: Date

    public init(id: String, chapterIndex: Int, chapterTitle: String,
                position: Int, excerpt: String, createdAt: Date) {
        self.id = id
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.position = position
        self.excerpt = excerpt
        self.createdAt = createdAt
    }
}

/// 书架仓库：书籍、章节目录、正文缓存与阅读进度的持久化。
///
/// 存储分层：
/// - 书架元数据（书籍 + 进度）：单个 JSON，原子写入
/// - 章节目录：按书 URL 哈希分文件，避免单文件过大
/// - 正文：按章节分文件缓存，支持离线阅读
@MainActor
public final class BookshelfRepository: ObservableObject {
    public static let shared = BookshelfRepository()

    @Published public private(set) var books: [ShelfBook] = []

    private let fileURL: URL
    private let cacheDirectory: URL
    private let queue = DispatchQueue(label: "com.yuedu.shelf-repo", qos: .utility)

    // 磁盘操作在 queue 上串行执行，界面只读取内存，不等待读写队列。
    private let initialScan = DispatchGroup()
    private let contentIndex = OSAllocatedUnfairLock(initialState: [String: CachedChapters]())
    let cacheWillClear = PassthroughSubject<String?, Never>()

    public init(fileName: String = "bookshelf.json", directory: URL? = nil) {
        let root = directory ?? AppPaths.documents
        self.fileURL = root.appendingPathComponent(fileName)
        self.cacheDirectory = root.appendingPathComponent("content", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        load()
        // 独立扫描，冷启动打开上次阅读的章节时无需等待扫描结束。
        DispatchQueue.global(qos: .utility).async(group: initialScan) { [weak self, cacheDirectory, contentIndex] in
            let index = Self.scanContents(in: cacheDirectory)
            contentIndex.withLock { $0 = index }
            Task { @MainActor [weak self] in self?.objectWillChange.send() }
        }
    }

    // MARK: - 书架

    public func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([ShelfBook].self, from: data) else {
            books = []
            return
        }
        books = list.sorted { ($0.lastReadAt ?? $0.addedAt) > ($1.lastReadAt ?? $1.addedAt) }
    }

    public func save() {
        let snapshot = books
        let url = fileURL
        queue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                JSLog.shared.append("书架进度保存失败，请检查可用存储空间")
            }
        }
    }

    /// 退出阅读或切入后台前，确保已排队的进度与缓存写入完成。
    public func flush() { queue.sync {} }

    public struct ReadingPosition: Sendable {
        public let chapter: Int
        public let offset: Int
    }

    public func beginReading(book: Book, chapters: [BookChapter], chapterIndex: Int? = nil) -> ReadingPosition? {
        guard !chapters.isEmpty else { return nil }
        var target = book
        target.totalChapterNum = chapters.count
        if contains(book.bookUrl) { update(target) } else { add(target) }
        saveChapters(chapters, for: book.bookUrl)
        let saved = shelfBook(for: book.bookUrl)?.book
        let index = max(0, min(chapterIndex ?? saved?.durChapterIndex ?? 0, chapters.count - 1))
        let offset = chapterIndex == nil && index == saved?.durChapterIndex ? max(0, saved?.durChapterPos ?? 0) : 0
        updateProgress(bookUrl: book.bookUrl, chapterIndex: index, chapterTitle: chapters[index].title, position: offset)
        return ReadingPosition(chapter: index, offset: offset)
    }

    public func contains(_ bookUrl: String) -> Bool {
        books.contains { $0.book.bookUrl == bookUrl }
    }

    /// 新源目录与正文验证成功后整体切换，章内偏移不能跨版本复用。
    @discardableResult
    public func replaceSource(bookUrl: String, with replacement: Book,
                              chapters: [BookChapter], chapterIndex: Int, content: String) -> Book? {
        guard chapters.indices.contains(chapterIndex), !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let position = books.firstIndex(where: { $0.book.bookUrl == bookUrl }) else { return nil }
        var entry = books[position]
        var book = replacement
        book.customTag = entry.book.customTag
        book.customCoverUrl = entry.book.customCoverUrl
        book.customIntro = entry.book.customIntro
        book.order = entry.book.order
        book.canUpdate = entry.book.canUpdate
        book.totalChapterNum = chapters.count
        book.durChapterIndex = chapterIndex
        book.durChapterTitle = chapters[chapterIndex].title
        book.durChapterPos = 0
        book.durChapterTime = Date().timeIntervalSince1970
        entry.book = book
        entry.lastKnownChapterCount = chapters.count
        entry.lastReadAt = Date()
        books[position] = entry
        // 同一本新源书可能已在书架中，合并为当前正在阅读的一条。
        books = books.enumerated().filter { $0.offset == position || $0.element.book.bookUrl != book.bookUrl }.map(\.element)
        clearCache(for: bookUrl)
        if bookUrl != book.bookUrl { clearCache(for: book.bookUrl) }
        saveChapters(chapters, for: book.bookUrl)
        saveContent(content, bookUrl: book.bookUrl, chapterIndex: chapterIndex)
        save()
        flush()
        return book
    }

    public func shelfBook(for bookUrl: String) -> ShelfBook? {
        books.first { $0.book.bookUrl == bookUrl }
    }

    /// 冷启动续看的目标书。
    ///
    /// 只考虑 `lastReadAt` 最新的那一本：用户期望回到"上次在看的书"，
    /// 若它的目录缓存不可用则返回 nil，由调用方留在书架，
    /// 而不是改为打开另一本更早读过的书。
    /// 目录取自本地缓存，续看无需等待网络。
    public func resumeCandidate() -> ResumeTarget? {
        let candidate = books
            .filter { $0.lastReadAt != nil }
            .max { ($0.lastReadAt ?? .distantPast) < ($1.lastReadAt ?? .distantPast) }
        guard let entry = candidate else { return nil }
        let chapters = loadChapters(for: entry.book.bookUrl)
        guard !chapters.isEmpty else { return nil }
        let index = max(0, min(entry.book.durChapterIndex, chapters.count - 1))
        return ResumeTarget(
            book: entry.book,
            chapters: chapters,
            chapterIndex: index,
            position: max(0, entry.book.durChapterPos)
        )
    }

    /// 续看目标：书、已缓存目录与上次读到的位置
    public struct ResumeTarget: Sendable {
        public let book: Book
        public let chapters: [BookChapter]
        public let chapterIndex: Int
        public let position: Int
    }

    public func add(_ book: Book) {
        guard !contains(book.bookUrl) else {
            update(book)
            return
        }
        var entry = ShelfBook(book: book)
        entry.lastKnownChapterCount = book.totalChapterNum
        books.insert(entry, at: 0)
        save()
    }

    public func remove(_ bookUrl: String) {
        books.removeAll { $0.book.bookUrl == bookUrl }
        // 连带清理该书的目录与正文缓存，避免残留占用空间
        clearCache(for: bookUrl)
        save()
    }

    public func remove(at offsets: IndexSet) {
        let urls = offsets.map { books[$0].book.bookUrl }
        for url in urls { clearCache(for: url) }
        books.removeAll { urls.contains($0.book.bookUrl) }
        save()
    }

    /// 更新书籍信息（保留已有阅读进度）
    public func update(_ book: Book) {
        guard let index = books.firstIndex(where: { $0.book.bookUrl == book.bookUrl }) else {
            return
        }
        var merged = book
        // 进度以本地为准，避免详情刷新把进度重置
        merged.durChapterIndex = books[index].book.durChapterIndex
        merged.durChapterPos = books[index].book.durChapterPos
        merged.durChapterTitle = books[index].book.durChapterTitle
        books[index].book = merged
        save()
    }

    /// 记录阅读进度
    public func updateProgress(
        bookUrl: String,
        chapterIndex: Int,
        chapterTitle: String?,
        position: Int = 0
    ) {
        guard let index = books.firstIndex(where: { $0.book.bookUrl == bookUrl }) else { return }
        books[index].book.durChapterIndex = chapterIndex
        books[index].book.durChapterPos = position
        books[index].book.durChapterTitle = chapterTitle
        books[index].book.durChapterTime = Date().timeIntervalSince1970
        books[index].lastReadAt = Date()
        save()
    }

    /// 目录刷新后同步章节数
    public func updateChapterCount(bookUrl: String, count: Int) {
        guard let index = books.firstIndex(where: { $0.book.bookUrl == bookUrl }) else { return }
        books[index].book.totalChapterNum = count
        books[index].book.lastCheckTime = Date().timeIntervalSince1970
        save()
    }

    /// 标记已读到最新（清除更新红点）
    public func markUpdateSeen(bookUrl: String) {
        guard let index = books.firstIndex(where: { $0.book.bookUrl == bookUrl }) else { return }
        books[index].lastKnownChapterCount = books[index].book.totalChapterNum
        save()
    }

    // MARK: - 章节目录缓存

    private func tocURL(for bookUrl: String) -> URL {
        cacheDirectory
            .appendingPathComponent("toc_\(Self.hash(bookUrl)).json")
    }

    public func saveChapters(_ chapters: [BookChapter], for bookUrl: String) {
        writeChapters(chapters, for: bookUrl) { _ in }
    }

    private func writeChapters(_ chapters: [BookChapter], for bookUrl: String,
                               completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        let url = tocURL(for: bookUrl)
        queue.async {
            completion(Result {
                let data = try JSONEncoder().encode(chapters)
                try data.write(to: url, options: .atomic)
            })
        }
    }

    /// 清过缓存后，详情页可能仍持有目录。先确认目录可用，再开始下载正文。
    func prepareDownloadCatalog(_ chapters: [BookChapter], for bookUrl: String) async -> Bool {
        await withCheckedContinuation { continuation in
            writeChapters(chapters, for: bookUrl) { [initialScan] result in
                // 此时仍在仓库队列上，等首次扫描完成再生成下载清单，不阻塞界面。
                initialScan.wait()
                switch result {
                case .success: continuation.resume(returning: true)
                case .failure: continuation.resume(returning: false)
                }
            }
        }
    }

    public func loadChapters(for bookUrl: String) -> [BookChapter] {
        flush()
        guard let data = try? Data(contentsOf: tocURL(for: bookUrl)),
              let list = try? JSONDecoder().decode([BookChapter].self, from: data) else {
            return []
        }
        return list
    }

    // MARK: - 正文缓存

    private func contentURL(bookUrl: String, chapterIndex: Int) -> URL {
        cacheDirectory
            .appendingPathComponent("c_\(Self.hash(bookUrl))_\(chapterIndex).txt")
    }

    public func saveContent(_ text: String, bookUrl: String, chapterIndex: Int) {
        writeContent(text, bookUrl: bookUrl, chapterIndex: chapterIndex) { [weak self] saved in
            if saved { Task { @MainActor [weak self] in self?.objectWillChange.send() } }
        }
    }

    /// 下载进度只统计已成功原子写入的章节。
    func saveDownloadedContent(_ text: String, bookUrl: String, chapterIndex: Int) async -> Bool {
        await withCheckedContinuation { continuation in
            writeContent(text, bookUrl: bookUrl, chapterIndex: chapterIndex) { saved in
                continuation.resume(returning: saved)
            }
        }
    }

    private func writeContent(_ text: String, bookUrl: String, chapterIndex: Int,
                              completion: @escaping @Sendable (Bool) -> Void) {
        let key = Self.hash(bookUrl)
        let url = contentURL(bookUrl: bookUrl, chapterIndex: chapterIndex)
        queue.async { [contentIndex, initialScan] in
            guard !text.allSatisfy(\.isWhitespace) else {
                completion(false)
                return
            }
            initialScan.wait()
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                contentIndex.withLock { $0[key, default: CachedChapters()].insert(chapterIndex) }
                completion(true)
            } catch {
                completion(false)
            }
        }
    }

    public func loadContent(bookUrl: String, chapterIndex: Int) -> String? {
        flush()
        let url = contentURL(bookUrl: bookUrl, chapterIndex: chapterIndex)
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              !text.allSatisfy(\.isWhitespace) else { return nil }
        return text
    }

    public func hasContent(bookUrl: String, chapterIndex: Int) -> Bool {
        if initialScan.wait(timeout: .now()) == .timedOut {
            return FileManager.default.fileExists(atPath: contentURL(bookUrl: bookUrl, chapterIndex: chapterIndex).path)
        }
        return cachedChapters(for: bookUrl).indexes.contains(chapterIndex)
    }

    /// 保留连续前缀长度。目录变短后，范围外的旧章节不能抵消范围内的缺章。
    public struct CachedChapters: Sendable {
        public private(set) var indexes = Set<Int>()
        private var prefixCount = 0
        private var highestIndex = -1

        fileprivate mutating func insert(_ index: Int) {
            guard index >= 0 else { return }
            indexes.insert(index)
            highestIndex = max(index, highestIndex)
            if index == prefixCount {
                while indexes.contains(prefixCount) { prefixCount += 1 }
            }
        }

        public func isComplete(total: Int) -> Bool {
            total > 0 && prefixCount >= total
        }

        public func count(total: Int) -> Int {
            if highestIndex < total { return indexes.count }
            if isComplete(total: total) { return total }
            return indexes.count(where: { $0 < total })
        }
    }

    private nonisolated static func scanContents(in directory: URL) -> [String: CachedChapters] {
        var result: [String: CachedChapters] = [:]
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys)
        ) else { return result }
        for file in files {
            let name = file.lastPathComponent
            guard name.hasPrefix("c_"), name.hasSuffix(".txt"),
                  let separator = name.lastIndex(of: "_"),
                  let index = Int(name[name.index(after: separator)...].dropLast(4)), index >= 0,
                  let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true, (values.fileSize ?? 0) > 0 else { continue }
            let key = String(name[..<separator].dropFirst(2))
            result[key, default: CachedChapters()].insert(index)
        }
        return result
    }

    /// 界面展示用快照，不触发目录扫描。
    public func cachedChapters(for bookUrl: String) -> CachedChapters {
        let key = Self.hash(bookUrl)
        return contentIndex.withLock { $0[key] ?? CachedChapters() }
    }

    /// 同步查询，包含先前排队的写入。界面展示用 cachedChapters(for:)。
    public func cachedChapterIndexes(bookUrl: String) -> Set<Int> {
        initialScan.wait()
        flush()
        return cachedChapters(for: bookUrl).indexes
    }

    /// 清理指定书籍的全部缓存
    public func clearCache(for bookUrl: String) {
        // 注意：只清正文与目录缓存，保留书签（bm_）
        cacheWillClear.send(bookUrl)
        let key = Self.hash(bookUrl)
        let prefix = "c_\(key)_"
        let tocName = "toc_\(key).json"
        let dir = cacheDirectory
        queue.async { [weak self, contentIndex, initialScan] in
            initialScan.wait()
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
            for name in items where name.hasPrefix(prefix) || name == tocName {
                try? fm.removeItem(at: dir.appendingPathComponent(name))
            }
            contentIndex.withLock { $0[key] = nil }
            Task { @MainActor [weak self] in self?.objectWillChange.send() }
        }
    }

    /// 缓存占用大小（字节）。
    ///
    /// `nonisolated` 以便在后台线程遍历磁盘，不占用主线程；
    /// 只读取固定的缓存目录常量，与 MainActor 状态无关，因此线程安全。
    public nonisolated func cacheSize() -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        return items.reduce(into: Int64(0)) { total, url in
            guard url.lastPathComponent.hasPrefix("c_") || url.lastPathComponent.hasPrefix("toc_") else { return }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
    }

    /// 后台计算缓存占用，避免大目录遍历卡住界面。
    public nonisolated func cacheSizeAsync() async -> Int64 {
        await Task.detached(priority: .utility) { [self] in
            cacheSize()
        }.value
    }

    public func clearAllCache() {
        cacheWillClear.send(nil)
        let dir = cacheDirectory
        queue.async { [weak self, contentIndex, initialScan] in
            initialScan.wait()
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
            for name in items where name.hasPrefix("c_") || name.hasPrefix("toc_") {
                try? fm.removeItem(at: dir.appendingPathComponent(name))
            }
            contentIndex.withLock { $0.removeAll() }
            Task { @MainActor [weak self] in self?.objectWillChange.send() }
        }
    }

    // MARK: - 书签

    private func bookmarkURL(for bookUrl: String) -> URL {
        cacheDirectory.appendingPathComponent("bm_\(Self.hash(bookUrl)).json")
    }

    public func bookmarks(for bookUrl: String) -> [Bookmark] {
        flush()
        guard let data = try? Data(contentsOf: bookmarkURL(for: bookUrl)),
              let list = try? JSONDecoder().decode([Bookmark].self, from: data) else {
            return []
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    /// 添加书签；同一章节同一偏移视为同一处，重复添加不产生多条。
    @discardableResult
    public func addBookmark(bookUrl: String, chapterIndex: Int, chapterTitle: String,
                            position: Int, excerpt: String) -> Bookmark {
        var list = bookmarks(for: bookUrl)
        if let existing = list.first(where: { $0.chapterIndex == chapterIndex && $0.position == position }) {
            return existing
        }
        let bm = Bookmark(id: UUID().uuidString, chapterIndex: chapterIndex,
                          chapterTitle: chapterTitle, position: position,
                          excerpt: String(excerpt.prefix(60)), createdAt: Date())
        list.insert(bm, at: 0)
        persistBookmarks(list, for: bookUrl)
        return bm
    }

    public func removeBookmark(bookUrl: String, id: String) {
        let list = bookmarks(for: bookUrl).filter { $0.id != id }
        persistBookmarks(list, for: bookUrl)
    }

    /// 当前章节+偏移是否已存在书签
    public func hasBookmark(bookUrl: String, chapterIndex: Int, position: Int) -> Bool {
        bookmarks(for: bookUrl).contains { $0.chapterIndex == chapterIndex && $0.position == position }
    }

    private func persistBookmarks(_ list: [Bookmark], for bookUrl: String) {
        let url = bookmarkURL(for: bookUrl)
        queue.async {
            guard let data = try? JSONEncoder().encode(list) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 文件名安全的稳定哈希（避免 URL 中的特殊字符）
    private static func hash(_ text: String) -> String {
        var hasher: UInt64 = 5381
        for byte in text.utf8 {
            hasher = (hasher << 5) &+ hasher &+ UInt64(byte)
        }
        return String(hasher, radix: 36)
    }
}
