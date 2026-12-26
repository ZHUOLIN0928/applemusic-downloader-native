import Foundation
import Observation

public enum ToastStyle: Sendable, Equatable {
    case info
    case success
    case error
}

@MainActor
@Observable
public final class ToastStore {
    public var message: String?
    public var style: ToastStyle = .info
    public var isVisible: Bool { message != nil }
    public var isError: Bool { style == .error }
    public var isSuccess: Bool { style == .success }

    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ message: String, style: ToastStyle = .info, duration: Duration = .seconds(3)) {
        dismissTask?.cancel()
        self.message = message
        self.style = style
        dismissTask = Task { [weak self] in
            do {
                try await Task.sleep(for: duration)
                guard !Task.isCancelled else { return }
                self?.message = nil
            } catch {}
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        message = nil
    }
}
