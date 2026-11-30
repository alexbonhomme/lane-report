import Foundation

/// Best-effort credential reuse from tools already configured on this Mac:
/// `gh auth token` for GitHub, `git credential fill` for Forgejo.
enum CredentialSources {

    /// GitHub token from the `gh` CLI, if installed and authenticated.
    static func gitHubToken() -> String? {
        run(["/opt/homebrew/bin/gh", "auth", "token"])
            ?? run(["/usr/local/bin/gh", "auth", "token"])
    }

    /// Forgejo token from the git credential helper (osxkeychain) for `host`.
    static func forgejoToken(host: String) -> String? {
        let gitPaths = ["/usr/bin/git", "/usr/local/bin/git", "/opt/homebrew/bin/git"]
        for git in gitPaths where FileManager.default.isExecutableFile(atPath: git) {
            if let out = run([git, "credential", "fill"],
                             stdin: "protocol=https\nhost=\(host)\n\n"),
               let line = out.split(separator: "\n").first(where: { $0.hasPrefix("password=") }) {
                return String(line.dropFirst("password=".count))
            }
        }
        return nil
    }

    private static func run(_ args: [String], stdin: String? = nil) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: args[0])
        process.arguments = Array(args.dropFirst())
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        if let stdin {
            let inPipe = Pipe()
            process.standardInput = inPipe
            inPipe.fileHandleForWriting.write(Data(stdin.utf8))
            inPipe.fileHandleForWriting.closeFile()
        }
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let output = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(),
                            encoding: .utf8)
        let trimmed = output?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}
