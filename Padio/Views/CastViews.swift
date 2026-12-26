import SwiftUI
import GoogleCast

/// Lists Chromecast devices found on the network and connects to the tapped one.
struct CastPickerSheet: View {
    @ObservedObject private var cast = CastManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let name = cast.connectedName {
                    Section(header: Text("Connected")) {
                        HStack { Image(systemName: "tv.and.mediabox"); Text(name); Spacer() }
                        Button("Disconnect", role: .destructive) { cast.disconnect(); dismiss() }
                    }
                }
                Section(header: Text("Devices"), footer: Text(cast.message)) {
                    if cast.devices.isEmpty { HStack { ProgressView(); Text("Searching…") } }
                    ForEach(cast.devices, id: \.uniqueID) { device in
                        Button {
                            cast.connect(device)
                            dismiss()
                        } label: {
                            Label(device.friendlyName ?? "Chromecast", systemImage: "tv")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Cast to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

/// Remote control for what is playing on the Chromecast.
struct CastCard: View {
    @ObservedObject private var cast = CastManager.shared

    var body: some View {
        if let name = cast.connectedName {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "tv.and.mediabox")
                    Text("Casting to \(name)").font(.headline)
                    Spacer()
                }
                if !cast.title.isEmpty { Text(cast.title).font(.subheadline).lineLimit(1) }
                if !cast.message.isEmpty { Text(cast.message).font(.caption).foregroundColor(.secondary) }
                else if cast.duration > 0 {
                    Text("\(formatTime(cast.position)) / \(formatTime(cast.duration))").font(.caption).foregroundColor(.secondary)
                }
                HStack(spacing: 28) {
                    Button { cast.seek(by: -10) } label: { Image(systemName: "gobackward.10") }
                    Button { cast.togglePause() } label: { Image(systemName: cast.isPaused ? "play.fill" : "pause.fill") }
                    Button { cast.seek(by: 10) } label: { Image(systemName: "goforward.10") }
                    Spacer()
                    if !cast.subtitleTracks.isEmpty {
                        Menu {
                            Button("Off") { cast.setSubtitle(nil) }
                            ForEach(cast.subtitleTracks, id: \.id) { track in
                                Button(track.name) { cast.setSubtitle(track.id) }
                            }
                        } label: {
                            Image(systemName: cast.activeSubtitle == nil ? "captions.bubble" : "captions.bubble.fill")
                        }
                    }
                    Button { cast.stopMedia() } label: { Image(systemName: "stop.fill") }
                    Button { cast.disconnect() } label: { Image(systemName: "xmark.circle") }
                }
                .font(.title2)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
            .padding(.horizontal)
        }
    }
}
