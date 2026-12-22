// Copyright (c) 2020, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the OpenEmu Team nor the
//       names of its contributors may be used to endorse or promote products
//       derived from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
// WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
// DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
// (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
// LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
// ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import SwiftUI

extension NSNotification.Name {
    static let OELibrarySplitViewResetSidebar = NSNotification.Name("OELibrarySplitViewResetSidebar")
}

/// The Library category: the sidebar next to the games of what is selected there.
final class LibraryGamesViewController: NSSplitViewController {
    
    private static let skipDiscGuideMessageKey = "OESkipDiscGuideMessageKey"
    private lazy var discGuideMessageSystemIDs: [String?] = []
    
    private let sidebarMinWidth: CGFloat = 105
    private let sidebarDefaultWidth: CGFloat = 200
    private let sidebarMaxWidth: CGFloat = 450
    private let collectionViewMinWidth: CGFloat = 495
    
    private let sidebar: SidebarModel
    private let importer: ImportModel
    private let gamesController: GamesViewController
    
    init(database: OELibraryDatabase) {
        sidebar = SidebarModel(database: database)
        importer = ImportModel(database: database)
        gamesController = GamesViewController(database: database)
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        let sidebarController = NSHostingController(rootView: SidebarView(model: sidebar, importer: importer))
        sidebarController.sizingOptions = []
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarController)
        sidebarItem.minimumThickness = sidebarMinWidth
        sidebarItem.maximumThickness = sidebarMaxWidth
        sidebarItem.canCollapse = false
        addSplitViewItem(sidebarItem)
        
        let gamesItem = NSSplitViewItem(viewController: gamesController)
        gamesItem.minimumThickness = collectionViewMinWidth
        gamesItem.titlebarSeparatorStyle = .line
        addSplitViewItem(gamesItem)
        
        sidebar.selectionDidChange = { [weak self] in self?.showSelectedCollection() }
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
        
        setUpSplitViewAutosave()
        showSelectedCollection()
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.titlebarSeparatorStyle = .automatic
    }
    
    override func viewWillDisappear() {
        super.viewWillDisappear()
        view.window?.titlebarSeparatorStyle = .line
    }
    
    // MARK: - Split View
    
    private func setUpSplitViewAutosave() {
        
        if splitView.autosaveName != nil && !(splitView.autosaveName == "") {
            return
        }
        
        let autosaveName = "OELibraryGamesSplitView"
        
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames \(autosaveName)") == nil {
            splitView.setPosition(sidebarDefaultWidth, ofDividerAt: 0)
        }
        
        splitView.autosaveName = autosaveName
        
        NotificationCenter.default.addObserver(self, selector: #selector(resetSidebar), name: .OELibrarySplitViewResetSidebar, object: nil)
    }
    
    @objc func resetSidebar() {
        splitView.setPosition(sidebarDefaultWidth, ofDividerAt: 0)
    }
    
    // MARK: - Actions
    
    @IBAction func newCollection(_ sender: Any?) {
        _ = sidebar.addCollection()
    }
    
    @IBAction func selectSystems(_ sender: Any?) {
        NotificationCenter.default.post(name: .chooseSystems, object: nil)
    }
    
    func makeNewCollection(with games: [OEDBGame]) {
        _ = sidebar.addCollection(with: games)
    }
    
    @IBAction func switchToGridView(_ sender: Any?) { gamesController.setViewMode(.grid) }
    @IBAction func switchToListView(_ sender: Any?) { gamesController.setViewMode(.list) }
    @IBAction func search(_ sender: NSSearchField?) { sender.map { gamesController.search($0.stringValue) } }
    @IBAction func changeGridSize(_ sender: Any?) { gamesController.changeGridSize(sender) }
    @IBAction func decreaseGridSize(_ sender: Any?) { gamesController.decreaseGridSize(sender) }
    @IBAction func increaseGridSize(_ sender: Any?) { gamesController.increaseGridSize(sender) }
    
    private func showSelectedCollection() {
        
        let selectedItem = sidebar.selectedItem
        gamesController.show(selectedItem as? GameCollectionViewItemProtocol)
        
        // For empty collections of disc-based games, display an alert to compel the user to read the disc-importing guide.
        // Delay disc alert by 200 ms to allow navigating past disc-based systems with arrow keys in the sidebar without triggering the alert.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) {
            guard self.sidebar.selectedItem === selectedItem else { return }
            
            if let system = selectedItem as? OEDBSystem,
               system.plugin?.supportsDiscsWithDescriptorFile ?? false,
               system.games.isEmpty,
               !self.discGuideMessageSystemIDs.contains(system.systemIdentifier),
               !UserDefaults.standard.bool(forKey: Self.skipDiscGuideMessageKey),
               let window = self.view.window {
                
                let alert = NSAlert()
                alert.messageText = NSLocalizedString("Have you read the guide?", comment: "")
                alert.informativeText = NSLocalizedString("Disc-based games have special requirements. Please read the disc importing guide.", comment: "")
                alert.alertStyle = .informational
                alert.addButton(withTitle: NSLocalizedString("View Guide in Browser", comment: ""))
                alert.addButton(withTitle: NSLocalizedString("Dismiss", comment: ""))
                
                alert.beginSheetModal(for: window) { result in
                    if result == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(.userGuideCDBasedGames)
                    }
                }
                
                self.discGuideMessageSystemIDs.append(system.systemIdentifier)
            }
        }
    }
}

extension LibraryGamesViewController: LibrarySubviewControllerGameSelection {
    
    var selectedGames: [OEDBGame] {
        gamesController.selectedGames
    }
}
