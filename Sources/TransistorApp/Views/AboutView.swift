// SPDX-License-Identifier: AGPL-3.0-only
//
//  AboutView.swift
//  Transistor
//
//  Port of app version / credits / attribution info including upstream y20k/transistor
//  MIT notice and AGPL-3.0-only port license details.
//

import SwiftUI
import TransistorCore

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let licenseNotice = """
    Transistor iOS is a native Swift/SwiftUI port of the F-Droid Android application Transistor by Y20K.org (codeberg.org/y20k/transistor, MIT License).

    This native iOS adaptation is released under the GNU Affero General Public License v3.0 only (AGPL-3.0-only).

    Upstream Copyright (c) 2015-26 Y20K.org (MIT License). Station search powered by radio-browser.info.
    """

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "radio")
                        .font(.system(size: 64))
                        .foregroundStyle(.white)
                        .frame(width: 104, height: 104)
                        .background(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(TransistorPalette.brandAccent)
                        )
                        .padding(.top, 20)

                    Text("Transistor")
                        .font(.largeTitle.weight(.bold))

                    Text("Version \(TransistorKeys.versionName) (\(TransistorKeys.appVersionName))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("about_version_label")

                    Text("Simple Radio App for streaming internet radio stations over MP3, AAC, Ogg/Opus, and HLS.")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)

                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Credits & License")
                                .font(.headline)

                            Text(licenseNotice)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("about_license_text")

                            Link(destination: TransistorKeys.upstreamRepositoryURL) {
                                Label("Upstream: codeberg.org/y20k/transistor", systemImage: "link")
                                    .font(.footnote)
                            }

                            Link(destination: TransistorKeys.reportIssueURL) {
                                Label("Report Issue", systemImage: "exclamationmark.bubble")
                                    .font(.footnote)
                            }
                            .accessibilityIdentifier("about_report_issue_button")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)

                    Button {
                        UIPasteboard.general.string = "\(TransistorKeys.versionName) (\(TransistorKeys.appVersionName))"
                    } label: {
                        Label("Copy Version Info", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("about_copy_version_button")
                }
                .padding(.bottom, 32)
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("about_close_button")
                }
            }
        }
    }
}
