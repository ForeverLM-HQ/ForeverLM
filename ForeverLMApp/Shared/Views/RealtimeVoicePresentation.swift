import Foundation
import SwiftUI

/// Offer on launch and after returning from the background. The shared check
/// keeps restored windows from presenting the same prompt at once.
@MainActor
struct RealtimeVoiceResumePrompt: ViewModifier {
    private static var didCheck = false
    private let isReady: Bool
    private let resume: @MainActor (RealtimeVoiceResume) async -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var pending: RealtimeVoiceResume?
    @State private var isPresented = false

    init(isReady: Bool, resume: @escaping @MainActor (RealtimeVoiceResume) async -> Void) {
        self.isReady = isReady
        self.resume = resume
    }

    func body(content: Content) -> some View {
        content
            .task(id: isReady) {
                offerIfReady()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { Self.didCheck = false }
                if phase == .active { offerIfReady() }
            }
            .alert("Resume voice conversation?", isPresented: $isPresented, presenting: pending) { conversation in
                Button("Resume") { Task { await resume(conversation) } }
                Button("Skip", role: .cancel) { RealtimeVoiceResume.pending = nil }
            }
    }

    private func offerIfReady() {
        guard isReady, scenePhase == .active, !Self.didCheck else { return }
        Self.didCheck = true
        pending = RealtimeVoiceResume.pending
        isPresented = pending != nil
    }
}

extension RealtimeVoiceController {
    /// Voice mode on the shared voice screen (`VoiceSessionSurface`), on the Mac
    /// and the iPhone alike. `context` is the source card under the mark.
    func presentationState(context: VoiceContextItem?) -> VoiceSessionPresentationState {
        let surfacePhase: VoiceSessionPhase
        switch phase {
        case .idle: surfacePhase = .idle
        case .connecting, .reconnecting: surfacePhase = .connecting
        case .live: surfacePhase = .live
        case .ending: surfacePhase = .ending
        case .failed: surfacePhase = .failed
        }
        return VoiceSessionPresentationState(
            phase: surfacePhase,
            statusText: statusText,
            headerTitle: title ?? "Voice",
            headerSystemImage: {
                switch opening {
                case .talk: return "waveform"
                case .quiz: return "questionmark.bubble"
                case .gym: return "figure.strengthtraining.traditional"
                case .explain: return "person.bubble"
                }
            }(),
            contextItems: context.map { [$0] } ?? [],
            isMicrophoneMuted: isMicrophoneMuted,
            microphoneLevel: microphoneLevel,
            terminalErrorMessage: phase == .failed ? errorMessage : nil,
            inlineErrorMessage: phase == .failed ? nil : errorMessage,
            isTutorWorking: isTutorWorking
        )
    }
}
