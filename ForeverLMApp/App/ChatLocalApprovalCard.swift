import SwiftUI

/// The card above the composer that holds a file change or a shell command
/// until the learner answers (`ChatLocalComputer.Approval`). It shows exactly
/// what will happen: the command and its folder, or the file with the lines
/// removed and added. Deny tells the chat no; Allow runs it once; the middle
/// button allows that kind of action for the rest of the chat.
struct ChatLocalApprovalCard: View {
    let approval: ChatLocalComputer.Approval
    let answer: (ChatLocalComputer.ApprovalAnswer) -> Void

    private var icon: String {
        switch approval.kind {
        case .shell: return "terminal"
        case .fileChange: return approval.title == "Edit a file" ? "pencil.line" : "doc.badge.plus"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .zoomedSystemFont(size: 12, weight: .semibold)
                    .foregroundStyle(.secondary)
                Text("Chat wants to \(approval.title.lowercased())")
                    .zoomedSystemFont(size: 13, weight: .semibold)
                Spacer(minLength: 0)
            }

            Text(approval.subject)
                .zoomedSystemFont(size: 12, design: .monospaced)
                .textSelection(.enabled)
                .lineLimit(approval.kind == .shell ? 8 : 2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(StudioDesign.Chat.trayFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let note = approval.note {
                Text(note)
                    .zoomedSystemFont(size: 11)
                    .foregroundStyle(.secondary)
            }

            if !approval.preview.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(approval.preview) { line in
                            previewRow(line)
                        }
                        if approval.previewOmitted > 0 {
                            Text("… \(approval.previewOmitted) more line\(approval.previewOmitted == 1 ? "" : "s")")
                                .zoomedSystemFont(size: 11)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
                .background(StudioDesign.Chat.trayFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Deny") { answer(.deny) }
                    .accessibilityIdentifier("mac.chatApproval.deny")
                Button(approval.kind.allowForChatLabel) { answer(.allowForChat) }
                    .accessibilityIdentifier("mac.chatApproval.allowForChat")
                Button("Allow") { answer(.allowOnce) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("mac.chatApproval.allow")
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioDesign.Chat.composerFill, in: RoundedRectangle(cornerRadius: StudioDesign.Chat.trayCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: StudioDesign.Chat.trayCornerRadius, style: .continuous)
                .strokeBorder(StudioDesign.Chat.composerHairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, StudioDesign.Chat.trayInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chat wants to \(approval.title.lowercased()): \(approval.subject)")
        .accessibilityIdentifier("mac.chatApproval")
    }

    private func previewRow(_ line: ChatLocalComputer.PreviewLine) -> some View {
        let sign: String
        let tint: Color
        switch line.mark {
        case .context: sign = " "; tint = .clear
        case .removed: sign = "-"; tint = .red
        case .added: sign = "+"; tint = .green
        }
        return HStack(alignment: .top, spacing: 6) {
            Text(sign)
                .foregroundStyle(tint == .clear ? Color.secondary : tint)
            Text(line.text.isEmpty ? " " : line.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .zoomedSystemFont(size: 11, design: .monospaced)
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .background(tint.opacity(0.12))
        .textSelection(.enabled)
    }
}
