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

    /// Whether any app is listening right now.
    static func inputInUse() -> Bool {
        guard let id = device(.input) else { return false }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var running = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &running) == noErr && running != 0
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

    // MARK: Choosing an output

    /// What the Sound menu would offer.
    static func outputs() -> [(id: AudioDeviceID, name: String)] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var usable = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice, mScope: kAudioDevicePropertyScopeOutput,
                                                    mElement: kAudioObjectPropertyElementMain)
            var answer = UInt32(0), length = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &usable, 0, nil, &length, &answer) == noErr, answer != 0 else { return nil }
            var title = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            length = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &title, 0, nil, &length, &name) == noErr, let name else { return nil }
            return (id, name.takeRetainedValue() as String)
        }
    }

    /// By name, or on to the next one if the name is blank.
    static func switchOutput(to name: String) throws {
        let all = outputs()
        guard !all.isEmpty else { throw BoardError("No audio device is connected.") }
        var target: AudioDeviceID
        if name.isEmpty {
            let current = all.firstIndex { $0.id == device(.output) } ?? -1
            target = all[(current + 1) % all.count].id
        } else {
            guard let hit = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                throw BoardError("There is no \(name) connected. You have: \(all.map(\.name).joined(separator: ", ")).")
            }
            target = hit.id
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &target) == noErr else {
            throw BoardError("macOS did not switch the sound output.")
        }
    }
}
