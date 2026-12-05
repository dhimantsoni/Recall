//
//  AudioPlayer.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import AVFoundation

/// Plays a card's [sound:…] files in order, and speaks {{tts}} fields.
@MainActor
final class AudioPlayer: NSObject, AVAudioPlayerDelegate {
    var mediaFolder: URL?

    private var queue: [Anki_CardRendering_AVTag] = []
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
    }

    func play(_ tags: [Anki_CardRendering_AVTag]) {
        stop()
        queue = tags
        playNext()
    }

    func stop() {
        queue.removeAll()
        player?.stop()
        player = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func playNext() {
        guard !queue.isEmpty else { return }
        let tag = queue.removeFirst()
        switch tag.value {
        case .soundOrVideo(let filename):
            guard let url = mediaFolder?.appending(path: filename),
                  let p = try? AVAudioPlayer(contentsOf: url) else {
                playNext()
                return
            }
            try? AVAudioSession.sharedInstance().setActive(true)
            p.delegate = self
            player = p
            p.play()
        case .tts(let tts):
            let utterance = AVSpeechUtterance(string: tts.fieldText)
            utterance.voice = AVSpeechSynthesisVoice(language: tts.lang.replacingOccurrences(of: "_", with: "-"))
            if tts.speed > 0 { utterance.rate = AVSpeechUtteranceDefaultSpeechRate * tts.speed }
            synth.speak(utterance)
            playNext()
        case nil:
            playNext()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playNext() }
    }
}
