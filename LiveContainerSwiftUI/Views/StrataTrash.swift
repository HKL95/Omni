import SwiftUI

// Adapted from Strata 5.0 by huzaifahshahid71-ops (https://github.com/huzaifahshahid71-ops/Strata), AGPL-3.0.

/// What was deleted in the Files app from Omni's folder. Files keeps it in a hidden folder there, where it still takes space.
enum StrataTrash {
    static var folder: URL { LCPath.docPath.appendingPathComponent(".Trash", isDirectory: true) }
    struct Item: Identifiable { let url: URL, size: Int64; var id: String { url.path } }
    static func items() -> [Item] {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        return found.map { url in
            var size = Int64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
            if let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
                for case let file as URL in inside { size += Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0) }
            }
            return Item(url: url, size: size)
        }.sorted { $0.size > $1.size }
    }
    static func load() async -> [Item] { await Task.detached { items() }.value }
    static func empty() throws { for item in items() { try FileManager.default.removeItem(at: item.url) } }
}

struct StrataTrashSection: View {
    // Loaded by the page: a section without rows never appears, so it couldn't load itself.
    @Binding var items: [StrataTrash.Item]
    @State private var confirming = false
    @State private var working = false
    @State private var error: String?
    var emptied: () -> Void
    private var total: String { ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.size }, countStyle: .file) }
    var body: some View {
        Group {
            if !items.isEmpty {
                Section {
                    ForEach(items.prefix(5)) { item in
                        HStack { Text(verbatim: item.url.lastPathComponent).lineLimit(1).truncationMode(.middle); Spacer(); Text(verbatim: ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).foregroundStyle(.secondary) }.font(.footnote)
                    }
                    Button(role: .destructive) { confirming = true } label: { HStack { Text("Delete for good"); Spacer(); if working { ProgressView() } else { Text(verbatim: total) } } }
                        .disabled(working).accessibilityIdentifier("storage.trash")
                    if let error { Text(verbatim: error).font(.footnote).foregroundStyle(.red) }
                } header: { Text("Recently deleted") } footer: { Text("Deleted in the Files app from Omni’s folder, but still taking space.") }
            }
        }
        .confirmationDialog("Delete for good?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                working = true; error = nil
                Task {
                    do { try await Task.detached { try StrataTrash.empty() }.value } catch { self.error = error.localizedDescription }
                    items = await StrataTrash.load(); working = false; emptied()
                }
            }
        } message: { Text("This can’t be undone. Your apps and their data stay.") }
    }
}
