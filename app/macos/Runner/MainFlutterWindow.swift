import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var audioRecorder: AVAudioRecorder?
  private var recordingURL: URL?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 340, height: 500)
    self.title = "锤子便签"

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "smartisan_notes_neo/audio_recorder",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleAudioCall(call: call, result: result)
    }

    super.awakeFromNib()
  }

  private func handleAudioCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
        DispatchQueue.main.async {
          guard granted, let self = self else {
            result(false)
            return
          }
          let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("smartisan_voice_\(Int(Date().timeIntervalSince1970)).m4a")
          let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
          ]
          do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.prepareToRecord()
            let started = recorder.record()
            if started {
              self.audioRecorder = recorder
              self.recordingURL = url
              result(true)
            } else {
              result(false)
            }
          } catch {
            result(false)
          }
        }
      }
    case "stop":
      audioRecorder?.stop()
      audioRecorder = nil
      let path = recordingURL?.path
      recordingURL = nil
      result(path)
    case "cancel":
      audioRecorder?.stop()
      audioRecorder = nil
      if let url = recordingURL {
        try? FileManager.default.removeItem(at: url)
      }
      recordingURL = nil
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
