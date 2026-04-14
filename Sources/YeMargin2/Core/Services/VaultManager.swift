import Foundation
import PDFKit

enum VaultError: Error, LocalizedError {
    case directoryAlreadyExists
    case createDirectoryFailed
    case copyFileFailed
    case invalidVaultPath
    case moveFileFailed

    var errorDescription: String? {
        switch self {
        case .directoryAlreadyExists: return "该目录已存在"
        case .createDirectoryFailed: return "创建目录失败"
        case .copyFileFailed: return "复制文件失败"
        case .invalidVaultPath: return "无效的 Vault 路径"
        case .moveFileFailed: return "移动文件失败"
        }
    }
}

actor VaultManager {
    static let shared = VaultManager()

    func createVault(named name: String, at parentURL: URL) async throws -> Vault {
        let sanitized = name.replacingOccurrences(of: "/", with: "_")
        let vaultURL = parentURL.appendingPathComponent(sanitized, isDirectory: true)

        let fm = FileManager.default
        if fm.fileExists(atPath: vaultURL.path) {
            throw VaultError.directoryAlreadyExists
        }
        do {
            try fm.createDirectory(at: vaultURL, withIntermediateDirectories: true)
        } catch {
            throw VaultError.createDirectoryFailed
        }

        return Vault(name: name, path: vaultURL.path)
    }

    func addPDF(to vault: Vault, from sourceURL: URL) async throws -> PDFDocumentRecord {
        let fm = FileManager.default
        let vaultURL = vault.url

        guard fm.fileExists(atPath: vaultURL.path) else {
            throw VaultError.invalidVaultPath
        }

        let filename = sourceURL.lastPathComponent
        let destinationURL = vaultURL.appendingPathComponent(filename)

        var finalURL = destinationURL
        var counter = 1
        let baseName = destinationURL.deletingPathExtension().lastPathComponent
        let ext = destinationURL.pathExtension

        while fm.fileExists(atPath: finalURL.path) {
            let newName = "\(baseName)_\(counter).\(ext)"
            finalURL = vaultURL.appendingPathComponent(newName)
            counter += 1
        }

        do {
            try fm.copyItem(at: sourceURL, to: finalURL)
            // Ensure the copied file is writable so annotations can be saved later
            var resourceValues = URLResourceValues()
            resourceValues.isUserImmutable = false
            var mutableURL = finalURL
            try? mutableURL.setResourceValues(resourceValues)
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: finalURL.path)
        } catch {
            throw VaultError.copyFileFailed
        }

        guard let pdf = PDFDocument(url: finalURL) else {
            try? fm.removeItem(at: finalURL)
            throw VaultError.copyFileFailed
        }

        let title = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
            ?? finalURL.deletingPathExtension().lastPathComponent

        let relativePath = finalURL.lastPathComponent

        return PDFDocumentRecord(
            filename: finalURL.lastPathComponent,
            title: title,
            pageCount: pdf.pageCount,
            relativePath: relativePath,
            vault: vault
        )
    }

    func deletePDF(record: PDFDocumentRecord) async throws {
        guard let url = record.fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func deleteVault(vault: Vault) async throws {
        try? FileManager.default.removeItem(at: vault.url)
    }

    // MARK: - Folder Management

    func createFolder(named name: String, in vault: Vault, parent: Folder? = nil) async throws -> Folder {
        let fm = FileManager.default
        let baseURL: URL
        if let parent = parent, let url = parent.url {
            baseURL = url
        } else {
            baseURL = vault.url
        }

        var targetURL = baseURL.appendingPathComponent(name, isDirectory: true)
        var counter = 1
        let originalName = name
        while fm.fileExists(atPath: targetURL.path) {
            targetURL = baseURL.appendingPathComponent("\(originalName)_\(counter)", isDirectory: true)
            counter += 1
        }

        try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)

        let relativePath = String(targetURL.path.dropFirst(vault.url.path.count + 1))
        return Folder(name: targetURL.lastPathComponent, relativePath: relativePath, vault: vault, parent: parent)
    }

    func movePDF(record: PDFDocumentRecord, to folder: Folder?) async throws {
        guard let vault = record.vault else { return }
        let fm = FileManager.default
        guard let sourceURL = record.fileURL else { return }

        let destinationDir: URL
        if let folder = folder, let url = folder.url {
            destinationDir = url
        } else {
            destinationDir = vault.url
        }

        var destinationURL = destinationDir.appendingPathComponent(sourceURL.lastPathComponent)
        var counter = 1
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        while fm.fileExists(atPath: destinationURL.path) {
            destinationURL = destinationDir.appendingPathComponent("\(baseName)_\(counter).\(ext)")
            counter += 1
        }

        do {
            try fm.moveItem(at: sourceURL, to: destinationURL)
        } catch {
            throw VaultError.moveFileFailed
        }

        let relativePath = String(destinationURL.path.dropFirst(vault.url.path.count + 1))
        record.relativePath = relativePath
        record.folder = folder
    }

    func renamePDF(record: PDFDocumentRecord, to newTitle: String) async throws {
        guard let vault = record.vault else { return }
        let fm = FileManager.default
        guard let sourceURL = record.fileURL else { return }

        let ext = sourceURL.pathExtension
        let newFilename = ext.isEmpty ? newTitle : "\(newTitle).\(ext)"
        let baseURL = sourceURL.deletingLastPathComponent()
        var destinationURL = baseURL.appendingPathComponent(newFilename)

        var counter = 1
        let baseName = newTitle
        while fm.fileExists(atPath: destinationURL.path) {
            let numberedName = "\(baseName)_\(counter)"
            destinationURL = baseURL.appendingPathComponent(ext.isEmpty ? numberedName : "\(numberedName).\(ext)")
            counter += 1
        }

        do {
            try fm.moveItem(at: sourceURL, to: destinationURL)
        } catch {
            throw VaultError.moveFileFailed
        }

        let relativePath = String(destinationURL.path.dropFirst(vault.url.path.count + 1))
        record.filename = destinationURL.lastPathComponent
        record.title = newTitle
        record.relativePath = relativePath
    }
}
