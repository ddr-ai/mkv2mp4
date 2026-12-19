import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(sort: \ConversionRecord.date, order: .reverse) private var records: [ConversionRecord]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView("No history", systemImage: "clock")
                } else {
                    List(records) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.fileName)
                                .font(.headline)
                                .lineLimit(1)
                            Text(record.date, style: .date)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Text(record.wasLossless ? "Lossless" : "Re-encoded")
                                    .foregroundStyle(record.wasLossless ? .green : .orange)
                                Text(record.verificationPassed ? "Sync verified" : "Sync check failed")
                                    .foregroundStyle(record.verificationPassed ? .green : .red)
                                if record.warningCount > 0 {
                                    Text("\(record.warningCount) warnings")
                                        .foregroundStyle(.orange)
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
