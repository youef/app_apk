import Foundation
import OSLog

enum AppDiagnostics {
    enum Operation: String {
        case catalogRefresh
        case sessionRestore
        case sessionSignIn
        case accountRefresh
        case accountDeletion
        case playbackRecovery
        case audioSession
    }

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.youef.alezz.tv",
        category: "app"
    )

    static func record(_ error: Error, operation: Operation) {
        let code = (error as NSError).code
        let errorType = String(describing: type(of: error))
        logger.error(
            "\(operation.rawValue, privacy: .public) failed [\(errorType, privacy: .public), code=\(code, privacy: .public)]"
        )
    }
}
