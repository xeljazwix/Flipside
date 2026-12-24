import Flutter
import Photos
import UIKit
import UniformTypeIdentifiers

/// Saves and opens small text files through the Files picker: settings
/// backups and equalizer profiles.
final class FileTools: NSObject, FlipsideMethodHandler, UIDocumentPickerDelegate {
  private static let maxBytes = 2 * 1024 * 1024

  private var pending: FlutterResult?
  private var saving = false
  private var exported: URL?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "saveText":
      let name: String = call.argument("name") ?? "flipside.json"
      let text: String = call.argument("text") ?? ""
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
      let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
      } catch {
        result(false)
        return
      }
      present(UIDocumentPickerViewController(forExporting: [file], asCopy: true), saving: true, result)
      exported = folder
    case "openText":
      // Any type: .json and .txt files often come without a useful one; the
      // app checks the content itself.
      present(UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true), saving: false, result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func present(_ picker: UIDocumentPickerViewController, saving: Bool, _ result: @escaping FlutterResult) {
    finish(nil)
    guard let top = Screen.top else {
      result(saving ? false : nil)
      return
    }
    pending = result
    self.saving = saving
    picker.delegate = self
    top.present(picker, animated: true)
  }

  private func finish(_ value: Any?) {
    let result = pending
    pending = nil
    if let folder = exported {
      exported = nil
      try? FileManager.default.removeItem(at: folder)
    }
    result?(value)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if saving {
      finish(true)
      return
    }
    guard let url = urls.first else {
      finish(nil)
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    guard size <= FileTools.maxBytes, let data = try? Data(contentsOf: url), data.count <= FileTools.maxBytes else {
      finish(FlutterError(code: "read_failed", message: "Couldn't read the file", details: nil))
      return
    }
    finish(["name": url.lastPathComponent, "text": String(decoding: data, as: UTF8.self)])
  }
}

/// Share cards: saves a PNG to Photos, copies it, or opens the share sheet.
final class ImageTools: FlipsideMethodHandler {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let png = (call.argument("png") as FlutterStandardTypedData?)?.data else {
      result(FlutterError(code: "no_image", message: "No image", details: nil))
      return
    }
    switch call.method {
    case "save":
      save(png, result)
    case "copy":
      // The PNG itself, so a sticker keeps its transparent background.
      UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
      result(true)
    case "share":
      share(png, name: call.argument("name") ?? "Flipside", result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func save(_ png: Data, _ result: @escaping FlutterResult) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result("denied") }
        return
      }
      PHPhotoLibrary.shared().performChanges {
        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
      } completionHandler: { ok, _ in
        DispatchQueue.main.async { result(ok ? "saved" : "failed") }
      }
    }
  }

  private func share(_ png: Data, name: String, _ result: @escaping FlutterResult) {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
    let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: " ")
    let file = folder.appendingPathComponent("\(safe).png")
    guard let top = Screen.top,
      (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
      (try? png.write(to: file)) != nil
    else {
      result(false)
      return
    }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1)
    // Backing out of one app's own screen can end here with the sheet still
    // open, so it may be called again: answer once, and leave the file to the
    // system, which empties this folder itself.
    var answered = false
    sheet.completionWithItemsHandler = { _, done, _, _ in
      if answered { return }
      answered = true
      result(done)
    }
    top.present(sheet, animated: true)
  }
}
