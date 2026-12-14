import SwiftUI

struct PipelineRow: View {
    let report: ItemReport
    @Environment(AppState.self) private var appState
    @State private var hovering = false
    @State private var expanded = false
    @State private var jobs: [JobInfo] = []
    @State private var jobsError: String?
    @State private var loadingJobs = false
    @State private var loadedRunID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            rowHeader
            if expanded { detail }
        }
        // Poll while expanded: a new run starting under an open row
        // must replace the previous run's jobs, and a running one
        // shows live step progress.
        .task(id: expanded ? report.run?.runID : nil) {
            guard expanded, let runID = report.run?.runID else { return }
            while !Task.isCancelled {
                if loadedRunID != runID {
                    jobs = []
                    loadedRunID = runID
                }
                loadingJobs = jobs.isEmpty
                do {
                    jobs = try await appState.jobs(for: report)
                    jobsError = nil
                } catch {
                    jobsError = error.localizedDescription
                }
                loadingJobs = false
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var rowHeader: some View {
        HStack(spacing: 10) {
            StatusIcon(status: report.effectiveStatus)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(report.item.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                if let run = report.run, let date = run.updatedAt {
                    Text(date, style: .relative)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let detail = report.run?.detail ?? report.error {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Image(systemName: "chevron.right")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { toggleExpanded() }
        .help(tooltip)
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let run = report.run {
                if let title = run.title {
                    Text(title)
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let event = run.event {
                        metaChip(event)
                    }
                    if let actor = run.actor {
                        metaChip(actor)
                    }
                    if let duration = run.durationSeconds {
                        metaChip(duration.shortFormatted)
                    }
                }
            }

            if loadingJobs {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading jobs…").font(.callout).foregroundStyle(.secondary)
                }
            }
            if let jobsError {
                Label(jobsError, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange).lineLimit(2)
            }
            ForEach(jobs) { job in
                JobRow(job: job)
            }

            HStack {
                if let url = report.run?.url {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open in browser", systemImage: "arrow.up.forward.square")
                            .font(.callout)
                    }
                    .buttonStyle(.borderless)
                    .padding(.top, 2)
                }
                Spacer()
            }
        }
        .padding(.leading, 44)
        .padding(.trailing, 14)
        .padding(.bottom, 10)
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var subtitle: String {
        if let error = report.error { return "⚠︎ \(error)" }
        guard let run = report.run else { return "waiting…" }
        var parts: [String] = []
        // Workflow-scoped lanes already carry the name in displayName.
        if let w = run.workflow, report.item.workflow == nil { parts.append(w) }
        if let b = run.branch { parts.append(b) }
        if let sha = run.commitSHA { parts.append(sha) }
        if let n = run.runNumber { parts.append("#\(n)") }
        return parts.isEmpty ? run.status.rawValue : parts.joined(separator: " · ")
    }

    private var tooltip: String {
        if let error = report.error { return error }
        if let run = report.run {
            var s = "\(report.item.displayName): \(run.status.rawValue)"
            if let u = run.url { s += "\n\(u.absoluteString)" }
            return s
        }
        return report.item.displayName
    }

    private func toggleExpanded() {
        withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
    }
}

struct JobRow: View {
    let job: JobInfo

    var body: some View {
        HStack(spacing: 6) {
            StatusIcon(status: job.status)
                .scaleEffect(0.85)
                .frame(width: 16)
            Text(job.name)
                .font(.callout)
                .lineLimit(1)
            Spacer()
            if let d = job.durationSeconds {
                Text(d.shortFormatted)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if job.url != nil {
                Button {
                    NSWorkspace.shared.open(job.url!)
                } label: {
                    Image(systemName: "arrow.up.forward")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

struct StatusIcon: View {
    let status: RunStatus

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, color)
            .font(.system(size: 16))
    }

    private var symbol: String {
        switch status {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .running: "arrow.triangle.2.circlepath.circle.fill"
        case .queued: "clock.fill"
        case .cancelled: "slash.circle.fill"
        case .neutral: "minus.circle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .success: .green
        case .failure: .red
        case .running, .queued: .orange
        case .cancelled, .neutral: .gray
        }
    }
}
