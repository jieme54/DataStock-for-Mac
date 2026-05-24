import Combine
import Foundation
import SwiftUI

final class WindowChromeState: ObservableObject {
    @Published var columnVisibility: NavigationSplitViewVisibility = .all

    var isSidebarVisible: Bool {
        columnVisibility != .detailOnly
    }

    func toggleSidebar() {
        columnVisibility = isSidebarVisible ? .detailOnly : .all
    }
}
