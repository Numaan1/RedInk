import Foundation

/// SwiftPM nests a target's resources inside `<Target>.bundle`, so `Bundle.main`
/// returns nil for them at runtime — with a green build and a blank screen.
/// Under xtool the resources live in `Bundle.module`; a plain Xcode app target keeps
/// them in `Bundle.main`. This is the only place either is allowed to be named.
#if SWIFT_PACKAGE
package let resourceBundle: Bundle = .module
#else
package let resourceBundle: Bundle = .main
#endif
