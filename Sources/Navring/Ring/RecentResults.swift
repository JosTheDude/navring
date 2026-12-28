import Combine
import Foundation

@MainActor final class RecentResultsStore {
    struct Result: Identifiable {
        let id: UUID
        let title: String
        let urls: [URL]
        let date: Date
    }

    static let shared = RecentResultsStore()

    private(set) var results: [Result] = []
    private var centerCancellable: AnyCancellable?
    private var toastCancellables: [UUID: AnyCancellable] = [:]
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        centerCancellable = ToastCenter.shared.$toasts.sink { [weak self] toasts in
            self?.watch(toasts)
        }
    }

    private func watch(_ toasts: [Toast]) {
        let liveIDs = Set(toasts.map(\.id))
        toastCancellables = toastCancellables.filter { liveIDs.contains($0.key) }
        for toast in toasts where toastCancellables[toast.id] == nil {
            toastCancellables[toast.id] = toast.$state.sink { [weak self, weak toast] state in
                guard state == .done, let toast, !toast.urls.isEmpty else { return }
                self?.add(title: toast.title, urls: toast.urls)
            }
        }
    }

    private func add(title: String, urls: [URL]) {
        let paths = urls.map(\.path)
        results.removeAll { $0.urls.map(\.path) == paths }
        results.append(Result(id: UUID(), title: title, urls: urls, date: Date()))
        if results.count > 10 { results.removeFirst(results.count - 10) }
    }
}
