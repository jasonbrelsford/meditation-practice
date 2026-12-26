import Combine
import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// When a point is called in a recording.
struct PointMark: Codable, Hashable {
    var time: Double
    var point: FocusPoint
}

/// A recording the person imported, with the times each point is called.
struct RecordingMap: Codable {
    var fileName: String
    var marks: [PointMark] = []

    func focus(at time: Double) -> (current: FocusPoint, previous: FocusPoint?, since: Double)? {
        let sorted = marks.sorted { $0.time < $1.time }
        guard let index = sorted.lastIndex(where: { $0.time <= time }) else { return nil }
        let previous = index > 0 ? sorted[index - 1].point : nil
        return (sorted[index].point, previous, time - sorted[index].time)
    }

    var nextPoint: FocusPoint {
        guard let last = marks.max(by: { $0.time < $1.time }) else { return .xiaDantian }
        return last.point.nextOnOrbit
    }
}

/// Keeps imported recordings and their maps in the app's own folder. Nothing is uploaded.
enum RecordingStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func importFile(from url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let destination = folder.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    static func mapURL(for audio: URL) -> URL {
        audio.appendingPathExtension("points.json")
    }

    static func loadMap(for audio: URL) -> RecordingMap {
        guard let data = try? Data(contentsOf: mapURL(for: audio)),
              let map = try? JSONDecoder().decode(RecordingMap.self, from: data) else {
            return RecordingMap(fileName: audio.lastPathComponent)
        }
        return map
    }

    static func save(_ map: RecordingMap, for audio: URL) {
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: mapURL(for: audio), options: .atomic)
        }
    }

    static func recordings() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { !$0.lastPathComponent.hasSuffix(".points.json") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

struct FollowAlongView: View {
    @State private var recordings: [URL] = RecordingStore.recordings()
    @State private var importing = false
    @State private var importError: String?

    var body: some View {
        List {
            Section {
                Text("Import a guided recording you own, like a teacher's qigong track. Play it here and tap each time a point is called. After one pass, the ball follows the recording by itself, every time.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("Recordings") {
                if recordings.isEmpty {
                    Text("None yet.").foregroundStyle(.secondary)
                }
                ForEach(recordings, id: \.self) { url in
                    NavigationLink(url.deletingPathExtension().lastPathComponent) {
                        RecordingPlayerView(audioURL: url)
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        let url = recordings[i]
                        try? FileManager.default.removeItem(at: url)
                        try? FileManager.default.removeItem(at: RecordingStore.mapURL(for: url))
                    }
                    recordings = RecordingStore.recordings()
                }
                Button {
                    importing = true
                } label: {
                    Label("Import a recording", systemImage: "square.and.arrow.down")
                }
            }
            if let importError {
                Text(importError).foregroundStyle(.red)
            }
        }
        .navigationTitle("Your recording")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                do {
                    _ = try RecordingStore.importFile(from: url)
                    importError = nil
                } catch {
                    importError = "Couldn't import that file: \(error.localizedDescription)"
                }
                recordings = RecordingStore.recordings()
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }
}

/// Plays a recording. In mark mode, a big button records each point as it's called.
struct RecordingPlayerView: View {
    let audioURL: URL

    @State private var player: AVAudioPlayer?
    @State private var map: RecordingMap
    @State private var currentTime: Double = 0
    @State private var isPlaying = false
    @State private var marking = false
    @State private var loadError: String?

    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(audioURL: URL) {
        self.audioURL = audioURL
        _map = State(initialValue: RecordingStore.loadMap(for: audioURL))
    }

    var body: some View {
        let focus = map.focus(at: currentTime)
        VStack(spacing: 16) {
            OrbitDiagramView(
                focus: focus?.current,
                previous: focus?.previous,
                progress: min(1, (focus?.since ?? 0) / 4)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 8)
            .layoutPriority(1)

            if let current = focus?.current {
                Text(current.name).font(.title2.weight(.semibold))
                Text(current.plainName).foregroundStyle(.secondary)
            } else if map.marks.isEmpty {
                Text("No points marked yet. Turn on marking and tap as each point is called.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }

            if let player {
                VStack(spacing: 4) {
                    Slider(value: Binding(
                        get: { currentTime },
                        set: { newValue in
                            player.currentTime = newValue
                            currentTime = newValue
                        }
                    ), in: 0...max(player.duration, 1))
                    HStack {
                        Text(time(currentTime))
                        Spacer()
                        Text(time(player.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
            }

            HStack(spacing: 40) {
                Button {
                    seek(by: -15)
                } label: { Image(systemName: "gobackward.15").font(.title2) }
                Button {
                    togglePlay()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button {
                    seek(by: 15)
                } label: { Image(systemName: "goforward.15").font(.title2) }
            }

            Toggle("Mark points as they're called", isOn: $marking)
                .padding(.horizontal)

            if marking {
                HStack {
                    Button {
                        mark()
                    } label: {
                        Text("Mark \(map.nextPoint.name)")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Undo") { undo() }
                        .buttonStyle(.bordered)
                        .disabled(map.marks.isEmpty)
                }
                .padding(.horizontal)
            }
            if let loadError {
                Text(loadError).foregroundStyle(.red).font(.footnote)
            }
        }
        .padding(.bottom)
        .navigationTitle(audioURL.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear {
            player?.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onReceive(clock) { _ in
            guard let player else { return }
            currentTime = player.currentTime
            if isPlaying && !player.isPlaying { isPlaying = false }
        }
    }

    private func load() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: audioURL)
            p.prepareToPlay()
            player = p
        } catch {
            loadError = "Couldn't open this recording: \(error.localizedDescription)"
        }
    }

    private func togglePlay() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    private func seek(by seconds: Double) {
        guard let player else { return }
        player.currentTime = max(0, min(player.duration, player.currentTime + seconds))
        currentTime = player.currentTime
    }

    private func mark() {
        map.marks.append(PointMark(time: currentTime, point: map.nextPoint))
        RecordingStore.save(map, for: audioURL)
    }

    private func undo() {
        guard let last = map.marks.max(by: { $0.time < $1.time }),
              let index = map.marks.firstIndex(of: last) else { return }
        map.marks.remove(at: index)
        RecordingStore.save(map, for: audioURL)
    }

    private func time(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
