import SwiftUI
import UIKit

/// Profile pictures on this phone: one small file per person and version ("<id>_<version>.jpg"). The version comes from the
/// server, so a changed picture is loaded once and never again.
@Observable
final class AvatarStore {
    static let shared = AvatarStore()
    /// My own picture works without an account too.
    static let me = "me"

    private var revision = 0
    @ObservationIgnored private var cache: [String: UIImage] = [:]
    @ObservationIgnored private let folder: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Avatars")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    func image(_ person: String, version: String?) -> UIImage? {
        _ = revision
        guard let version else { return nil }
        let name = Self.fileName(person, version)
        if let cached = cache[name] { return cached }
        guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        cache[name] = image
        return image
    }

    func jpegData(_ person: String, version: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(Self.fileName(person, version)))
    }

    func has(_ person: String, version: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.fileName(person, version)).path)
    }

    func save(_ jpeg: Data, person: String, version: String) {
        guard UIImage(data: jpeg) != nil else { return }
        remove(person)
        try? jpeg.write(to: folder.appendingPathComponent(Self.fileName(person, version)), options: .completeFileProtection)
        revision += 1
    }

    /// Every version of someone's picture.
    func remove(_ person: String) {
        for name in files where name.hasPrefix(person + "_") { delete(name) }
        revision += 1
    }

    /// Pictures of people who are no longer friends or in a group leave this phone.
    func keep(only people: Set<String>) {
        for name in files where !people.contains(String(name.prefix { $0 != "_" })) { delete(name) }
    }

    /// Square, ≤ 320 px, small enough for the server (≤ 60 KB), without metadata.
    static func jpeg(from photo: UIImage) -> Data? {
        let side = min(photo.size.width, photo.size.height), target = min(320, side)
        guard side > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = target / side
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        // Portraits: the face is in the upper part.
        let origin = CGPoint(x: (target - size.width) / 2, y: (target - size.height) * 0.35)
        let square = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            photo.draw(in: CGRect(origin: origin, size: size))
        }
        for quality in [0.8, 0.6, 0.4, 0.2] {
            if let data = square.jpegData(compressionQuality: quality), data.count <= 59_000 { return data }
        }
        return nil
    }

    private var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    private func delete(_ name: String) {
        cache[name] = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }

    private static func fileName(_ person: String, _ version: String) -> String {
        "\(person)_\(version.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }).jpg"
    }
}
