import Foundation

final class CaptureViewModel: ObservableObject {
    @Published var pinned = false
    @Published var text: String = ""
    @Published var errorMessage: String?
    @Published var toastMessage: String?
    @Published var pastedImagePaths: [String] = []
    @Published var pastedImageMarkdowns: [String] = []
    @Published var previewImagePath: String?
    @Published var currentDate: Date = Date()
    @Published var isSending: Bool = false
    @Published var lastSavedURL: URL?

    func resetInput() {
        text = ""
        pastedImagePaths = []
        pastedImageMarkdowns = []
        previewImagePath = nil
    }

    func syncThumbnailsWithText(_ newText: String) {
        guard !pastedImageMarkdowns.isEmpty else { return }
        var indicesToRemove: [Int] = []
        for (index, markdown) in pastedImageMarkdowns.enumerated() {
            if !newText.contains(markdown) {
                indicesToRemove.append(index)
            }
        }
        guard !indicesToRemove.isEmpty else { return }
        for index in indicesToRemove.reversed() {
            pastedImagePaths.remove(at: index)
            pastedImageMarkdowns.remove(at: index)
        }
    }

    func beginSendAnimation(completion: @escaping () -> Void) {
        isSending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.isSending = false
            completion()
        }
    }

    func showToast(_ message: String, duration: TimeInterval = 1.5) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }
}
