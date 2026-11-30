import SwiftUI

struct ProviderSection: View {
    let kind: ProviderKind
    let reports: [ItemReport]
    let error: String?

    var body: some View {
        Section {
            ForEach(reports) { report in
                PipelineRow(report: report)
                if report.id != reports.last?.id {
                    Divider().padding(.leading, 30)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .lineLimit(2)
            }
        } header: {
            HStack {
                Text(kind.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if error != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption2)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.bar)
        }
    }
}
