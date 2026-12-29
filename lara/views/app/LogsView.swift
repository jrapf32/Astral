//
//  LogsView.swift
//  lara
//
//  Created by lunginspector on 5/3/26.
//

import SwiftUI

struct LogsView: View {
    @ObservedObject var logger: Logger

    @AppStorage("loggerNoBS") private var loggernobs = true
    private static let logsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("lara.log")

    var body: some View {
        NavigationStack {
            List {
                let rows = logger.logs
                ForEach(rows.indices, id: \.self) { index in
                    Text(rows[index])
                        .listRowSeparator(loggernobs ? .hidden : .visible)
                        .listRowInsets(loggernobs ? EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16) : nil)
                        .font(.system(size: 13, design: .monospaced))
                        .lineSpacing(1)
                        .onTapGesture {
                            UIPasteboard.general.string = loggernobs
                                ? logger.logs.joined(separator: "\n") : rows[index]
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                }
            }
            .environment(\.defaultMinListRowHeight, loggernobs ? 0 : 44)
            .navigationTitle("Logs")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if let url = Self.logsURL {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }

                    Button {
                        let allLogs = logger.logs.joined(separator: "\n\n")
                        UIPasteboard.general.string = allLogs
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }

                    Button {
                        logger.clear()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .foregroundColor(.red)
                }
            }
        }
    }
}
