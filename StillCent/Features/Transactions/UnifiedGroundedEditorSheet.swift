import Foundation
import SwiftData
import SwiftUI

private enum EditorInputFocus: Hashable {
    case merchant
    case amount
    case newAccountName
    case newAccountBank
    case newAccountSuffix
}

struct UnifiedGroundedEditorSheet: View {
    enum EntryPoint {
        case review(reviewCase: SmsReviewCase, sourceAlert: InboxAlert?, onFinished: () -> Void)
        case edit(transaction: Transaction, sourceAlert: InboxAlert?, onCancel: () -> Void, onSaved: () -> Void)
    }

    let entryPoint: EntryPoint
    var isEmbeddedInNavigationStack = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]
    @FocusState private var focusedInput: EditorInputFocus?

    @State private var reviewDetails: SmsReviewDetails?
    @State private var loadedAlert: InboxAlert?
    @State private var draft: GroundedEditorDraft?
    @State private var loading = true
    @State private var saving = false
    @State private var dismissedMergeBanner = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isEmbeddedInNavigationStack {
                editorContent
            } else {
                NavigationStack {
                    editorContent
                }
            }
        }
        .sensitiveSceneCover()
        .accessibilityIdentifier("unified-grounded-editor-sheet")
    }

    private var editorContent: some View {
        Group {
            if loading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading alert…")
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let draft {
                editorScrollBody(draft)
            } else {
                unavailableReviewBody
            }
        }
        .directionBCanvas()
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isEmbeddedInNavigationStack || isEditMode {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        handleCancel()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("grounded-editor-close-button")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedInput = nil
                }
                .font(DirectionBFont.caption.weight(.semibold))
                .foregroundStyle(DirectionBColor.vermilion)
            }
        }
        .task {
            await loadInitialState()
        }
        .alert(
            "Could Not Save",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var isEditMode: Bool {
        if case .edit = entryPoint { return true }
        return false
    }

    private var navigationTitleText: String {
        switch entryPoint {
        case .review:
            return "Confirm Transaction"
        case .edit(let transaction, _, _, _):
            return transaction.reviewState == .needsReview ? "Confirm Transaction" : "Edit Transaction"
        }
    }

    private var isConfirmMode: Bool {
        switch entryPoint {
        case .review:
            return true
        case .edit(let transaction, _, _, _):
            return transaction.reviewState == .needsReview
        }
    }

    private var resolvedSourceAlert: InboxAlert? {
        switch entryPoint {
        case .review(_, let sourceAlert, _):
            sourceAlert ?? loadedAlert
        case .edit(_, let sourceAlert, _, _):
            sourceAlert ?? loadedAlert
        }
    }

    private var headerContextLine: String {
        let sender = resolvedSourceAlert?.sender.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let timestampText: String = {
            switch entryPoint {
            case .review(_, _, _):
                let fallbackDate = resolvedSourceAlert?.receivedAt ?? .now
                let date = reviewDetails?.retainedEvidence.receiptTimestamp ?? fallbackDate
                return date.formatted(date: .abbreviated, time: .shortened)
            case .edit(let transaction, _, _, _):
                return transaction.occurredAt.formatted(date: .abbreviated, time: .shortened)
            }
        }()
        return !sender.isEmpty && !isEditMode ? "\(sender) · \(timestampText)" : timestampText
    }

    private func editorScrollBody(_ currentDraft: GroundedEditorDraft) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                contextBanner(hasSourceTokens: currentDraft.hasSourceTokens)
                if let details = reviewDetails,
                    !details.duplicateMatches.isEmpty,
                    !dismissedMergeBanner,
                    details.duplicateStatus == "possible_delayed_duplicate"
                        || details.duplicateStatus == "possible_duplicate"
                {
                    duplicateMergeBanner(details: details)
                }
                fieldSelectorSection(currentDraft)
                if currentDraft.hasSourceTokens {
                    sourceWordChipsSection(currentDraft)
                }
                manualFallbackSection(currentDraft)
                footerActions(currentDraft)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func contextBanner(hasSourceTokens: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(isConfirmMode ? "QUICK CHECK" : "EDIT TRANSACTION")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(isConfirmMode ? DirectionBColor.vermilion : DirectionBColor.inkMuted)

                Spacer(minLength: 8)

                Text(headerContextLine)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }

            if case .review = entryPoint {
                Text(reviewReasonSummary)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let resolvedSourceAlert {
                    NavigationLink {
                        AlertProcessingDetailView(alert: resolvedSourceAlert, showReviewLink: false)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Processing details")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .accessibilityIdentifier("open-processing-details")
                }
            } else if case .edit(let transaction, _, _, _) = entryPoint {
                if transaction.reviewState == .needsReview {
                    Text(transaction.ownerReviewReason)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(
                        hasSourceTokens
                            ? "Select a detail below, then tap words in the alert or type a custom value."
                            : "Update the details below to edit this saved transaction."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBRecessed(cornerRadius: DirectionBRadius.row)
    }

    private var reviewReasonSummary: String {
        guard let details = reviewDetails else { return "Double-check the details below before saving to your ledger." }
        if details.duplicateStatus == "possible_delayed_duplicate" {
            return "Matches a recent transaction from another source — merge them or save separately."
        }
        if details.duplicateStatus == "possible_duplicate"
            || details.reasonCodes.contains("duplicate_possible")
        {
            return "Matches a transaction saved within the last 5 minutes."
        }
        if let firstCode = details.reasonCodes.first {
            return AlertProcessingDiagnostics.presentation(for: firstCode).title
        }
        return "Double-check the details below before saving to your ledger."
    }

    @ViewBuilder
    private func duplicateMergeBanner(details: SmsReviewDetails) -> some View {
        if let match = details.duplicateMatches.first {
            let formattedAmount = CurrencyFormatter.string(
                minorUnits: match.amountMinorUnits,
                currencyCode: match.currencyCode
            )
            let timeText = match.occurredAt.formatted(date: .omitted, time: .shortened)
            let isDelayed = details.duplicateStatus == "possible_delayed_duplicate"

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.merge")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DirectionBColor.amber)
                    Text(isDelayed ? "POSSIBLE DELAYED MATCH" : "POSSIBLE DUPLICATE MATCH")
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(DirectionBColor.amber)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(formattedAmount) · \(match.merchant)")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(
                        "\(timeText) · \(match.accountLabel ?? "Unassigned")"
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                }

                HStack(spacing: 8) {
                    Button {
                        mergeWithCandidate(match.id)
                    } label: {
                        Text("Same Transaction (Merge)")
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                DirectionBColor.inkPrimary,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityIdentifier("review-merge-candidate-button")

                    Button {
                        dismissedMergeBanner = true
                    } label: {
                        Text("Save as Separate")
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                DirectionBColor.surface,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                    .strokeBorder(DirectionBColor.ruleStrong, lineWidth: DirectionBRadius.hairline)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityIdentifier("review-keep-separate-button")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                DirectionBColor.amberSoft,
                in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    .strokeBorder(DirectionBColor.amber, lineWidth: DirectionBRadius.hairline)
            )
            .accessibilityIdentifier("review-duplicate-merge-banner")
        }
    }

    private func fieldSelectorSection(_ currentDraft: GroundedEditorDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1 · SELECT A DETAIL TO FIX")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(GroundedEditorField.allCases) { field in
                    let isSelected = currentDraft.activeField == field
                    let fieldColor = color(for: field)
                    Button {
                        draft?.activeField = field
                        draft?.lastAssignmentError = nil
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(field.title.uppercased())
                                .font(DirectionBFont.monoEyebrow)
                                .foregroundStyle(fieldColor)

                            Text(currentDraft.fieldDisplayValue(for: field, accounts: accounts))
                                .font(DirectionBFont.caption.weight(.medium))
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            DirectionBColor.surface,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                .strokeBorder(
                                    isSelected ? fieldColor : DirectionBColor.rule,
                                    lineWidth: isSelected ? 1.5 : DirectionBRadius.hairline
                                )
                        )
                        .opacity(isSelected ? 1.0 : 0.8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("review-field-switch-\(field.rawValue)")
                }
            }

            if currentDraft.activeField == .direction {
                HStack(spacing: 8) {
                    Text(currentDraft.hasSourceTokens ? "Tap wording below or choose:" : "Choose direction:")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)

                    Spacer(minLength: 8)

                    HStack(spacing: 2) {
                        directionPill(.debit, title: "Debit", current: currentDraft.direction)
                        directionPill(.credit, title: "Credit", current: currentDraft.direction)
                    }
                    .padding(2)
                    .background(
                        DirectionBColor.canvas,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                    )
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .directionBRecessed(cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private func directionPill(
        _ target: TransactionDirection,
        title: String,
        current: TransactionDirection?
    ) -> some View {
        let isSelected = current == target
        let fillColor = target == .debit ? DirectionBColor.vermilionSoft : DirectionBColor.greenSoft
        let borderColor = target == .debit ? DirectionBColor.vermilion : DirectionBColor.green
        return Button {
            draft?.setDirection(target)
        } label: {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(fillColor)
                    }
                }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review-direction-toggle-\(target.rawValue)")
    }

    private func sourceWordChipsSection(_ currentDraft: GroundedEditorDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("2 · TAP WORDS IN THE ALERT")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)

                Spacer(minLength: 8)

                Text("Editing: \(currentDraft.activeField.title.lowercased())")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(color(for: currentDraft.activeField))
            }

            GroundedChipFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(currentDraft.tokens) { token in
                    let owner = currentDraft.owner(forTokenAt: token.index)
                    let style = chipColors(for: owner)
                    Button {
                        draft?.tapToken(
                            at: token.index,
                            accounts: accounts,
                            defaultSender: resolvedSourceAlert?.sender ?? ""
                        )
                    } label: {
                        Text(token.text)
                            .font(DirectionBFont.monoToken)
                            .foregroundStyle(style.foreground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                style.background,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        style.border,
                                        lineWidth: owner == nil ? DirectionBRadius.hairline : 1.5
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("grounded-word-chip-\(token.index)")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(
                padding: 0,
                cornerRadius: DirectionBRadius.card,
                background: DirectionBColor.surface,
                borderColor: DirectionBColor.ruleStrong
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-source-evidence")

            if let assignmentError = currentDraft.lastAssignmentError {
                Text(assignmentError)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.vermilion)
                    .accessibilityIdentifier("review-assignment-error")
            }
        }
    }

    private func manualFallbackSection(_ currentDraft: GroundedEditorDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                draft?.isManualFallbackExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text("Type custom value or pick saved account")
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    Spacer(minLength: 8)
                    Image(systemName: currentDraft.isManualFallbackExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DirectionBColor.inkMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .directionBRecessed(cornerRadius: DirectionBRadius.row)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editor-manual-fallback-toggle")

            if currentDraft.isManualFallbackExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("COUNTERPARTY")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        TextField(
                            "Counterparty name",
                            text: binding(\.customMerchant, default: currentDraft.customMerchant)
                        )
                        .focused($focusedInput, equals: .merchant)
                        .font(DirectionBFont.body)
                        .padding(10)
                        .background(
                            DirectionBColor.canvas,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                        )
                        .accessibilityIdentifier("editor-custom-merchant-field")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("AMOUNT")
                                .font(DirectionBFont.monoEyebrow)
                                .foregroundStyle(DirectionBColor.inkMuted)

                            Spacer(minLength: 8)

                            Menu {
                                ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                                    Button {
                                        draft?.currencyCode = code
                                    } label: {
                                        if code == currentDraft.currencyCode {
                                            Label(code, systemImage: "checkmark")
                                        } else {
                                            Text(code)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(currentDraft.currencyCode)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .font(DirectionBFont.monoBadge)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    DirectionBColor.canvas,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                                )
                            }
                            .accessibilityIdentifier("editor-currency-picker")
                        }

                        TextField(
                            "0.00",
                            text: binding(\.customAmountText, default: currentDraft.customAmountText)
                        )
                        .focused($focusedInput, equals: .amount)
                        .keyboardType(.decimalPad)
                        .font(DirectionBFont.monoSmall)
                        .padding(10)
                        .background(
                            DirectionBColor.canvas,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                        )
                        .accessibilityIdentifier("editor-custom-amount-field")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("ACCOUNT")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)

                        if !accounts.isEmpty {
                            HStack(spacing: 2) {
                                accountModeSegment(
                                    title: "Saved Account",
                                    isSelected: !currentDraft.createNewAccount
                                ) {
                                    draft?.createNewAccount = false
                                }
                                accountModeSegment(
                                    title: "New Account",
                                    isSelected: currentDraft.createNewAccount
                                ) {
                                    draft?.createNewAccount = true
                                }
                            }
                            .padding(2)
                            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                        }

                        if !currentDraft.createNewAccount && !accounts.isEmpty {
                            Picker(
                                "Saved account",
                                selection: binding(\.selectedAccountID, default: currentDraft.selectedAccountID)
                            ) {
                                Text("Select account").tag(nil as UUID?)
                                ForEach(accounts) { account in
                                    Text(TransactionAccountFilter.displayLabel(for: account))
                                        .tag(Optional(account.id))
                                }
                            }
                            .pickerStyle(.menu)
                            .accessibilityIdentifier("editor-saved-account-picker")
                        } else {
                            HStack(spacing: 2) {
                                accountKindSegment(
                                    title: "Card",
                                    kind: .card,
                                    current: currentDraft.newAccountKind
                                )
                                accountKindSegment(
                                    title: "Bank Account",
                                    kind: .account,
                                    current: currentDraft.newAccountKind
                                )
                            }
                            .padding(2)
                            .directionBRecessed(cornerRadius: DirectionBRadius.chip)

                            TextField(
                                "Account name (e.g. HDFC ••4821)",
                                text: binding(\.newAccountName, default: currentDraft.newAccountName)
                            )
                            .focused($focusedInput, equals: .newAccountName)
                            .font(DirectionBFont.body)
                            .padding(10)
                            .background(
                                DirectionBColor.canvas,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                    .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                            )

                            HStack(spacing: 8) {
                                TextField(
                                    "Bank (optional)",
                                    text: binding(\.newAccountBank, default: currentDraft.newAccountBank)
                                )
                                .focused($focusedInput, equals: .newAccountBank)
                                .font(DirectionBFont.caption)
                                .padding(10)
                                .background(
                                    DirectionBColor.canvas,
                                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                        .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                                )

                                TextField(
                                    "Last 4 digits",
                                    text: binding(\.newAccountSuffix, default: currentDraft.newAccountSuffix)
                                )
                                .focused($focusedInput, equals: .newAccountSuffix)
                                .keyboardType(.numberPad)
                                .font(DirectionBFont.monoSmall)
                                .padding(10)
                                .background(
                                    DirectionBColor.canvas,
                                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                        .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                                )
                            }
                        }
                    }
                }
                .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private func accountModeSegment(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? DirectionBColor.surface : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func accountKindSegment(title: String, kind: AccountKind, current: AccountKind) -> some View {
        let isSelected = current == kind
        return Button {
            draft?.newAccountKind = kind
        } label: {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? DirectionBColor.surface : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("editor-new-account-kind-\(kind.rawValue)")
    }

    private func footerActions(_ currentDraft: GroundedEditorDraft) -> some View {
        let isEditReady = currentDraft.canSubmitForEdit(accounts: accounts)
        let isReviewReady = currentDraft.canSubmitForReview(details: reviewDetails)

        return HStack(spacing: 10) {
            if case .edit(let transaction, _, _, _) = entryPoint {
                Button {
                    handleCancel()
                } label: {
                    Text("Cancel")
                        .font(DirectionBFont.caption.weight(.medium))
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                }
                .buttonStyle(.plain)

                Button {
                    submitEdit(currentDraft)
                } label: {
                    Text(transaction.reviewState == .needsReview ? "Confirm & Save" : "Save Changes")
                        .font(DirectionBFont.caption.weight(.semibold))
                        .foregroundStyle(isEditReady ? DirectionBColor.canvas : DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            isEditReady ? DirectionBColor.inkPrimary : DirectionBColor.surfaceRecessed,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay {
                            if !isEditReady {
                                RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                    .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                            }
                        }
                        .opacity(saving ? 0.6 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(saving)
                .accessibilityIdentifier("save-transaction-edit")
            } else {
                Button {
                    rejectReviewAlert()
                } label: {
                    Text("Not a Transaction")
                        .font(DirectionBFont.caption.weight(.medium))
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                }
                .buttonStyle(.plain)
                .disabled(saving)
                .accessibilityIdentifier("review-reject-alert")

                Button {
                    submitReview(currentDraft)
                } label: {
                    Text("Confirm & Save")
                        .font(DirectionBFont.caption.weight(.semibold))
                        .foregroundStyle(isReviewReady ? DirectionBColor.canvas : DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            isReviewReady ? DirectionBColor.inkPrimary : DirectionBColor.surfaceRecessed,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay {
                            if !isReviewReady {
                                RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                    .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                            }
                        }
                        .opacity(saving ? 0.6 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(saving)
                .accessibilityIdentifier("review-confirm-transaction")
            }
        }
        .padding(.top, 4)
    }

    private var unavailableReviewBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This original alert could not be loaded. You can mark it as not a transaction.")
                .font(DirectionBFont.body)
                .foregroundStyle(DirectionBColor.inkMuted)

            Button {
                rejectReviewAlert()
            } label: {
                Text("Not a Transaction")
                    .font(DirectionBFont.caption.weight(.semibold))
                    .foregroundStyle(DirectionBColor.vermilion)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review-reject-alert")
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func loadInitialState() async {
        loading = true
        switch entryPoint {
        case .review(let reviewCase, let sourceAlert, _):
            if sourceAlert == nil {
                let targetID = reviewCase.sourceAlertID
                var descriptor = FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == targetID })
                descriptor.fetchLimit = 1
                loadedAlert = try? modelContext.fetch(descriptor).first
            }
            do {
                let details = try await SmsProcessingStore.shared(for: modelContext.container)
                    .loadReviewDetails(reviewCaseID: reviewCase.id)
                reviewDetails = details
                draft = GroundedEditorDraft.forReview(details: details, accounts: accounts)
            } catch {
                reviewDetails = nil
                draft = nil
            }
        case .edit(let transaction, let sourceAlert, _, _):
            if sourceAlert == nil {
                let targetID = transaction.sourceAlertID
                var descriptor = FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == targetID })
                descriptor.fetchLimit = 1
                loadedAlert = try? modelContext.fetch(descriptor).first
            }
            let body = (sourceAlert ?? loadedAlert)?.rawBody ?? ""
            draft = GroundedEditorDraft.forEdit(transaction: transaction, sourceBody: body, accounts: accounts)
        }
        loading = false
    }

    private func handleCancel() {
        switch entryPoint {
        case .review:
            dismiss()
        case .edit(_, _, let onCancel, _):
            onCancel()
        }
    }

    private func mergeWithCandidate(_ candidateTransactionID: UUID) {
        guard !saving else { return }
        guard case .review(let reviewCase, _, let onFinished) = entryPoint, let details = reviewDetails else {
            return
        }
        saving = true
        let container = modelContext.container
        Task { @MainActor in
            defer { saving = false }
            do {
                _ = try await SmsProcessingStore.shared(for: container)
                    .mergeReviewCaseWithTransaction(
                        reviewCaseID: reviewCase.id,
                        targetTransactionID: candidateTransactionID,
                        expectedRevision: details.reviewRevision
                    )
                onFinished()
                dismiss()
            } catch {
                errorMessage = "Could not merge with the existing transaction. Please try again."
            }
        }
    }

    private func submitReview(_ currentDraft: GroundedEditorDraft) {
        guard !saving else { return }
        guard case .review(let reviewCase, _, let onFinished) = entryPoint, let details = reviewDetails else {
            return
        }
        let submission: GroundedReviewSubmission
        do {
            submission = try GroundedEditorCommandBuilder.buildReviewSubmission(
                draft: currentDraft,
                details: details
            )
        } catch let error as GroundedEditorSubmissionError {
            errorMessage = friendlyMessage(for: error)
            return
        } catch {
            errorMessage = "Select the required fields before saving."
            return
        }

        saving = true
        let command = ReviewCommand(
            actionID: UUID(),
            reviewCaseID: reviewCase.id,
            expectedRevision: details.reviewRevision,
            kind: submission.kind,
            corrections: submission.corrections,
            retryConfiguration: nil
        )
        let container = modelContext.container
        let sourceAlertID = details.sourceAlertID

        Task { @MainActor in
            defer { saving = false }
            var resolvedBaseReview = false
            do {
                let store = SmsProcessingStore.shared(for: container)
                _ = try await store.resolveReview(command)
                resolvedBaseReview = true

                if let followUp = submission.manualFollowUp {
                    let freshContext = ModelContext(container)
                    guard
                        let savedTx = try fetchTransaction(sourceAlertID: sourceAlertID, in: freshContext),
                        let accountID = savedTx.accountID
                    else {
                        throw SmsProcessingStoreError.transactionNotFound
                    }
                    let previousRevision = try currentProjectionRevision(
                        transactionID: savedTx.id,
                        in: freshContext
                    )
                    let followUpCommand = GroundedEditorCommandBuilder.buildManualFollowUpEditCommand(
                        followUp: followUp,
                        transaction: savedTx,
                        accountID: accountID,
                        previousRevision: previousRevision
                    )
                    _ = try await store.editTransactionProjection(followUpCommand)
                }

                onFinished()
                dismiss()
            } catch {
                if resolvedBaseReview {
                    errorMessage =
                        "The transaction was saved, but custom edits could not be applied. You can edit it from Transactions."
                } else {
                    errorMessage =
                        "Could not save this transaction. Please check the selected details and try again."
                }
            }
        }
    }

    private func rejectReviewAlert() {
        guard !saving else { return }
        guard case .review(let reviewCase, _, let onFinished) = entryPoint else { return }
        saving = true
        let expectedRevision = reviewDetails?.reviewRevision ?? reviewCase.revision
        let command = ReviewCommand(
            actionID: UUID(),
            reviewCaseID: reviewCase.id,
            expectedRevision: expectedRevision,
            kind: .reject,
            corrections: [],
            retryConfiguration: nil
        )
        let container = modelContext.container
        Task { @MainActor in
            defer { saving = false }
            do {
                _ = try await SmsProcessingStore.shared(for: container).resolveReview(command)
                onFinished()
                dismiss()
            } catch {
                errorMessage = "Could not dismiss this alert. Please try again."
            }
        }
    }

    private func submitEdit(_ currentDraft: GroundedEditorDraft) {
        guard !saving else { return }
        guard case .edit(let transaction, _, _, let onSaved) = entryPoint else { return }

        do {
            try GroundedEditorCommandBuilder.validateEditDraft(currentDraft, accounts: accounts)

            let container = modelContext.container
            let freshContext = ModelContext(container)
            let previous = try currentProjectionRevision(transactionID: transaction.id, in: freshContext)

            let (resolvedAccountID, createdAccount) = try resolveAccountIDForEdit(currentDraft)
            let command = try GroundedEditorCommandBuilder.buildEditCommand(
                draft: currentDraft,
                transaction: transaction,
                resolvedAccountID: resolvedAccountID,
                previousRevision: previous
            )
            saving = true
            Task { @MainActor in
                defer { saving = false }
                do {
                    _ = try await SmsProcessingStore.shared(for: container)
                        .editTransactionProjection(command)
                    onSaved()
                } catch {
                    if let createdAccount {
                        modelContext.delete(createdAccount)
                        try? modelContext.save()
                    }
                    errorMessage = "The correction could not be saved. Your previous entry remains unchanged."
                }
            }
        } catch let error as GroundedEditorSubmissionError {
            errorMessage = friendlyMessage(for: error)
        } catch {
            errorMessage = "Could not prepare corrections for saving."
        }
    }

    private func resolveAccountIDForEdit(_ currentDraft: GroundedEditorDraft) throws -> (UUID, Account?) {
        if !currentDraft.createNewAccount,
            let selectedID = currentDraft.selectedAccountID,
            accounts.contains(where: { $0.id == selectedID })
        {
            return (selectedID, nil)
        }
        let trimmedName = currentDraft.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw GroundedEditorSubmissionError.missingAccount
        }
        let trimmedSuffix = currentDraft.newAccountSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSuffix.isEmpty {
            let valid = (3...8).contains(trimmedSuffix.count) && trimmedSuffix.allSatisfy { $0.isASCII && $0.isNumber }
            guard valid else { throw GroundedEditorSubmissionError.invalidNewAccountSuffix }
        }
        let newAccount = Account(
            name: trimmedName,
            bank: currentDraft.newAccountBank.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: currentDraft.newAccountKind,
            suffix: trimmedSuffix.isEmpty ? nil : trimmedSuffix
        )
        modelContext.insert(newAccount)
        try modelContext.save()
        return (newAccount.id, newAccount)
    }

    private func fetchTransaction(sourceAlertID: UUID, in context: ModelContext) throws -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.sourceAlertID == sourceAlertID },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func currentProjectionRevision(
        transactionID: UUID,
        in context: ModelContext
    ) throws -> SmsTransactionRevision? {
        let revisions = try context.fetch(
            FetchDescriptor<SmsTransactionRevision>(
                predicate: #Predicate { $0.transactionID == transactionID }
            )
        )
        return revisions.filter(\.isCurrentProjection).max { $0.revision < $1.revision }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<GroundedEditorDraft, Value>, default fallback: Value)
        -> Binding<Value>
    {
        Binding(
            get: { draft?[keyPath: keyPath] ?? fallback },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func color(for field: GroundedEditorField) -> Color {
        switch field {
        case .merchant:
            DirectionBColor.inkPrimary
        case .amount:
            DirectionBColor.vermilion
        case .direction:
            DirectionBColor.amber
        case .account:
            DirectionBColor.green
        }
    }

    private func chipColors(for owner: GroundedEditorField?) -> (foreground: Color, background: Color, border: Color) {
        switch owner {
        case .merchant:
            return (DirectionBColor.canvas, DirectionBColor.inkPrimary, DirectionBColor.inkPrimary)
        case .amount:
            return (DirectionBColor.inkPrimary, DirectionBColor.vermilionSoft, DirectionBColor.vermilion)
        case .direction:
            return (DirectionBColor.inkPrimary, DirectionBColor.amberSoft, DirectionBColor.amber)
        case .account:
            return (DirectionBColor.inkPrimary, DirectionBColor.greenSoft, DirectionBColor.green)
        case nil:
            return (DirectionBColor.inkPrimary, DirectionBColor.canvas, DirectionBColor.rule)
        }
    }

    private func friendlyMessage(for error: GroundedEditorSubmissionError) -> String {
        switch error {
        case .missingAmount:
            "Enter or tap a valid positive amount."
        case .missingGroundedAmountSpan:
            "Tap the amount in the alert so StillCent can verify it."
        case .missingDirection:
            "Tap a direction word in the alert or choose Debit / Credit."
        case .missingMerchant:
            "Tap counterparty words or enter a counterparty name."
        case .missingAccount:
            "Select a saved account or provide a name for a new account."
        case .invalidNewAccountSuffix:
            "Last digits must be 3 to 8 digits, or left blank."
        }
    }
}

private struct GroundedChipFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    nonisolated func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            measuredWidth = max(measuredWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }

        return CGSize(width: proposal.width ?? measuredWidth, height: currentY + rowHeight)
    }

    nonisolated func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}
