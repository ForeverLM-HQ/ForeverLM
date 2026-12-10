import SwiftUI

/// The Board from the wrist: the day's cards first, as the Board's Today lens
/// picks them, then each column to look through. A card opens to its notes
/// and the statuses it can move to; the move is written on the iPhone.
struct WatchBoardView: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        List {
            if let error = store.commandError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            if let board = store.day.board {
                let today = board.today()
                Section("Today") {
                    if today.isEmpty {
                        Text("Nothing in progress or due today.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(today) { card in
                        NavigationLink(value: WatchRoute.boardCard(card.cardID)) {
                            WatchBoardCardRow(card: card)
                        }
                    }
                }
                Section("Columns") {
                    ForEach(board.columns) { column in
                        NavigationLink(value: WatchRoute.boardColumn(column.id)) {
                            HStack {
                                Text(column.title).font(.headline).lineLimit(2)
                                Spacer()
                                Text((column.cards.count + column.more).formatted())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                Text(store.hasHeardFromPhone
                     ? "Your iPhone can’t read the Board yet. Turn on iCloud sync in ForeverLM on your iPhone."
                     : "Open ForeverLM on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Board")
    }
}

/// One column's cards, in the Board's order.
struct WatchBoardColumnView: View {
    @EnvironmentObject private var store: WatchStore
    let columnID: String

    var body: some View {
        let column = store.day.board?.columns.first { $0.id == columnID }
        List {
            if let column {
                if column.cards.isEmpty {
                    Text("No cards.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(column.cards) { card in
                    NavigationLink(value: WatchRoute.boardCard(card.cardID)) {
                        WatchBoardCardRow(card: card)
                    }
                }
                if column.more > 0 {
                    Text(column.more == 1 ? "1 more on your iPhone" : "\(column.more) more on your iPhone")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("This column is gone.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(column?.title ?? "Board")
    }
}

/// A card: its title, notes and due date, and a button for each status it
/// can move to.
struct WatchBoardCardView: View {
    @EnvironmentObject private var store: WatchStore
    let cardID: String

    var body: some View {
        let card = store.day.board?.cards.first { $0.cardID == cardID }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let card {
                    Label(Self.title(of: card.status), systemImage: Self.symbol(of: card.status))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(card.title).font(.headline)
                    if let due = card.dueAt {
                        Text(due, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                            .font(.footnote)
                            .foregroundStyle(card.isOverdue() ? .red : .secondary)
                    }
                    if let notes = card.notes {
                        Text(notes).font(.footnote)
                    }
                    if let error = store.commandError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    ForEach(Self.moves(for: card), id: \.self) { status in
                        Button {
                            store.send(.moveBoardCard(cardID: card.cardID, status: status))
                        } label: {
                            Label(Self.action(for: status), systemImage: Self.symbol(of: status))
                        }
                        .tint(status == .done ? .green : nil)
                        .disabled(store.isSending)
                    }
                } else {
                    Text("This card is no longer on the Board.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Card")
    }

    /// Done first for an open card, the way the Board's circle moves it on.
    private static func moves(for card: WatchBoardCard) -> [WatchBoardCard.Status] {
        switch card.status {
        case .todo: card.inList ? [.done, .doing] : [.doing, .done]
        case .doing: [.done, .todo]
        case .done: [.todo]
        }
    }

    private static func action(for status: WatchBoardCard.Status) -> String {
        switch status {
        case .todo: "Move to To Do"
        case .doing: "Start"
        case .done: "Done"
        }
    }

    static func title(of status: WatchBoardCard.Status) -> String {
        switch status {
        case .todo: "To do"
        case .doing: "In progress"
        case .done: "Done"
        }
    }

    static func symbol(of status: WatchBoardCard.Status) -> String {
        switch status {
        case .todo: "circle"
        case .doing: "circle.lefthalf.filled"
        case .done: "checkmark.circle.fill"
        }
    }
}

private struct WatchBoardCardRow: View {
    let card: WatchBoardCard

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: WatchBoardCardView.symbol(of: card.status))
                .foregroundStyle(card.status == .done ? .green : .secondary)
                .accessibilityLabel(WatchBoardCardView.title(of: card.status))
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .lineLimit(3)
                    .strikethrough(card.status == .done)
                if let due = card.dueAt, card.status != .done {
                    Text(due, format: .dateTime.month(.abbreviated).day())
                        .font(.footnote)
                        .foregroundStyle(card.isOverdue() ? .red : .secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
