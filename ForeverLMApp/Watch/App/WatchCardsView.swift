import AVFoundation
import OSLog
import SwiftUI
import UIKit

/// Today's cards, with optional read-aloud and self-grading on the wrist.
struct WatchCardsView: View {
    let phoneReviewID: UUID?
    @EnvironmentObject private var store: WatchStore
    @ObservedObject private var speech = WatchCardSpeech.shared
    @State private var readingAloud: Bool
    @State private var shownBackOf: String? = Self.openingBack

    init(phoneReviewID: UUID? = nil) {
        self.phoneReviewID = phoneReviewID
        _readingAloud = State(initialValue: phoneReviewID != nil)
    }

    var body: some View {
        let card = store.cardsLeft.first
        Group {
            if let card {
                if readingAloud {
                    audioCardView(card)
                } else {
                    cardView(card)
                }
            } else {
                done
            }
        }
        .navigationTitle(title)
        .onChange(of: phoneReviewID, initial: true) { _, id in
            guard let id else { return }
            if let card {
                startReading(card)
            } else {
                store.finishReview(id)
            }
        }
        .onChange(of: card?.itemID) { _, _ in
            shownBackOf = nil
            if readingAloud, let card {
                speech.speak(card.prompt)
            } else if card == nil {
                stopReading()
                if let phoneReviewID { store.finishReview(phoneReviewID) }
            }
        }
        .onDisappear { stopReading() }
    }

    private static var openingBack: String? {
        #if DEBUG
        if WatchSample.revealsBack { return WatchStore.shared.cardsLeft.first?.itemID }
        #endif
        return nil
    }

    private var title: String {
        let left = store.cardsLeft.count
        return left == 0 ? "Cards" : "\(left) left"
    }

    @ViewBuilder
    private func cardView(_ card: WatchCard) -> some View {
        let isBackShown = shownBackOf == card.itemID
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    startReading(card)
                } label: {
                    Label("Read Aloud", systemImage: "speaker.wave.2")
                        .frame(maxWidth: .infinity)
                }
                faces(of: card, showsBack: isBackShown)
                if isBackShown {
                    gradeButtons(for: card)
                } else {
                    Button("Show Answer") {
                        withAnimation { shownBackOf = card.itemID }
                    }
                }
                gradeError
            }
        }
        .id(card.itemID)
    }

    private func audioCardView(_ card: WatchCard) -> some View {
        let isBackShown = shownBackOf == card.itemID
        return VStack(spacing: 4) {
            gradeButtons(for: card)
            HStack(spacing: 6) {
                audioButton("Replay Question", symbol: "arrow.counterclockwise") {
                    speech.speak(card.prompt)
                }
                audioButton(isBackShown ? "Replay Answer" : "Hear Answer", symbol: "text.bubble") {
                    shownBackOf = card.itemID
                    speech.speak(card.back)
                }
                audioButton("Stop Reading Aloud", symbol: "speaker.slash") { stopReading() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = speech.error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    gradeError
                    faces(of: card, showsBack: isBackShown)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
            }
            .id(card.itemID)
        }
    }

    @ViewBuilder
    private func faces(of card: WatchCard, showsBack: Bool) -> some View {
        pictures(card.frontPictures, itemID: card.itemID, hideMasks: showsBack)
        if let source = card.sourceTitle {
            Text(source)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        Text(card.prompt)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
        if showsBack {
            Divider()
            Text(card.back)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            pictures(card.backPictures, itemID: card.itemID, hideMasks: true)
            ForEach(card.why, id: \.self) { line in
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func pictures(_ pictures: [WatchCardPicture]?, itemID: String, hideMasks: Bool) -> some View {
        if let pictures {
            ForEach(pictures, id: \.self) { picture in
                WatchCardPictureView(picture: picture, itemID: itemID, showsAnswer: hideMasks)
            }
        }
    }

    private func audioButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(maxWidth: .infinity, minHeight: 28)
        }
        .accessibilityLabel(title)
    }

    private func gradeButtons(for card: WatchCard) -> some View {
        HStack(spacing: 8) {
            gradeButton("Forgot", symbol: "xmark", tint: .red) {
                store.grade(card, remembered: false)
            }
            gradeButton("Remembered", symbol: "checkmark", tint: .green) {
                store.grade(card, remembered: true)
            }
        }
    }

    @ViewBuilder
    private var gradeError: some View {
        if let error = store.gradeError {
            Text(error).font(.footnote).foregroundStyle(.red)
        }
    }

    private func gradeButton(_ title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
        }
        .tint(tint)
        .accessibilityLabel(title)
    }

    private var done: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text(store.hasHeardFromPhone ? "Done for today" : "Open ForeverLM on your iPhone to get today's cards.")
                .multilineTextAlignment(.center)
                .font(.footnote)
        }
    }

    private func stopReading() {
        readingAloud = false
        speech.stop()
    }

    private func startReading(_ card: WatchCard) {
        readingAloud = true
        shownBackOf = nil
        speech.speak(card.prompt)
    }
}

