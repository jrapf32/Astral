//
//  CreditsView.swift
//  lara
//
//  Created by lunginspector on 5/9/26.
//

import SwiftUI

struct CreditsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image("AppIconPreview")
                            .resizable().frame(width: 78, height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                            .shadow(color: Color.accentColor.opacity(0.3), radius: 14)
                            .accessibilityHidden(true)
                        Text("Astral").font(.title.bold())
                        Text("Version \(AppInfo.appVersion) · Build \(AppInfo.appBuild)")
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .listRowBackground(Color.clear)
                Section("Main Developers") {
                    AstralDeveloperCard(handle: "jrapf32")
                    AstralDeveloperCard(handle: "Alexander124234")
                }

                Section("Original Fork Developers") {
                    LinkCreditCell(name: "roooot", description: "Original Fork Developer", url: "https://github.com/rooootdev") {
                        LinkCreditIcon(url: "https://github.com/rooootdev.png")
                    }
                    LinkCreditCell(name: "0xjohnny", description: "Terminus ANE kernel read/write backend for iOS 27", url: "https://github.com/0xjohnnydev") {
                        LinkCreditIcon(url: "https://github.com/0xjohnnydev.png")
                    }
                    LinkCreditCell(name: "wh1te4ever", description: "Made darksword-kexploit-fun", url: "https://github.com/wh1te4ever") {
                        LinkCreditIcon(url: "https://github.com/wh1te4ever.png")
                    }
                    LinkCreditCell(name: "Duy Tran", description: "Various remotecall-related improvements and features", url: "https://github.com/khanhduytran0") {
                        LinkCreditIcon(url: "https://github.com/khanhduytran0.png")
                    }
                    LinkCreditCell(name: "AppInstalleriOS", description: "Helped me with offsets and lots of other stuff", url: "https://github.com/AppInstalleriOSGH") {
                        LinkCreditIcon(url: "https://github.com/AppInstalleriOSGH.png")
                    }
                    LinkCreditCell(name: "jailbreak.party", description: "dirtyZero Tweaks", url: "https://github.com/jailbreakdotparty") {
                        LinkCreditIcon(url: "https://github.com/jailbreakdotparty.png")
                    }
                    LinkCreditCell(name: "lunginspector", description: "Frontend rewrite", url: "https://github.com/lunginspector") {
                        LinkCreditIcon(url: "https://github.com/lunginspector.png")
                    }
                    LinkCreditCell(name: "Jurre", description: "EditorView, PocketPoster Helper, various improvements", url: "https://github.com/jurre111") {
                        LinkCreditIcon(url: "https://github.com/jurre111.png")
                    }
                    LinkCreditCell(name: "neon", description: "Respring Script, zipmgr, fixing Passcode Themes, and adding App Decryption", url: "https://github.com/neonmodder123") {
                        LinkCreditIcon(url: "https://github.com/neonmodder123.png")
                    }
                    LinkCreditCell(name: "Skadz", description: "Respring Method", url: "https://github.com/skadz108") {
                        LinkCreditIcon(url: "https://github.com/skadz108.png")
                    }
                    LinkCreditCell(name: "hxhlb", description: "Various bug fixes", url: "https://github.com/hxhlb") {
                        LinkCreditIcon(url: "https://github.com/hxhlb.png")
                    }
                    LinkCreditCell(name: "leminlimez", description: "Various Cowabunga Tweaks", url: "https://github.com/leminlimez") {
                        LinkCreditIcon(url: "https://github.com/leminlimez.png")
                    }
                    LinkCreditCell(name: "stas", description: "Original Tweak Loader", url: "https://x.com/s_kornuta/status/2137286641651708251") {
                        LinkCreditIcon(url: "https://pbs.twimg.com/profile_images/2036210226391818241/l1zC_Ohu_200x200.jpg")
                    }
                }
            }
            .astralSurface()
            .navigationTitle("Credits")
        }
    }
}

private struct AstralDeveloperCard: View {
    let handle: String
    @AppStorage("astral.accent") private var accent = "Violet"
    private var color: Color { AstralPalette.color(accent) }

    var body: some View {
        if let profile = URL(string: "https://github.com/\(handle)") {
            Link(destination: profile) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        portrait
                        identity.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").foregroundStyle(color)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        portrait
                        identity
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
                .background(LinearGradient(colors: [color.opacity(0.17), color.opacity(0.035)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(color.opacity(0.22), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(handle), main developer, open GitHub profile"))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(handle).font(.headline).foregroundStyle(.primary)
            Text("Main Developer").font(.subheadline).foregroundStyle(.secondary)
            Text("GitHub profile").font(.caption.weight(.semibold)).foregroundStyle(color)
        }
    }

    private var portrait: some View {
        AsyncImage(url: URL(string: "https://github.com/\(handle).png?size=160")) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(color.gradient)
                    Text(String(handle.prefix(1)).uppercased()).font(.title.bold()).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(Circle())
        .overlay { Circle().stroke(color.opacity(0.5), lineWidth: 2) }
    }
}
