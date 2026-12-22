import SwiftUI

/// SwiftUI's `State`, by a name of its own.
///
/// Since the macOS 27 SDK `@State` is a macro, and its plugin only ships with
/// full Xcode. The property wrapper behind it is still there, and an alias
/// reaches it with the Command Line Tools alone.
typealias ViewState<Value> = SwiftUI.State<Value>
