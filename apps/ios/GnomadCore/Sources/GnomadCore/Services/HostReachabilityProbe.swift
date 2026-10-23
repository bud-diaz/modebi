#if canImport(Network)
import Foundation
import Network

/// Short-timeout TCP reachability check for saved-but-inactive hosts. This
/// opens a bare TCP connection to a profile's RDP port -- never a real RDP
/// handshake -- purely to answer "is anything listening here," so the
/// Machines dashboard can show a truthful per-card status instead of
/// claiming "Available" for a host nobody has actually tried connecting to.
/// The currently-active profile should keep using its real, richer
/// `RDPConnectionState` rather than this probe.
public actor HostReachabilityProbe {
  private let timeoutSeconds: TimeInterval

  public init(timeoutSeconds: TimeInterval = 2) {
    self.timeoutSeconds = timeoutSeconds
  }

  public func probe(host: String, port: Int) async -> MachineAvailability {
    guard (1...Int(UInt16.max)).contains(port), let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
      return .unknown
    }
    let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
    let timeoutSeconds = self.timeoutSeconds
    return await withCheckedContinuation { continuation in
      let box = ReachabilityResultBox(continuation: continuation)
      connection.stateUpdateHandler = { state in
        switch state {
        case .ready:
          box.resume(.available)
          connection.cancel()
        case .failed, .cancelled:
          box.resume(.offline)
        default:
          break
        }
      }
      connection.start(queue: .global(qos: .utility))
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds) {
        box.resume(.offline)
        connection.cancel()
      }
    }
  }

  /// Probes every profile concurrently, keyed by id. A profile with a saved
  /// Tailscale address is reachable if *either* address answers -- a host
  /// that's only up over Tailscale shouldn't show "Offline" on the dashboard
  /// just because its LAN address didn't answer.
  public func probeAll(_ profiles: [HostProfile]) async -> [UUID: MachineAvailability] {
    await withTaskGroup(of: (UUID, MachineAvailability).self) { group in
      for profile in profiles {
        group.addTask { (profile.id, await self.probe(profile)) }
      }
      var results: [UUID: MachineAvailability] = [:]
      for await (id, availability) in group {
        results[id] = availability
      }
      return results
    }
  }

  private func probe(_ profile: HostProfile) async -> MachineAvailability {
    async let primary = probe(host: profile.host, port: profile.rdpPort)
    guard let tailscaleHost = profile.tailscaleHost, !tailscaleHost.isEmpty else { return await primary }
    async let fallback = probe(host: tailscaleHost, port: profile.rdpPort)
    let (primaryResult, fallbackResult) = await (primary, fallback)
    if primaryResult == .available || fallbackResult == .available { return .available }
    if primaryResult == .offline && fallbackResult == .offline { return .offline }
    return .unknown
  }
}

/// Guards against `NWConnection`'s state-update handler and the timeout
/// fallback both trying to resume the same continuation -- only the first
/// caller wins, the rest are no-ops.
private final class ReachabilityResultBox: @unchecked Sendable {
  private let lock = NSLock()
  private var resumed = false
  private let continuation: CheckedContinuation<MachineAvailability, Never>

  init(continuation: CheckedContinuation<MachineAvailability, Never>) {
    self.continuation = continuation
  }

  func resume(_ value: MachineAvailability) {
    lock.lock()
    defer { lock.unlock() }
    guard !resumed else { return }
    resumed = true
    continuation.resume(returning: value)
  }
}
#endif
