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
                    Divider().padding(.leading, 44)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .lineLimit(2)
            }
        } header: {
            HStack {
                Text(kind.displayName)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                if error != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }
}
