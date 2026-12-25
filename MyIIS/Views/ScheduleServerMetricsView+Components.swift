//
//  ScheduleServerMetricsView+Components.swift
//  MyIIS
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct ScheduleServerSummaryData {
    let title: String
    let icon: String
    let color: Color
    let avgDuration: Double?
    let minDuration: Int?
    let maxDuration: Int?
    let successRate: Double
    let count: Int
    let avgBytes: Int?
}

extension ScheduleServerMetricsView {
    func serverSummaryCard(_ summary: ScheduleServerSummaryData) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: summary.icon)
                    .foregroundStyle(summary.color)
                Text(summary.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }

            if let avg = summary.avgDuration {
                Text("\(Int(avg)) мс")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(latencyColor(Int(avg)))
                if let min = summary.minDuration, let max = summary.maxDuration {
                    Text("\(min) – \(max) мс")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("—")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Успешно:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(String(format: "%.0f%%", summary.successRate))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(summary.successRate > 95 ? .green : .orange)
                Spacer()
                Text("\(summary.count) зап.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let avgBytes = summary.avgBytes {
                HStack {
                    Text("Трафик:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(avgBytes), countStyle: .file))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    func recordRow(_ record: ScheduleServerMetricRecord) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(record.server == "gateway" ? Color.green : Color.blue)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                recordRowTitle(record)
                recordRowMetadata(record)
            }

            Spacer()
            recordRowStatus(record)
        }
        .padding(.vertical, 2)
    }

    private func recordRowTitle(_ record: ScheduleServerMetricRecord) -> some View {
        HStack(spacing: 6) {
            Text(record.serverDisplayName)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)

            if record.isVPN {
                Text("VPN")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.green.opacity(0.15), in: Capsule())
                    .foregroundStyle(.green)
            }

            if record.isClassHour {
                Text("Пары")
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.orange.opacity(0.15), in: Capsule())
                    .foregroundStyle(.orange)
            }
        }
    }

    private func recordRowMetadata(_ record: ScheduleServerMetricRecord) -> some View {
        HStack(spacing: 4) {
            Text(record.endpoint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("•")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(formattedTime(record.timestamp))
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let size = record.formattedResponseSize {
                Text("•")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(size)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let enc = record.contentEncoding {
                Text("•")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(enc)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.purple)
            }
        }
    }

    private func recordRowStatus(_ record: ScheduleServerMetricRecord) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if record.isSuccess {
                Text("\(record.durationMs) мс")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(latencyColor(record.durationMs))
                Text("HTTP \(record.httpStatusCode)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                Text("Сбой")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.red)
                Text(record.errorMessage ?? "Error")
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
        }
    }

    func recordDetailSheet(_ record: ScheduleServerMetricRecord) -> some View {
        NavigationStack {
            List {
                Section("Основное") {
                    LabeledContent("Сервер", value: record.serverDisplayName)
                    LabeledContent("Эндпоинт", value: record.endpoint)
                    LabeledContent("Время", value: formattedTime(record.timestamp))
                    LabeledContent("Задержка", value: "\(record.durationMs) мс")
                    LabeledContent("HTTP Статус", value: "\(record.httpStatusCode)")
                    LabeledContent("Успешно", value: record.isSuccess ? "Да" : "Нет")
                    if let err = record.errorMessage {
                        LabeledContent("Ошибка", value: err)
                    }
                }

                Section("Сетевое окружение") {
                    LabeledContent("Тип сети", value: record.connectionType)
                    LabeledContent("VPN", value: record.isVPN ? "Активен" : "Выключен")
                    LabeledContent("Лимитная сеть", value: record.isExpensive ? "Да" : "Нет")
                    LabeledContent("Low Data Mode", value: record.isConstrained ? "Включен" : "Выключен")
                    LabeledContent("Учебные часы", value: record.isClassHour ? "Да (08:00-19:30)" : "Вне занятий")
                }

                Section("HTTP Заголовки и данные") {
                    if let size = record.formattedResponseSize {
                        LabeledContent("Размер тела", value: size)
                    }
                    if let enc = record.contentEncoding {
                        LabeledContent("Content-Encoding", value: enc)
                    }
                    if let timing = record.serverTiming {
                        LabeledContent("Server-Timing", value: timing)
                    }
                    if let cache = record.cacheControl {
                        LabeledContent("Cache-Control", value: cache)
                    }
                    if let url = record.fullURL {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Полный URL:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(url)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("Детали запроса")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") {
                        dismissRecordDetails()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    func networkIconName(_ type: String) -> String {
        if type.contains("Wi-Fi") {
            return "wifi"
        } else if type.contains("Сотовая") || type.contains("Cellular") {
            return "antenna.radiowaves.left.and.right"
        } else if type.contains("Ethernet") {
            return "cable.connector"
        } else {
            return "network"
        }
    }

    func latencyColor(_ milliseconds: Int) -> Color {
        if milliseconds < 250 {
            return .green
        } else if milliseconds < 600 {
            return .orange
        } else {
            return .red
        }
    }

    func formattedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
