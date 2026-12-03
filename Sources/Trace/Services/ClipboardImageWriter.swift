import AppKit
import Foundation

protocol ClipboardImageWritingSettingsProviding {
    var vaultPath: String { get }
    var dailyFolderName: String { get }
    var dailyFileDateFormat: DailyFileDateFormat { get }
    var imageAssetsFolderName: String { get }
    var hasValidVaultPath: Bool { get }
}

enum ClipboardImageWriterError: LocalizedError, Equatable {
    case invalidVaultPath
    case imageEncodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidVaultPath: return L10n.imageVaultNotConfigured()
        case .imageEncodingFailed: return L10n.imageEncodingFailed()
        }
    }
}

final class ClipboardImageWriter {
    private let settings: ClipboardImageWritingSettingsProviding
    private let fileManager: FileManager

    init(settings: ClipboardImageWritingSettingsProviding, fileManager: FileManager = .default) {
        self.settings = settings
        self.fileManager = fileManager
    }

    func saveFromPasteboardImage(_ image: NSImage, now: Date = Date()) throws -> String {
        guard settings.hasValidVaultPath else {
            throw ClipboardImageWriterError.invalidVaultPath
        }

        let baseDirectory = try assetsDirectory(for: now)
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        let stem = "trace-\(filenameTimestamp(for: now))"
        let (fileName, targetURL) = uniquePNGTarget(stem: stem, in: baseDirectory)
        let data = try pngData(from: image)
        try data.write(to: targetURL, options: .atomic)

        let dateFolder = dayFolderString(for: now)
        let assetsFolder = settings.imageAssetsFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let assetsName = assetsFolder.isEmpty ? "assets" : assetsFolder
        let prefix = settings.dailyFileDateFormat == .slashDate ? "../../" : ""
        let rawRelativePath = "\(prefix)\(assetsName)/\(dateFolder)/\(fileName)"
        if rawRelativePath.contains(where: { $0.isWhitespace || $0 == "(" || $0 == ")" }) {
            return "![image](<\(rawRelativePath)>)"
        }
        return "![image](\(rawRelativePath))"
    }

    private func uniquePNGTarget(stem: String, in directory: URL) -> (fileName: String, url: URL) {
        let initialName = "\(stem).png"
        let initialURL = directory.appendingPathComponent(initialName, isDirectory: false)
        if !fileManager.fileExists(atPath: initialURL.path) {
            return (initialName, initialURL)
        }

        var suffix = 2
        while true {
            let candidateName = "\(stem)-\(suffix).png"
            let candidateURL = directory.appendingPathComponent(candidateName, isDirectory: false)
            if !fileManager.fileExists(atPath: candidateURL.path) {
                return (candidateName, candidateURL)
            }
            suffix += 1
        }
    }

    private func assetsDirectory(for date: Date) throws -> URL {
        let trimmedVaultPath = settings.vaultPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedVaultPath.isEmpty else {
            throw ClipboardImageWriterError.invalidVaultPath
        }

        let trimmedDaily = settings.dailyFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAssets = settings.imageAssetsFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let assetsName = trimmedAssets.isEmpty ? "assets" : trimmedAssets

        guard DailyNoteWriter.isSafeRelativeFolderPath(trimmedDaily),
              DailyNoteWriter.isSafeRelativeFolderPath(assetsName) else {
            throw ClipboardImageWriterError.invalidVaultPath
        }

        let vaultURL = URL(fileURLWithPath: trimmedVaultPath, isDirectory: true)
        let dailyBase = trimmedDaily.isEmpty
            ? vaultURL
            : vaultURL.appendingPathComponent(trimmedDaily, isDirectory: true)
        let target = dailyBase
            .appendingPathComponent(assetsName, isDirectory: true)
            .appendingPathComponent(dayFolderString(for: date), isDirectory: true)

        guard target.isWritableTargetInside(vaultURL) else {
            throw ClipboardImageWriterError.invalidVaultPath
        }
        return target
    }

    private func pngData(from image: NSImage) throws -> Data {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:]) else {
            throw ClipboardImageWriterError.imageEncodingFailed
        }
        return data
    }

    private func dayFolderString(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func filenameTimestamp(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }
}

extension AppSettings: ClipboardImageWritingSettingsProviding {}
