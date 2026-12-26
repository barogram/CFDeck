import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ObjectBrowser: View {
  let credentials: ObjectCredentials
  let bucket: String
  @Environment(\.locale) private var locale
  private var language: String { locale.identifier }
  @State private var objects: [R2Object] = []
  @State private var folders: [String] = []
  @State private var prefix = ""
  @State private var search = ""
  @State private var continuation: String?
  @State private var listing: UUID?
  @State private var loaded = false
  @State private var preparation: Task<Void, Never>?
  @State private var busy = false
  @State private var error: String?
  @State private var importing = false
  @State private var pendingFile: URL?
  @State private var uploadSheet = false
  @State private var copyAfterUpload = "none"
  @State private var isDropTargeted = false
  @State private var notice: String?
  @State private var uploadName = ""
  @State private var copying: R2Object?
  @State private var copyName = ""
  @State private var deleting: R2Object?
  @State private var details: String?
  @State private var exportURL: URL?
  @State private var progress: Double?
  private var client: R2Client { R2Client(credentials: credentials, bucket: bucket) }
  private func text(_ zh: String, _ en: String) -> String { language.hasPrefix("en") ? en : zh }
  private var visibleObjects: [R2Object] {
    objects.filter { search.isEmpty || $0.key.localizedCaseInsensitiveContains(search) }
  }
  private var visibleFolders: [String] {
    folders.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
  }
  private var loadedSize: Int64 {
    objects.reduce(0) { total, object in
      let (sum, overflow) = total.addingReportingOverflow(object.size)
      return overflow ? Int64.max : sum
    }
  }
  var body: some View {
    List {
      ReadOnlyNotice(api: credentials)
      if loaded {
        Section {
          ListMetricStrip(metrics: [
            (text("已载入文件", "Loaded files"), objects.count.formatted()),
            (text("文件夹", "Folders"), folders.count.formatted()),
            (
              text("已载入大小", "Loaded size"),
              ByteCountFormatter.string(fromByteCount: loadedSize, countStyle: .file)
            ),
          ])
        } footer: {
          if continuation != nil { Text(text("当前目录还有更多文件", "More objects remain in this folder")) }
        }
      }
      if let notice { Section { Text(notice).foregroundStyle(.secondary) } }
      if let error {
        Section {
          Text(error).foregroundStyle(.red)
          Button(text("重试", "Retry")) { Task { await load() } }
        }
      }
      if let progress {
        Section {
          ProgressView(value: progress)
          Text(text("保持此页面打开直至上传完成", "Keep this page open until the upload completes"))
        }
      }
      if !prefix.isEmpty {
        Button {
          let parent = prefix.dropLast().split(separator: "/").dropLast().joined(separator: "/")
          prefix = parent.isEmpty ? "" : parent + "/"
        } label: {
          Label(text("上一级", "Parent folder"), systemImage: "arrow.turn.up.left")
        }
      }
      ForEach(visibleFolders, id: \.self) { folder in
        Button {
          prefix = folder
        } label: {
          Label(String(folder.dropFirst(prefix.count)), systemImage: "folder")
        }
      }
      ForEach(visibleObjects) { object in
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .top) {
            Text(
              object.key.hasPrefix(prefix) ? String(object.key.dropFirst(prefix.count)) : object.key
            )
            .font(.body.weight(.medium)).lineLimit(2).textSelection(.enabled)
            Spacer(minLength: 8)
            Menu {
              Button(text("详情", "Details"), systemImage: "info.circle") {
                Task {
                  await run {
                    let metadata = try await client.info(object.key)
                    details = metadata.sorted { $0.key < $1.key }.map { "\($0.key)\n\($0.value)" }
                      .joined(separator: "\n\n")
                  }
                }
              }
              if let url = client.publicURL(object.key) {
                ShareLink(item: url) {
                  Label(text("分享链接", "Share link"), systemImage: "square.and.arrow.up")
                }
                Button(text("复制 Markdown", "Copy Markdown"), systemImage: "doc.on.doc") {
                  UIPasteboard.general.string = R2Client.markdown(key: object.key, url: url)
                }
              }
              Button(text("复制对象…", "Copy object…"), systemImage: "doc.on.doc") {
                copyName = ""
                copying = object
              }.disabled(!credentials.allowWrites)
              Button(text("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
                deleting = object
              }.disabled(!credentials.allowWrites)
            } label: {
              Label(text("操作", "Actions"), systemImage: "ellipsis.circle")
            }.labelStyle(.iconOnly).disabled(busy)
            if credentials.allowWrites {
              RowTrash(name: object.key) { deleting = object }.disabled(busy)
            }
          }
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
              Text(ByteCountFormatter.string(fromByteCount: object.size, countStyle: .file))
              if !object.modified.isEmpty {
                Text(listDate(object.modified, locale: locale)).lineLimit(1)
              }
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button {
              UIPasteboard.general.string =
                client.publicURL(object.key)?.absoluteString ?? object.key
              notice =
                client.publicURL(object.key) == nil
                ? text("已复制对象名称", "Object key copied") : text("已复制链接", "Link copied")
            } label: {
              Label(
                client.publicURL(object.key) == nil
                  ? text("复制名称", "Copy key") : text("复制链接", "Copy link"), systemImage: "doc.on.doc")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).disabled(busy)
            Button {
              Task {
                await run {
                  exportURL = try await client.download(object.key, expectedETag: object.etag)
                }
              }
            } label: {
              Label(text("下载", "Download"), systemImage: "arrow.down.circle")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).disabled(busy)
          }
        }.padding(.vertical, 3)
      }
      if loaded && !search.isEmpty && visibleObjects.isEmpty && visibleFolders.isEmpty {
        ContentUnavailableView.search(text: search)
      }
      if let continuation {
        Button(text("加载更多", "Load more")) { Task { await load(after: continuation) } }
          .disabled(busy || listing != nil)
      }
      if loaded && !busy && listing == nil && error == nil && objects.isEmpty && folders.isEmpty {
        EmptyResource(title: text("此目录为空", "This folder is empty"), systemImage: "tray") {
          WriteButton(api: credentials, title: text("上传文件…", "Upload file…"), resume: true) {
            importing = true
          }
        }
      }
    }
    .navigationTitle(prefix.isEmpty ? bucket : prefix)
    .navigationSubtitle(text("文件、文件夹与下载链接", "Files, folders and download links"))
    .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
      receiveDrop(providers)
    }
    .overlay {
      if isDropTargeted {
        RoundedRectangle(cornerRadius: 20).stroke(.tint, lineWidth: 3).padding(8).allowsHitTesting(
          false)
      }
    }
    .onDisappear {
      preparation?.cancel()
      if !busy { discardPending() }
    }
    .searchable(text: $search, prompt: text("筛选已加载对象", "Filter loaded objects"))
    .overlay { if (busy || listing != nil) && progress == nil { ProgressView() } }
    .refreshable { await load() }
    .task(id: prefix) {
      folders = []
      objects = []
      continuation = nil
      loaded = false
      await load()
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        WriteButton(api: credentials, title: text("上传文件…", "Upload file…"), resume: true) {
          importing = true
        }.disabled(busy || pendingFile != nil || preparation != nil)
      }
      ToolbarItem(placement: .primaryAction) {
        WriteButton(api: credentials, title: text("粘贴图片…", "Paste image…"), icon: "photo") {
          pasteImage()
        }.disabled(busy || pendingFile != nil || preparation != nil)
      }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
      do { stage(try result.get()) } catch { self.error = error.localizedDescription }
    }
    .sheet(isPresented: $uploadSheet, onDismiss: { if !busy { discardPending() } }) {
      NavigationStack {
        Form {
          TextField(text("完整对象名称", "Full object key"), text: $uploadName)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          Picker(text("上传后复制", "Copy after upload"), selection: $copyAfterUpload) {
            Text(text("不复制", "Nothing")).tag("none")
            Text(text("直链", "Public link")).tag("link")
            Text("Markdown").tag("markdown")
          }.disabled(client.publicURL(uploadName) == nil)
          Text(
            text(
              "上传前会检查同名对象，私有桶不会因上传变为公开",
              "Checks for an existing key before uploading. Uploading does not make a private bucket public"
            )
          ).font(.caption).foregroundStyle(.secondary)
        }.navigationTitle(text("上传对象", "Upload object")).toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(text("取消", "Cancel")) {
              uploadSheet = false
              discardPending()
            }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(text("上传", "Upload")) { beginUpload() }.disabled(
              uploadName.isEmpty || pendingFile == nil || busy)
          }
        }
      }
    }
    .alert(
      text("复制对象", "Copy object"),
      isPresented: Binding(get: { copying != nil }, set: { if !$0 { copying = nil } })
    ) {
      TextField(text("新对象名称", "New object key"), text: $copyName).textInputAutocapitalization(
        .never)
      Button(text("取消", "Cancel"), role: .cancel) { copying = nil }
      Button(text("复制", "Copy")) {
        if let source = copying {
          copying = nil
          Task {
            await run {
              try await client.copy(source.key, to: copyName, expectedETag: source.etag)
              await load()
            }
          }
        }
      }
    }
    .confirmationDialog(
      text("删除对象", "Delete object"),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible
    ) {
      Button(text("删除", "Delete"), role: .destructive) {
        if let object = deleting {
          deleting = nil
          Task {
            await run {
              try await client.remove(object.key, expectedETag: object.etag)
              await load()
            }
          }
        }
      }
    } message: {
      Text(deleting?.key ?? "")
    }
    .sheet(isPresented: Binding(get: { details != nil }, set: { if !$0 { details = nil } })) {
      NavigationStack {
        ScrollView {
          Text(details ?? "").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            .padding()
        }.navigationTitle(text("对象详情", "Object details")).toolbar {
          Button(text("完成", "Done")) { details = nil }
        }
      }
    }
    .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { clearExport() } })) {
      if let url = exportURL { R2ShareSheet(url: url) }
    }
  }
  @MainActor private func run(_ operation: () async throws -> Void) async {
    guard !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do { try await operation() } catch { self.error = error.localizedDescription }
  }
  @MainActor private func load(after token: String? = nil) async {
    if let token, listing != nil || continuation != token { return }
    let requestID = UUID()
    listing = requestID
    defer { if listing == requestID { listing = nil } }
    let currentPrefix = prefix
    do {
      let page = try await client.list(prefix: currentPrefix, continuation: token)
      guard !Task.isCancelled, listing == requestID, prefix == currentPrefix else { return }
      if token == nil {
        objects = page.objects
        folders = page.folders
      } else {
        var keys = Set(objects.map(\.key))
        var paths = Set(folders)
        objects += page.objects.filter { keys.insert($0.key).inserted }
        folders += page.folders.filter { paths.insert($0).inserted }
      }
      continuation = page.next == token ? nil : page.next
      loaded = true
      error = nil
    } catch {
      if !Task.isCancelled && listing == requestID && prefix == currentPrefix {
        self.error = error.localizedDescription
      }
    }
  }
  @MainActor private func discardPending() {
    if let pendingFile {
      do { try FileManager.default.removeItem(at: pendingFile) } catch {
        self.error = text("未能清理临时文件", "Could not remove the temporary file")
      }
    }
    pendingFile = nil
  }
  @MainActor private func clearExport() {
    if let url = exportURL {
      do { try FileManager.default.removeItem(at: url.deletingLastPathComponent()) } catch {
        self.error = text("未能清理下载临时文件", "Could not clear the temporary download")
      }
    }
    exportURL = nil
  }
  @MainActor private func stage(_ source: URL) {
    prepare(name: source.lastPathComponent) { try await Self.prepareFile(source) }
  }
  @MainActor private func prepare(name: String, operation: @escaping () async throws -> URL) {
    guard credentials.allowWrites, !busy, pendingFile == nil, preparation == nil else { return }
    let folder = prefix
    preparation = Task {
      defer { preparation = nil }
      await run {
        let local = try await operation()
        guard !Task.isCancelled, folder == prefix else {
          try FileManager.default.removeItem(at: local)
          return
        }
        pendingFile = local
        uploadName = folder + name
        copyAfterUpload = "none"
        uploadSheet = true
      }
    }
  }
  nonisolated private static func prepareFile(_ source: URL) async throws -> URL {
    let access = source.startAccessingSecurityScopedResource()
    defer { if access { source.stopAccessingSecurityScopedResource() } }
    let info = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard let size = info.fileSize, size <= 10000 * 8 * 1024 * 1024 else {
      throw DeckError("文件过大或无法读取大小", "File too large or size unavailable")
    }
    guard info.isRegularFile == true else {
      throw R2Failure(message: "请选择普通文件", english: "Choose a regular file")
    }
    let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.copyItem(at: source, to: local)
    return local
  }
  @MainActor private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
    guard credentials.allowWrites, !busy, pendingFile == nil, providers.count == 1,
      let provider = providers.first
    else { return false }
    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) {
      value, failure in
      if let failure {
        Task { @MainActor in error = failure.localizedDescription }
        return
      }
      let url =
        (value as? URL) ?? (value as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
      guard let url, url.isFileURL else {
        Task { @MainActor in error = text("拖入一个本地文件", "Drop one local file") }
        return
      }
      Task { @MainActor in stage(url) }
    }
    return true
  }
  @MainActor private func beginUpload() {
    guard let file = pendingFile, !busy else { return }
    let key = uploadName
    let copyMode = copyAfterUpload
    pendingFile = nil
    uploadSheet = false
    Task {
      await run {
        progress = 0
        defer {
          progress = nil
          do { try FileManager.default.removeItem(at: file) } catch {
            self.error = text("未能清理上传临时文件", "Could not clear the upload temporary file")
          }
        }
        let type =
          UTType(filenameExtension: (key as NSString).pathExtension)?.preferredMIMEType
          ?? "application/octet-stream"
        try await client.upload(file, key: key, contentType: type) { value in
          await MainActor.run { progress = value }
        }
        if copyMode != "none", let url = client.publicURL(key) {
          UIPasteboard.general.string =
            copyMode == "markdown" ? R2Client.markdown(key: key, url: url) : url.absoluteString
          notice = text("上传完成，已复制链接", "Upload complete. Link copied")
        } else {
          notice = text("上传完成", "Upload complete")
        }
        await load()
      }
    }
  }
  @MainActor private func pasteImage() {
    guard let image = UIPasteboard.general.image else {
      error = text("剪贴板中没有图片", "No image on the clipboard")
      return
    }
    prepare(name: "image-" + UUID().uuidString + ".png") {
      try await Self.prepareImage(image)
    }
  }
  nonisolated private static func prepareImage(_ image: UIImage) async throws -> URL {
    guard let data = image.pngData() else {
      throw DeckError("无法转换为 PNG", "Could not convert to PNG")
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".png")
    try data.write(to: url, options: .atomic)
    return url
  }
}
private struct R2ShareSheet: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
