import Foundation

final class CaptureViewModel: ObservableObject {
    @Published var pinned = false
    @Published var text: String = ""
    @Published var selectedSection: NoteSection
    @Published var errorMessage: String?
    @Published var toastMessage: String?
    @Published var pastedImagePaths: [String] = []
    @Published var pastedImageMarkdowns: [String] = []
    @Published var previewImagePath: String?
    @Published var currentDate: Date = Date()
    @Published var isSending: Bool = false
    @Published var lastSavedURL: URL?
    var lastSentText: String?

    init(selectedSection: NoteSection = NoteSection(index: 0, title: NoteSection.defaultTitles[0])) {
        self.selectedSection = selectedSection
    }

    func syncSelectedSection(with sections: [NoteSection]) {
        guard !sections.isEmpty else { return }
        let matched = sections.first { $0.index == selectedSection.index } ?? sections[0]
        if matched.index != selectedSection.index || matched.title != selectedSection.title {
            selectedSection = matched
        }
    }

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
