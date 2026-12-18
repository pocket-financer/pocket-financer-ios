import SwiftUI

struct CurrentModelStatusView: View {
    @State private var diagnostic: ModelDiagnostic?

    var body: some View {
        Group {
            if let diagnostic {
                ModelStatusView(diagnostic: diagnostic)
            } else {
                ModelStatusLoadingView()
            }
        }
        .task {
            guard diagnostic == nil else { return }
            let loadedDiagnostic = await ModelDiagnostics.loadCurrent()
            guard !Task.isCancelled else { return }
            diagnostic = loadedDiagnostic
        }
    }
}

struct ModelStatusLoadingView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ProgressView()
                .controlSize(.small)
                .tint(DirectionBColor.inkMuted)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Checking Apple Intelligence")
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text("StillCent is ready to use while this check finishes.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("model-status-loading")
    }
}

struct ModelStatusView: View {
    let diagnostic: ModelDiagnostic
    @State private var isTechnicalDetailsExpanded = false

    private var primaryTitle: String {
        diagnostic.isReady ? "Apple Intelligence Ready" : diagnostic.title
    }

    private var primaryDetail: String {
        diagnostic.isReady
            ? "Automatic alert reading is ready to use on this iPhone."
            : diagnostic.detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: diagnostic.isReady ? "checkmark" : "clock.badge.exclamationmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(diagnostic.isReady ? DirectionBColor.green : DirectionBColor.amber)
                    .frame(width: 32, height: 32)
                    .background(
                        diagnostic.isReady ? DirectionBColor.greenSoft : DirectionBColor.amberSoft,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(primaryTitle)
                        .font(DirectionBFont.cardTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(primaryDetail)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            DirectionBHairlineRule()

            DisclosureGroup(isExpanded: $isTechnicalDetailsExpanded) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Language and region")
                        .fontWeight(.semibold)
                    ForEach(diagnostic.localeSupportProbes) { probe in
                        Text(
                            "\(probe.label) [\(probe.localeIdentifier)]: \(probeStatus(probe))"
                        )
                        .accessibilityLabel(probe.label)
                        .accessibilityValue(probeStatus(probe))
                    }
                    Text(
                        "Model-reported canonical language identifiers: \(diagnostic.supportedLanguageSummary)"
                    )
                    Text("The phone formatting locale is kept separate and does not block model processing.")
                }
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                Text("Technical details")
                    .font(DirectionBFont.caption.weight(.medium))
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .tint(DirectionBColor.inkMuted)
            .accessibilityIdentifier("model-status-technical-details")
        }
    }

    private func probeStatus(_ probe: ModelLocaleSupportProbe) -> String {
        guard let isSupported = probe.isSupported else {
            return "Used only for regional formatting"
        }
        return isSupported ? "Supported" : "Unsupported"
    }
}
