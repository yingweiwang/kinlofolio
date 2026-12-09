import SwiftUI
import UIKit

struct TinodeConversationPreview: View {
    let messages: [PairedChatMessage]
    let peerReadThrough: Int
    let senderName: (PairedChatMessage) -> String
    let pinnedMessageID: String?
    let onTogglePin: (PairedChatMessage) -> Void
    let onReply: (PairedChatMessage) -> Void
    let onForward: (PairedChatMessage) -> Void
    let onRecall: (PairedChatMessage) -> Void
    let canRecall: (PairedChatMessage) -> Bool
    let onDelete: (PairedChatMessage) -> Void
    @Environment(\.calendar) private var calendar
    @State private var openedPhoto: Photo?

    private struct Photo: Identifiable {
        let id: String
        let image: UIImage
    }

    var body: some View {
        LazyVStack(spacing: 3) {
            ForEach(messages.indices, id: \.self) { index in
                let message = messages[index]
                let startsDay = index == 0 || !sameDay(messages[index - 1].relayTimestamp, message.relayTimestamp)
                let continuesPrevious = !startsDay && sameSender(messages[index - 1], message)
                let continuesNext = index + 1 < messages.count
                    && sameDay(message.relayTimestamp, messages[index + 1].relayTimestamp)
                    && sameSender(message, messages[index + 1])
                if startsDay, let date = message.relayTimestamp {
                    dayHeader(date)
                        .padding(.top, index == 0 ? 0 : 9)
                        .padding(.bottom, 4)
                }
                bubble(message, style: bubbleStyle(previous: continuesPrevious, next: continuesNext))
                    .padding(.top, index > 0 && !continuesPrevious ? 6 : 0)
                    .id(message.displayID)
            }
        }
        .sheet(item: $openedPhoto) { photo in
            NavigationStack {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: photo.image)
                        .resizable().scaledToFit()
                        .containerRelativeFrame(.horizontal) { width, _ in width }
                        .accessibilityLabel("Decrypted chat photo")
                }
                .navigationTitle("Photo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { openedPhoto = nil } }
            }
        }
    }

    private func sameDay(_ first: Date?, _ second: Date?) -> Bool {
        guard let first, let second else { return first == nil && second == nil }
        return calendar.isDate(first, inSameDayAs: second)
    }

    private func dayHeader(_ date: Date) -> some View {
        Group {
            if calendar.isDateInToday(date) {
                Text("Today")
            } else if calendar.isDateInYesterday(date) {
                Text("Yesterday")
            } else {
                Text(date, format: .dateTime.month(.abbreviated).day().year())
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(.isHeader)
    }

    private func sameSender(_ first: PairedChatMessage, _ second: PairedChatMessage) -> Bool {
        first.outgoing == second.outgoing && first.senderDeviceID == second.senderDeviceID
    }

    private func bubbleStyle(previous: Bool, next: Bool) -> MessageBubbleDecorator.Style {
        switch (previous, next) {
        case (false, false): .single
        case (false, true): .first
        case (true, true): .middle
        case (true, false): .last
        }
    }

    @ViewBuilder
    private func messageText(_ text: String) -> some View {
        if text.hasPrefix("> "), let split = text.range(of: "\n\n") {
            VStack(alignment: .leading, spacing: 4) {
                Text(text[text.index(text.startIndex, offsetBy: 2)..<split.lowerBound])
                    .font(.caption.weight(.semibold))
                    .opacity(0.83)
                Text(text[split.upperBound...])
            }
        } else {
            Text(text)
        }
    }

    private func bubble(_ message: PairedChatMessage, style: MessageBubbleDecorator.Style) -> some View {
        let bubble = TinodeBubbleShape(incoming: !message.outgoing, style: style)
        let sender = senderName(message)
        return VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 3) {
            if !message.outgoing {
                Text(sender)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            if let photo = message.photo, let image = UIImage(data: photo) {
                Button {
                    openedPhoto = Photo(id: message.displayID, image: image)
                } label: {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open photo from \(sender)")
            } else {
                messageText(message.text)
                    .textSelection(.enabled)
            }
            if message.relayTimestamp != nil || message.outgoing {
                HStack(spacing: 4) {
                    if let date = message.relayTimestamp { Text(date, style: .time) }
                    if let status = message.deliveryStatus(peerReadThrough: peerReadThrough) {
                        MessageDeliveryIndicator(status: status)
                    }
                }
                .font(.caption2)
                .foregroundStyle(message.outgoing ? Color.secondary : .white.opacity(0.86))
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 8)
        .contextMenu {
            ChatMessageMenu(message: message, isPinned: pinnedMessageID == message.displayID,
                            onTogglePin: onTogglePin, onReply: onReply, onForward: onForward,
                            onRecall: canRecall(message) ? onRecall : nil, onDelete: onDelete)
        }
        .frame(minHeight: 36)
        .foregroundStyle(message.outgoing ? Color.primary : .white)
        .background(message.outgoing ? Color(uiColor: .secondarySystemFill) :
                        Color(red: 0.12, green: 0.43, blue: 0.27), in: bubble)
        .padding(message.outgoing ? .leading : .trailing, 44)
        .frame(maxWidth: .infinity, alignment: message.outgoing ? .trailing : .leading)
    }
}

enum MessageDeliveryStatus {
    case sent, read
}

extension PairedChatMessage {
    func deliveryStatus(peerReadThrough: Int) -> MessageDeliveryStatus? {
        guard outgoing, let relaySequence else { return nil }
        return relaySequence <= peerReadThrough ? .read : .sent
    }
}

struct MessageDeliveryIndicator: View {
    let status: MessageDeliveryStatus

    var body: some View {
        Image(systemName: status == .read ? "checkmark.circle.fill" : "checkmark")
            .foregroundStyle(status == .read ? Color.accentColor : .secondary)
            .accessibilityLabel(status == .read ? "Read" : "Sent to relay")
    }
}

private struct TinodeBubbleShape: Shape {
    let incoming: Bool
    let style: MessageBubbleDecorator.Style

    func path(in rect: CGRect) -> Path {
        if rect.width < 44 || rect.height < 34 {
            return RoundedRectangle(cornerRadius: 15).path(in: rect)
        }
        return Path(MessageBubbleDecorator.draw(rect, isIncoming: incoming, style: style).cgPath)
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
