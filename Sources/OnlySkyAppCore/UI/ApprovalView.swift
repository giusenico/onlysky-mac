// OnlySkyAppCore — what the approval panel shows (the window, its keys and its place are the app's
// `ApprovalPanelController`; the rules are `ApprovalModel`'s). «Invia» or «Conferma»: only a real click on it approves. «Annulla» only says no.
//
// • An action's confirmation: the action in words, its element, the gate's reason, where it lands. A `type`
//   shows its whole text in a scrollable monospaced box (`TypedTextBox`) with its length: when it does not fit,
//   «Scorri per leggere tutto» shows, and the button is refused until the end has been in view.
// • The planner's own request: the control on screen, large, and under it the model's words, marked
//   «Descrizione di OnlySky»; with no control, the description and that a risky action is asked again.
// • A folder for a background task: which one, and what is done there.
//
// The look keeps the two sources apart: what the system knows (the control or the action, and where it lands) is in a
// raised card, right under the app's own row; the model's words are outside it, grey, behind a bar. The button is dimmed
// until it counts; «Annulla», which Esc does too, always does.
//
// The rows never scroll, and nothing from the screen or the model is ever read as markup or a link.
import AppKit
import OnlySkyContract
import SwiftUI

/// The app the request is about, as the system knows it (icon, bundle id) when it matches the request.
public struct ApprovalAppIdentity {
    public var icon: NSImage?
    public var bundleID: String?

    public init(icon: NSImage? = nil, bundleID: String? = nil) {
        self.icon = icon
        self.bundleID = bundleID
    }
}

public struct ApprovalView: View {
    public static let width: CGFloat = 492
    static let horizontalPadding: CGFloat = 22
    static let cardPadding: CGFloat = 14
    /// The band at the top (under the hidden title bar) where «Clicca qui per usare Esc» shows.
    static let bannerHeight: CGFloat = 36
    /// Room between «Conferma» and «Annulla»: one is never hit for the other.
    static let buttonGap: CGFloat = 24
    /// The typed text's box, inside the card.
    static var textBoxWidth: CGFloat { width - 2 * horizontalPadding - 2 * cardPadding }
    /// Lines of a text that comes from the screen or the model (a control's name, the planner's summary).
    static let untrustedLines = 2

    let prompt: ApprovalPrompt?
    let identity: ApprovalAppIdentity
    /// A dashed highlight is on the screen where the action lands.
    let isLocated: Bool
    /// The typed-text box's height, decided by the controller (`ApprovalLayout.sizing`).
    let textBoxHeight: CGFloat
    @ObservedObject var model: ApprovalModel

    public init(prompt: ApprovalPrompt?, identity: ApprovalAppIdentity, isLocated: Bool, textBoxHeight: CGFloat, model: ApprovalModel) {
        self.prompt = prompt
        self.identity = identity
        self.isLocated = isLocated
        self.textBoxHeight = textBoxHeight
        self.model = model
    }

    /// The typed text's whole height in this panel's box (`ApprovalLayout.sizing` decides how much shows).
    public static func naturalTextHeight(of text: String) -> CGFloat {
        TypedTextScrollView.naturalHeight(of: text, boxWidth: textBoxWidth)
    }

    public var body: some View {
        Group {
            if let prompt {
                content(prompt)
            } else {
                Color.clear.frame(height: 10)
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func content(_ prompt: ApprovalPrompt) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Always laid out (so the panel's size never changes), shown only when the panel is not key.
            Label(ApprovalModel.clickToFocusText, systemImage: "cursorarrow.click")
                .font(SkyType.heading)
                .foregroundStyle(SkyColor.accent)
                .opacity(model.needsClickToFocus ? 1 : 0)
                .frame(maxWidth: .infinity, minHeight: Self.bannerHeight, maxHeight: Self.bannerHeight)
            VStack(alignment: .leading, spacing: SkySpace.m) {
                appRow(prompt)
                Text(verbatim: prompt.headingText)
                    .font(SkyType.heading)
                    .foregroundStyle(SkyColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let summary = prompt.plannerSummary {
                    plannerSection(prompt, summary)
                    if let sent = prompt.typedText { typedSection(prompt, sent) }
                } else if prompt.kind == .memory, let lines = prompt.typedText {
                    typedSection(prompt, lines).skyCard(padding: Self.cardPadding)
                } else if let terms = prompt.folderTerms {
                    folderSection(terms)
                } else {
                    actionSection(prompt)
                }
            }
            .padding(.horizontal, Self.horizontalPadding)
            // Also always laid out: a click or an Esc that did not come from the Mac's own mouse, trackpad or keyboard.
            Label(model.untrustedNotice ?? ApprovalModel.untrustedKeyText, systemImage: "exclamationmark.triangle.fill")
                .font(SkyType.captionStrong)
                .foregroundStyle(SkyColor.error)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(model.untrustedNotice == nil ? 0 : 1)
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, SkySpace.s + SkySpace.hair)
            footer(prompt)
        }
    }

    // MARK: - The buttons

    private func footer(_ prompt: ApprovalPrompt) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.s) {
            buttonsRow(prompt)
            // One line either way: the panel never changes its height while it is read.
            Text(verbatim: model.footText)
                .font(SkyType.caption)
                .foregroundStyle(model.heard == nil ? SkyColor.secondary : SkyColor.text)
                .lineLimit(1)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.top, SkySpace.m + SkySpace.hair)
        .padding(.bottom, SkySpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SkyColor.text.opacity(0.045))
        .overlay(alignment: .top) { Rectangle().fill(SkyColor.text.opacity(SkyOpacity.hairline)).frame(height: 1) }
    }

