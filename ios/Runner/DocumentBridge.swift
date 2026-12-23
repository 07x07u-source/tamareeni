import Flutter
import ImageIO
import PhotosUI
import UIKit
import UniformTypeIdentifiers

// Import only private, disposable copies. Dart removes its input after inspection.
final class DocumentBridge: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
  private var callback: FlutterResult?
  private var exporting = false

  private func finish(_ value: Any?) {
    let result = callback
    callback = nil
    result?(value)
  }

  private func failure(_ message: String) -> FlutterError {
    FlutterError(code: "document", message: message, details: nil)
  }

  func present(_ method: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard callback == nil else { result(failure("أغلق نافذة الاختيار السابقة.")); return }
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    guard var host = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
      else { result(failure("تعذر فتح نافذة الاختيار.")); return }
    while let presented = host.presentedViewController { host = presented }
    exporting = method == "export"
    callback = result
    if args["image"] as? Bool == true {
      var configuration = PHPickerConfiguration()
      configuration.filter = .images
      configuration.selectionLimit = 1
      let picker = PHPickerViewController(configuration: configuration)
      picker.delegate = self
      host.present(picker, animated: true)
      return
    }
    let picker: UIDocumentPickerViewController
    if exporting {
      guard let path = args["path"] as? String, FileManager.default.fileExists(atPath: path)
        else { finish(failure("ملف التصدير غير متاح.")); return }
      picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true)
    } else {
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      picker.allowsMultipleSelection = false
    }
    picker.delegate = self
    host.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if exporting { finish(false) } else { finish(nil) }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if exporting { finish(!urls.isEmpty); return }
    guard let imported = urls.first else { finish(nil); return }
    // asCopy guarantees the original in Files never reaches Dart's cleanup path.
    finish(imported.path)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let item = results.first?.itemProvider else { finish(nil); return }
    item.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [self] url, _ in
      // Decode HEIC/JPEG/PNG at a bounded size, bake orientation and drop source metadata.
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 2048
      ]
      guard let url = url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
        let bytes = UIImage(cgImage: image).jpegData(compressionQuality: 0.92) else {
          DispatchQueue.main.async { self.finish(self.failure("تعذر قراءة الصورة المختارة.")) }
          return
      }
      let output = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
      do {
        try bytes.write(to: output, options: [.atomic, .completeFileProtection])
        DispatchQueue.main.async { self.finish(output.path) }
      } catch {
        DispatchQueue.main.async { self.finish(self.failure("تعذر حفظ الصورة. تحقق من المساحة.")) }
      }
    }
  }
}
