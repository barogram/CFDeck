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
  var body: some View {
    List {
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
          Task { await load() }
        } label: {
          Label(text("上一级", "Parent folder"), systemImage: "arrow.turn.up.left")
        }
      }
      ForEach(
        folders.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self
      ) { folder in
        Button {
          prefix = folder
          Task { await load() }
        } label: {
          Label(String(folder.dropFirst(prefix.count)), systemImage: "folder")
        }
      }
      ForEach(objects.filter { search.isEmpty || $0.key.localizedCaseInsensitiveContains(search) })
      { object in
        VStack(alignment: .leading, spacing: 5) {
          Text(
            object.key.hasPrefix(prefix) ? String(object.key.dropFirst(prefix.count)) : object.key
          ).lineLimit(2)
          Text(ByteCountFormatter.string(fromByteCount: object.size, countStyle: .file)).font(
            .caption
          ).foregroundStyle(.secondary).monospacedDigit()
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
            Button(text("下载", "Download"), systemImage: "arrow.down.circle") {
              Task {
                await run {
                  exportURL = try await client.download(object.key, expectedETag: object.etag)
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
            if credentials.allowWrites {
              Button(text("复制对象…", "Copy object…"), systemImage: "doc.on.doc") {
                copyName = ""
                copying = object
              }
              Button(text("删除…", "Delete…"), systemImage: "trash", role: .destructive) {
                deleting = object
              }
            }
          } label: {
            Label(text("操作", "Actions"), systemImage: "ellipsis.circle")
          }.disabled(busy)
        }
      }
      if let continuation {
        Button(text("加载更多", "Load more")) { Task { await load(after: continuation) } }.disabled(
          busy)
      }
      if !busy && objects.isEmpty && folders.isEmpty {
        ContentUnavailableView(text("此目录为空", "This folder is empty"), systemImage: "tray")
      }
    }
    .navigationTitle(prefix.isEmpty ? bucket : prefix)
    .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
      receiveDrop(providers)
    }
    .overlay {
      if isDropTargeted {
        RoundedRectangle(cornerRadius: 20).stroke(.tint, lineWidth: 3).padding(8).allowsHitTesting(
          false)
      }
    }
    .onDisappear { if !busy { discardPending() } }
    .searchable(text: $search, prompt: text("筛选已加载对象", "Filter loaded objects"))
    .overlay { if busy && progress == nil { ProgressView() } }
    .refreshable { await load() }
    .task { await load() }
    .toolbar {
      if credentials.allowWrites {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button(text("上传文件…", "Upload file…"), systemImage: "doc.badge.plus") {
              importing = true
            }
            Button(text("粘贴图片…", "Paste image…"), systemImage: "photo") { pasteImage() }
          } label: {
            Label(text("上传", "Upload"), systemImage: "plus")
          }.disabled(busy)
        }
      }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
      do { try stage(result.get()) } catch { self.error = error.localizedDescription }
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
    let currentPrefix = prefix
    do {
      let page = try await client.list(prefix: currentPrefix, continuation: token)
      guard prefix == currentPrefix else { return }
      if token == nil {
        objects = page.objects
        folders = page.folders
      } else {
        objects += page.objects
        folders += page.folders
      }
      continuation = page.next
      error = nil
    } catch { self.error = error.localizedDescription }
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
  @MainActor private func stage(_ source: URL) throws {
    guard credentials.allowWrites, !busy, pendingFile == nil else { return }
    let access = source.startAccessingSecurityScopedResource()
    defer { if access { source.stopAccessingSecurityScopedResource() } }
    guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw R2Failure(message: "请选择普通文件", english: "Choose a regular file")
    }
    let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.copyItem(at: source, to: local)
    pendingFile = local
    uploadName = prefix + source.lastPathComponent
    copyAfterUpload = "none"
    uploadSheet = true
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
      Task { @MainActor in do { try stage(url) } catch { self.error = error.localizedDescription } }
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
    guard let data = UIPasteboard.general.image?.pngData() else {
      error = text("剪贴板中没有图片", "No image on the clipboard")
      return
    }
    do {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString + ".png")
      try data.write(to: url)
      pendingFile = url
      uploadName = prefix + "image-" + UUID().uuidString + ".png"
      copyAfterUpload = "none"
      uploadSheet = true
    } catch { self.error = error.localizedDescription }
  }
}
private struct R2ShareSheet: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
