import UIKit

@MainActor
final class PageTransitionQueue {
    private var isTransitioning = false
    private var pendingDate: Date?
    private weak var suspendedPan: UIPanGestureRecognizer?

    func enqueueIfBusy(_ date: Date) -> Bool {
        pendingDate = isTransitioning ? date : nil
        return isTransitioning
    }

    func canCommit(_ date: Date) -> Bool {
        pendingDate == nil || pendingDate == date
    }

    func beginInteractiveTransition() {
        isTransitioning = true
    }

    func beginProgrammaticTransition(in pager: UIPageViewController) {
        isTransitioning = true
        let scrollView = pager.view.subviews.compactMap { $0 as? UIScrollView }.first
        guard let pan = scrollView?.panGestureRecognizer, pan.isEnabled else { return }
        pan.isEnabled = false
        suspendedPan = pan
    }

    func finish(_ move: @escaping (Date) -> Void) {
        suspendedPan?.isEnabled = true
        suspendedPan = nil
        isTransitioning = false
        guard pendingDate != nil else { return }

        // UIKit must finish updating its visible controllers before another page is installed.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isTransitioning, let date = self.pendingDate else { return }
            self.pendingDate = nil
            move(date)
        }
    }
}