private struct WatchCardPictureView: View {
    @EnvironmentObject private var store: WatchStore
    let picture: WatchCardPicture
    let itemID: String
    let showsAnswer: Bool

    @State private var image: UIImage?
    @State private var error: String?
    @State private var retry = 0
    @State private var showsPicture = false

    var body: some View {
        Group {
            if let image {
                Button { showsPicture = true } label: {
                    face(image)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2)
                                .padding(5)
                                .background(.regularMaterial, in: Circle())
                                .padding(4)
                                .accessibilityHidden(true)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(picture.alt)
                .accessibilityHint("Opens the picture")
                .sheet(isPresented: $showsPicture) {
                    NavigationStack {
                        ScrollView {
                            face(image)
                                .accessibilityLabel(picture.alt)
                        }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showsPicture = false }
                            }
                        }
                    }
                }
            } else if let error {
                VStack(alignment: .leading, spacing: 4) {
                    Text(error).font(.footnote)
                    Button("Retry Picture") { retry += 1 }
                }
            } else {
                ProgressView().accessibilityLabel("Loading picture")
            }
        }
        .task(id: retry) {
            error = nil
            do {
                let data = try await store.picture(for: picture, itemID: itemID)
                guard !Task.isCancelled else { return }
                guard let decoded = UIImage(data: data) else { throw WatchStore.PictureError.unavailable }
                image = decoded
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func face(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay {
                if !showsAnswer {
                    GeometryReader { proxy in
                        ForEach(picture.masks.indices, id: \.self) { index in
                            let mask = picture.masks[index]
                            if mask.count == 4 {
                                Rectangle()
                                    .fill(.black)
                                    .frame(width: mask[2] * proxy.size.width, height: mask[3] * proxy.size.height)
                                    .position(x: (mask[0] + mask[2] / 2) * proxy.size.width,
                                              y: (mask[1] + mask[3] / 2) * proxy.size.height)
                            }
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
    }
}

@MainActor
private final class WatchCardSpeech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = WatchCardSpeech()

    @Published private(set) var error: String?

    nonisolated private static let logger = Logger(subsystem: "com.foreverlm.watch", category: "CardSpeech")
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var routeActive = false
    // Route changes are ordered even when a grade or replay arrives while the
    // system is still selecting an output. Only the latest utterance can play.
    private var routeWork: Task<Void, Never>?

    private override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    func speak(_ words: String) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            stop()
            error = "There’s no text to read on this side."
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        current = utterance
        synthesizer.stopSpeaking(at: .immediate)
        error = nil
        let previous = routeWork
        routeWork = Task {
            await previous?.value
            guard current === utterance else { return }
            do {
                if !routeActive {
                    try await Task.detached {
                        try AVAudioSession.sharedInstance().setCategory(
                            .playback, mode: .default, policy: .longFormAudio, options: []
                        )
                    }.value
                    guard current === utterance else { return }
                    try await AVAudioSession.sharedInstance().activate()
                    routeActive = true
                }
                guard current === utterance else { return }
                synthesizer.speak(utterance)
            } catch {
                guard current === utterance else { return }
                current = nil
                self.error = "Couldn’t play card audio. Check your audio output and try again."
                Self.logger.error("Card audio activation failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func stop() {
        current = nil
        error = nil
        synthesizer.stopSpeaking(at: .immediate)
        releaseRoute()
    }

    private func releaseRoute() {
        let previous = routeWork
        routeWork = Task {
            await previous?.value
            guard current == nil, routeActive else { return }
            routeActive = false
            await Task.detached {
                do {
                    try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                } catch {
                    Self.logger.error("Card audio deactivation failed: \(error.localizedDescription, privacy: .public)")
                }
            }.value
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance), interrupted: false)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance), interrupted: true)
    }

    private nonisolated func finish(_ identity: ObjectIdentifier, interrupted: Bool) {
        Task { @MainActor in
            guard let current, ObjectIdentifier(current) == identity else { return }
            self.current = nil
            if interrupted { error = "Card audio was interrupted." }
            releaseRoute()
        }
    }
}