    func buttonsRow(_ prompt: ApprovalPrompt) -> some View {
        // The gap is between the buttons only: around the countdown it would push it onto two lines.
        HStack(spacing: 0) {
            ApprovalButtonView(button: .approve, title: prompt.approveTitle, model: model)
                .padding(.trailing, Self.buttonGap)
            ApprovalButtonView(button: .cancel, title: ApprovalModel.cancelTitle, model: model)
            Spacer(minLength: SkySpace.m)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Self.remaining(until: prompt.deadline, now: context.date)
                HStack(spacing: SkySpace.s) {
                    CountdownRing(fraction: Double(seconds) / ApprovalModel.timeout)
                        .accessibilityHidden(true)
                    Text(tr("si chiude tra \(seconds) s", "closes in \(seconds) s"))
                        .font(SkyType.body)
                        .monospacedDigit()
                        .foregroundStyle(SkyColor.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - What is approved

    /// The gate's request: the action in words, the typed text, its element, the reason, where it lands.
    private func actionSection(_ prompt: ApprovalPrompt) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.s) {
            Text(verbatim: prompt.actionText)
                .font(SkyType.approvalSubject)
                .foregroundStyle(SkyColor.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .clipped()
            if let typed = prompt.typedText {
                typedSection(prompt, typed)
            }
            if let note = prompt.sendNote { self.note(note, warns: prompt.isSentUnseen) }
            if let target = prompt.targetText {
                Text(verbatim: target)
                    .font(SkyType.body)
                    .foregroundStyle(SkyColor.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .clipped()
            }
            Text(verbatim: prompt.reasonText)
                .font(SkyType.body)
                .foregroundStyle(SkyColor.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .clipped()
            locationRow(prompt)
        }
        .skyCard(padding: Self.cardPadding)
    }

    /// What a background task does in the folder the heading names. No place on the screen: nothing is clicked there.
    private func folderSection(_ terms: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SkySpace.s) {
            Image(systemName: "folder").foregroundStyle(SkyColor.secondary).accessibilityHidden(true)
            Text(verbatim: terms).foregroundStyle(SkyColor.text).fixedSize(horizontal: false, vertical: true)
        }
        .font(SkyType.body)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skyCard(padding: Self.cardPadding)
    }

    /// The planner's own request. The control found on screen is the large text, under its own caption, in the card
    /// with where it is; the model's summary is smaller, grey and set off by a bar, under «Descrizione di OnlySky»,
    /// so it cannot pass for the control's name. Both come from outside: plain text (`verbatim`: never markup or
    /// links), at most two lines each. VoiceOver reads the control, then the description, as one element.
    private func plannerSection(_ prompt: ApprovalPrompt, _ summary: String) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.m + SkySpace.hair) {
            if let control = prompt.controlText {
                VStack(alignment: .leading, spacing: SkySpace.s) {
                    VStack(alignment: .leading, spacing: SkySpace.hair) {
                        caption(ApprovalPrompt.controlCaption)
                        untrusted(control, font: SkyType.approvalSubject, color: SkyColor.text)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: prompt.voiceOverText ?? summary))
                    if let note = prompt.gateText {
                        Text(verbatim: note)
                            .font(SkyType.body)
                            .foregroundStyle(SkyColor.warning)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .clipped()
                            .accessibilityHidden(true)
                    }
                    // Only a bound request has a control, and it always has one.
                    locationRow(prompt)
                }
                .skyCard(padding: Self.cardPadding)
            }
            VStack(alignment: .leading, spacing: SkySpace.s) {
                VStack(alignment: .leading, spacing: SkySpace.hair) {
                    caption(ApprovalPrompt.descriptionCaption)
                    untrusted(summary, font: SkyType.body, color: prompt.controlText == nil ? SkyColor.text : SkyColor.secondary)
                }
                .padding(.leading, SkySpace.m)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(SkyColor.secondary.opacity(0.5)).frame(width: 3)
                }
                if let note = prompt.askedAgainText ?? prompt.sendNote { self.note(note, warns: prompt.isSentUnseen) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: prompt.voiceOverText ?? summary))
            // With a control, it has been read already, before where it is.
            .accessibilityHidden(prompt.controlText != nil)
        }
        .padding(.leading, prompt.controlText == nil ? SkySpace.hair : 0)
    }

