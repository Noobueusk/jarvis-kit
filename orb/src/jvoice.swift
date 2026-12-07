import AVFoundation
// jvoice <audio-file> [pitchCents] [echoMix] [roomMix]
// Plays a speech file with an "AI assistant" treatment: lower pitch,
// short metallic comb delay (the shimmer) and a little room reverb.
let a = CommandLine.arguments
guard a.count >= 2 else { fputs("usage: jvoice file [pitch] [echo] [room]\n", stderr); exit(1) }
let pitchCents = a.count > 2 ? Float(a[2]) ?? -150 : -150
let echoMix   = a.count > 3 ? Float(a[3]) ?? 22 : 22
let roomMix   = a.count > 4 ? Float(a[4]) ?? 12 : 12

do {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: a[1]))
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let pitch = AVAudioUnitTimePitch(); pitch.pitch = pitchCents
    let shimmer = AVAudioUnitDelay()
    shimmer.delayTime = 0.011; shimmer.feedback = 45; shimmer.wetDryMix = echoMix; shimmer.lowPassCutoff = 9000
    let eq = AVAudioUnitEQ(numberOfBands: 2)
    eq.bands[0].filterType = .lowShelf;  eq.bands[0].frequency = 180;  eq.bands[0].gain = 3;  eq.bands[0].bypass = false
    eq.bands[1].filterType = .highShelf; eq.bands[1].frequency = 6000; eq.bands[1].gain = 2;  eq.bands[1].bypass = false
    let room = AVAudioUnitReverb(); room.loadFactoryPreset(.mediumRoom); room.wetDryMix = roomMix
    let convert = AVAudioMixerNode()   // converts the voice file to a format the effects accept
    let nodes: [AVAudioNode] = [convert, pitch, shimmer, eq, room]
    engine.attach(player); nodes.forEach { engine.attach($0) }
    engine.connect(player, to: convert, format: file.processingFormat)
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    for i in 0..<(nodes.count - 1) { engine.connect(nodes[i], to: nodes[i+1], format: fmt) }
    engine.connect(room, to: engine.mainMixerNode, format: fmt)
    let done = DispatchSemaphore(value: 0)
    player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in done.signal() }
    try engine.start()
    player.play()
    done.wait()
    Thread.sleep(forTimeInterval: 0.7)   // let the reverb tail ring out
    engine.stop()
} catch {
    fputs("jvoice: \(error)\n", stderr); exit(1)
}
