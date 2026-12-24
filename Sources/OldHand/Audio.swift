import AudioToolbox
import CoreAudio
import OldHandCore

/// Volume and mute on the current default devices, through CoreAudio. Needs no permissions.
enum Audio {
    enum Direction {
        case output, input
        var device: AudioObjectPropertySelector {
            self == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        }
        var scope: AudioObjectPropertyScope {
            self == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput
        }
    }

    static func device(_ direction: Direction) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: direction.device, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private static func volumeAddress(_ direction: Direction) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: direction.scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func muteAddress(_ direction: Direction) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: direction.scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func settable(_ id: AudioDeviceID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        var answer = DarwinBoolean(false)
        return AudioObjectHasProperty(id, &address)
            && AudioObjectIsPropertySettable(id, &address, &answer) == noErr && answer.boolValue
    }

    static func volume(_ direction: Direction) -> Float? {
        guard let id = device(direction) else { return nil }
        var address = volumeAddress(direction)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var level = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &level) == noErr ? level : nil
    }

    static func setVolume(_ level: Float, _ direction: Direction) throws {
        guard let id = device(direction) else { throw BoardError("No audio device is connected.") }
        var address = volumeAddress(direction)
        var value = Float32(min(max(level, 0), 1))
        guard settable(id, &address),
              AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr else {
            throw BoardError("This audio device does not let the Mac change its level.")
        }
    }

    static func muted(_ direction: Direction) -> Bool {
        guard let id = device(direction) else { return false }
        var address = muteAddress(direction)
        guard AudioObjectHasProperty(id, &address) else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    /// False when the device has no mute switch.
    static func setMuted(_ muted: Bool, _ direction: Direction) -> Bool {
        guard let id = device(direction) else { return false }
        var address = muteAddress(direction)
        guard settable(id, &address) else { return false }
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}
