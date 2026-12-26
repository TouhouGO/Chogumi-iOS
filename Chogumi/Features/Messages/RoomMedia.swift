import AVFoundation
import ChogumiUI
import PhotosUI
import SwiftUI

@MainActor
@Observable
final class RoomMedia {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Task<Void, Never>?
    private var playback: Task<Void, Never>?
    private var voicePlayer: AVAudioPlayer?
    private(set) var playing: URL?
    private(set) var unavailable: URL?
    private(set) var loading = false
    private var recordingURL: URL?
    private(set) var photo: UIImage?
    private(set) var bytes: Data?
    private(set) var attachmentID = UUID()

    func consume(_ id: UUID) {
        if attachmentID == id && bytes != nil { clear() }
    }
    private(set) var seconds = 0
    var error: String?
    var recording: Bool { recorder != nil }
    var audio: Bool { recordingURL != nil }

    func load(_ choice: PhotosPickerItem) async {
        do {
            guard let data = try await choice.loadTransferable(type: Data.self),
                  let prepared = await Self.preparePhoto(data) else {
                if !Task.isCancelled { error = "图片无法读取，请重新选择。" }
                return
            }
            try Task.checkCancellation()
            clear()
            bytes = prepared.jpeg
            photo = prepared.thumbnail
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { self.error = "图片无法读取，请重新选择。" }
        }
    }

    @concurrent
    private static func preparePhoto(_ data: Data) async -> (thumbnail: UIImage, jpeg: Data)? {
        guard !Task.isCancelled, let image = UIImage(data: data),
              let thumbnail = await image.byPreparingThumbnail(ofSize: CGSize(width: 2048, height: 2048)),
              !Task.isCancelled, let jpeg = thumbnail.jpegData(compressionQuality: 0.88) else { return nil }
        return (thumbnail, jpeg)
    }

    func record() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            error = "麦克风权限未开启，可继续发送文字。"
            return
        }
        guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { return }
        clear()
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try audioSession.setActive(true)
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
            recordingURL = url
            let mic = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            guard mic.record(forDuration: 60) else {
                clear()
                error = "无法开始录音。"
                return
            }
            recorder = mic
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self else { return }
                    seconds += 1
                    if seconds >= 60 || self.recorder?.isRecording != true { stop(); return }
                }
            }
        } catch {
            clear()
            self.error = "无法开始录音。"
        }
    }

    private func stopPlayback() {
        playback?.cancel()
        playback = nil
        voicePlayer?.stop()
        voicePlayer = nil
        playing = nil
        loading = false
    }

    func toggle(_ url: URL, fetch: @escaping @MainActor () async -> Data?) {
        let shouldStop = url == playing
        stopPlayback()
        player?.stop()
        guard !shouldStop && !recording else { return }
        playing = url
        loading = true
        playback = Task { [weak self] in
            let data = await fetch()
            guard let self, !Task.isCancelled else { return }
            guard let data, let player = try? AVAudioPlayer(data: data), player.play() else {
                unavailable = url
                stopPlayback()
                return
            }
            voicePlayer = player
            loading = false
            do {
                while player.isPlaying { try await Task.sleep(for: .milliseconds(250)) }
                if !Task.isCancelled { stopPlayback() }
            } catch { return }
        }
    }

    func stop() {
        stopPlayback()
        player?.stop()
        guard let recorder else { return }
        timer?.cancel()
        recorder.stop()
        self.recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        do {
            let data = try Data(contentsOf: recorder.url)
            player = try AVAudioPlayer(data: data)
            bytes = data
        } catch {
            clear()
            self.error = "语音过短或录音失败。"
        }
    }

    func preview() {
        stopPlayback()
        player?.currentTime = 0
        player?.play()
    }

    func clear() {
        attachmentID = UUID()
        stopPlayback()
        timer?.cancel()
        recorder?.stop()
        recorder = nil
        player?.stop()
        player = nil
        if let recordingURL {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            try? FileManager.default.removeItem(at: recordingURL)
        }
        recordingURL = nil
        seconds = 0
        bytes = nil
        photo = nil
    }
}
