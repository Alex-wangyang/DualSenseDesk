import Foundation
import IOBluetooth

struct Peer: Identifiable {
    var id: String
    var name: String
    var connected: Bool
}

// Called only from the identification sheet, after the user asks to inspect Bluetooth.
func pairedPads() -> [Peer] {
    let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
    return devices.compactMap { device in
        guard let address = device.addressString, let name = device.name else { return nil }
        // Some firmware reports only "Wireless Controller". The user explicitly
        // selects the device (including its address) before monitoring it.
        guard name.localizedCaseInsensitiveContains("DualSense") ||
              name.localizedCaseInsensitiveContains("Wireless Controller") ||
              (device.classOfDevice & 0x1ffc) == 0x0508 else { return nil }
        return Peer(id: address.uppercased(), name: name, connected: device.isConnected())
    }.sorted { $0.id < $1.id }
}
