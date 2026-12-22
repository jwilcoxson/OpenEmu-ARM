// Copyright (c) 2021, OpenEmu Team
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

import Cocoa
import Finite

final class SetupAssistant: NSViewController {
    
    private enum State: Int {
        case videoIntro, welcome, lastScreen, end
    }
    
    static let hasFinishedKey = "setupAssistantFinished"
    private static let videoIntroductionDuration: TimeInterval = 10
    
    @IBOutlet private var replaceView: NSView!
    @IBOutlet private var welcomeView: NSView!
    @IBOutlet private var lastStepView: NSView!
    
    var completionBlock: (() -> Void)?
    
    private let viewTransition: CATransition = {
        let viewTransition = CATransition()
        viewTransition.type = .fade
        viewTransition.subtype = .fromRight
        viewTransition.timingFunction = CAMediaTimingFunction(name: .default)
        viewTransition.duration = 1
        return viewTransition
    }()
    private var fsm = StateMachine<State>(initial: .videoIntro) { c in
        c.allow(from: .videoIntro, to: .welcome)
        c.allow(from: .welcome, to: [.videoIntro, .lastScreen])
        c.allow(from: .lastScreen, to: [.welcome, .end])
        c.allow(from: .end, to: .lastScreen)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        replaceView.wantsLayer = true
        replaceView.animations = ["subviews" : viewTransition]
        
        setUpFiniteStateMachine()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.videoIntroductionDuration) { [weak self] in
            self?.nextEvent(nil)
        }
    }
    
    @IBAction private func backEvent(_ sender: Any?) {
        if let state = State(rawValue: fsm.state.rawValue-1) {
            try? fsm.transition(to: state)
        }
    }
    
    @IBAction private func nextEvent(_ sender: Any?) {
        if let state = State(rawValue: fsm.state.rawValue+1) {
            try? fsm.transition(to: state)
        }
    }
    
    private func setUpFiniteStateMachine() {
        
        // Video introduction
        
        fsm.onTransitions(from: .videoIntro, to: .welcome) { [unowned self] in
            dissolveToView(welcomeView)
        }
        
        // Welcome screen
        
        fsm.onTransitions(from: .welcome, to: .lastScreen) { [unowned self] in
            goForwardToView(lastStepView)
        }
        
        // Last screen
        
        fsm.onTransitions(from: .lastScreen, to: .welcome) { [unowned self] in
            goBackToView(welcomeView)
        }
        
        // This is the end, beautiful friend
        
        fsm.onTransitions(from: .lastScreen, to: .end) { [unowned self] in
            // Mark setup done
            UserDefaults.standard.set(true, forKey: Self.hasFinishedKey)
            
            if let completionBlock = completionBlock {
                completionBlock()
            }
        }
    }
    
    // MARK: - View switching
    
    private func goBackToView(_ view: NSView) {
        switchToView(view, transitionType: .push, transitionSubtype: .fromLeft)
    }
    
    private func goForwardToView(_ view: NSView) {
        switchToView(view, transitionType: .push, transitionSubtype: .fromRight)
    }
    
    private func dissolveToView(_ view: NSView) {
        switchToView(view, transitionType: .fade)
    }
    
    private func switchToView(_ view: NSView, transitionType: CATransitionType, transitionSubtype: CATransitionSubtype? = nil) {
        viewTransition.type = transitionType
        viewTransition.subtype = transitionSubtype
        
        view.frame = replaceView.frame
        
        if replaceView.subviews.isEmpty {
            replaceView.animator().addSubview(view)
        } else if let oldView = replaceView.subviews.first {
            replaceView.animator().replaceSubview(oldView, with: view)
        }
    }
}