    private func note(_ text: String, warns: Bool) -> some View {
        Text(verbatim: text)
            .font(SkyType.body)
            .foregroundStyle(warns ? SkyColor.warning : SkyColor.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(SkyType.caption)
            .foregroundStyle(SkyColor.secondary)
    }

    private func untrusted(_ text: String, font: Font, color: Color) -> some View {
        Text(verbatim: text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(Self.untrustedLines)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
            .clipped()
    }

    /// The whole typed text: a header with its length, the box (the only part that scrolls), and one line
    /// always laid out under it for «Scorri per leggere tutto» or, after a refused click, what to do.
    private func typedSection(_ prompt: ApprovalPrompt, _ typed: String) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(prompt.boxHeader)
                    .font(SkyType.heading)
                    .foregroundStyle(SkyColor.text)
                Spacer()
                Text(prompt.typedCountText ?? "")
                    .font(SkyType.body)
                    .monospacedDigit()
                    .foregroundStyle(SkyColor.secondary)
            }
            TypedTextBox(promptID: prompt.id, text: typed, header: prompt.boxHeader, scrollRequest: model.scrollRequest, model: model)
                .frame(height: textBoxHeight)
            ZStack(alignment: .leading) {
                Label(ApprovalModel.scrollToReadText, systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(SkyColor.warning)
                    .opacity(model.needsScrollToEnd && !model.mustScrollNotice ? 1 : 0)
                Label(ApprovalModel.mustScrollText, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(SkyColor.error)
                    .opacity(model.mustScrollNotice ? 1 : 0)
            }
            .font(SkyType.captionStrong)
            .lineLimit(1)
        }
    }

    /// Where the action lands: the icon in the highlight's amber (text in the normal colour, for contrast).
    private func locationRow(_ prompt: ApprovalPrompt) -> some View {
        HStack(spacing: SkySpace.s) {
            if isLocated {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color(nsColor: RingDisplay.amber), style: StrokeStyle(lineWidth: 2, dash: [3.4, 2.2]))
                    .frame(width: 16, height: 12)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "questionmark.square.dashed").foregroundStyle(SkyColor.secondary)
            }
            Text(prompt.locationText(highlighted: isLocated))
                .foregroundStyle(isLocated ? SkyColor.text : SkyColor.secondary)
                .lineLimit(1)
        }
        .font(SkyType.body)
    }

    // MARK: - The app

    /// Always first, with the app's icon on a tinted background: text from a label (quoted, under its own
    /// caption or inside "Elemento: «…»") cannot look like it.
    private func appRow(_ prompt: ApprovalPrompt) -> some View {
        let shape = RoundedRectangle(cornerRadius: SkyRadius.card, style: .continuous)
        return HStack(spacing: SkySpace.m) {
            Group {
                if let icon = identity.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().foregroundStyle(SkyColor.secondary)
                }
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: prompt.appName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SkyColor.text)
                    .lineLimit(1)
                    .clipped()
                Text(verbatim: identity.bundleID ?? "app")
                    .font(SkyType.bundleID)
                    .foregroundStyle(SkyColor.secondary)
                    .lineLimit(1)
                    .clipped()
            }
            Spacer(minLength: 0)
            SkyOrb(mark: .awaiting, size: 28)
        }
        .padding(.horizontal, SkySpace.m)
        .padding(.vertical, SkySpace.s + SkySpace.hair)
        .background(SkyHour.sunset.colors[2].opacity(0.16), in: shape)
        .overlay(shape.strokeBorder(SkyHour.sunset.light.opacity(0.4), lineWidth: 1))
    }

    static func remaining(until deadline: Date, now: Date) -> Int {
        max(0, Int(deadline.timeIntervalSince(now).rounded(.up)))
    }
}

/// The time left, emptying clockwise. The words beside it say the same.
private struct CountdownRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(SkyColor.text.opacity(0.15), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(SkyHour.sunset.light, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
    }
}
