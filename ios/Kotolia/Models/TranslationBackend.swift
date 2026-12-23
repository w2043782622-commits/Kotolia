import Foundation
import Metal

enum TranslationBackend: String {
  case cpu, metal

  #if targetEnvironment(simulator)
  // The simulated Metal device traps on llama.cpp buffer transfers during decode.
  static let metalAvailable = false
  #else
  static let metalAvailable = MTLCreateSystemDefaultDevice() != nil
  #endif

  static var current: Self {
    UserDefaults.standard[.translationBackend] != .cpu && metalAvailable ? .metal : .cpu
  }
}
