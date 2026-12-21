import Foundation

/// Identifies the running build tool, so its caches invalidate when the tool is
/// rebuilt or replaced, even at the same path.
///
/// `Plugins/MocksmithBuildPlugin/ExecutableIdentity.swift` is a symbolic link to
/// this file because build plugins cannot depend on package targets.
struct ExecutableIdentity: Codable, Equatable {
    let path: String
    let modificationDate: Date
    let size: UInt64
    let inode: UInt64

    static func current() -> Self? {
        let executable = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
            .standardizedFileURL.resolvingSymlinksInPath()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: executable.path),
              let modificationDate = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? UInt64,
              let inode = attributes[.systemFileNumber] as? UInt64 else {
            return nil
        }
        return Self(path: executable.path, modificationDate: modificationDate, size: size, inode: inode)
    }
}
