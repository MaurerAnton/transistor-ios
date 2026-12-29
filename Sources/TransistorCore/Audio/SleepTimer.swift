// SPDX-License-Identifier: AGPL-3.0-only
//
//  SleepTimer.swift
//  TransistorCore
//
//  Complete Sleep Timer ported from BasePlayerService.kt
//  (start, extend +15m, cancel, pause/resume on playback change, countdown ticks).
//

import Foundation

public protocol SleepTimerClock: AnyObject {
    var now: Date { get }
    func schedule(every interval: TimeInterval, _ handler: @escaping () -> Void)
    func invalidate()
}

public final class RealSleepTimerClock: SleepTimerClock {
    private var timer: Timer?

    public init() {}

    public var now: Date { Date() }

    public func schedule(every interval: TimeInterval, _ handler: @escaping () -> Void) {
        invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            handler()
        }
    }

    public func invalidate() {
        timer?.invalidate()
        timer = nil
    }
}

public final class SleepTimer {
    public static let defaultDuration: TimeInterval = TransistorKeys.sleepTimerDuration

    private let preferences: PreferencesStoring
    private let clock: SleepTimerClock
    private var endDate: Date?
    private var pausedRemaining: TimeInterval = 0
    private var running: Bool = false
    private var isPaused: Bool = false

    public var onTick: ((TimeInterval, Bool) -> Void)?
    public var onExpire: (() -> Void)?

    public init(preferences: PreferencesStoring, clock: SleepTimerClock = RealSleepTimerClock()) {
        self.preferences = preferences
        self.clock = clock
    }

    public var isRunning: Bool { running }

    public var remainingTime: TimeInterval {
        guard running else { return 0 }
        if isPaused { return max(0, pausedRemaining) }
        guard let end = endDate else { return 0 }
        return max(0, end.timeIntervalSince(clock.now))
    }

    public var formattedRemainingTime: String {
        DateTimeHelper.convertToMinutesAndSeconds(seconds: remainingTime)
    }

    /// Starts or extends the sleep timer by `duration` seconds (default 15 minutes, matching BasePlayerService.startSleepTimer(continueWithPreviousTimerDuration=false)).
    public func start(extendingBy duration: TimeInterval = SleepTimer.defaultDuration) {
        let currentRemaining = remainingTime
        let total = currentRemaining + duration
        endDate = clock.now.addingTimeInterval(total)
        pausedRemaining = total
        running = true
        isPaused = false
        preferences.saveSleepTimerRunning(true)

        clock.schedule(every: TransistorKeys.sleepTimerInterval) { [weak self] in
            self?.tick()
        }
        onTick?(total, true)
    }

    /// Resumes ticking from the remaining duration (called when playback starts again, matching continueWithPreviousTimerDuration=true).
    public func resumeIfNeeded() {
        guard running && remainingTime > 0 else { return }
        resume()
    }

    /// Restores an active sleep timer from persisted player state (e.g. after app relaunch),
    /// paused at `remaining` seconds so playback resumption can continue counting down.
    public func restorePausedRemaining(_ remaining: TimeInterval) {
        guard remaining > 0 else {
            restoreFromPreferences()
            return
        }
        clock.invalidate()
        endDate = nil
        pausedRemaining = remaining
        running = true
        isPaused = true
        preferences.saveSleepTimerRunning(true)
        onTick?(remaining, true)
    }

    /// Restores persisted sleep timer running state on launch (matches BasePlayerService.onCreate).
    public func restoreFromPreferences() {
        let persistedRunning = preferences.loadSleepTimerRunning()
        if persistedRunning {
            restorePausedRemaining(SleepTimer.defaultDuration)
        } else {
            clock.invalidate()
            endDate = nil
            pausedRemaining = 0
            running = false
            isPaused = false
        }
    }

    /// Cancels the sleep timer immediately.
    public func cancel() {
        clock.invalidate()
        endDate = nil
        pausedRemaining = 0
        running = false
        isPaused = false
        preferences.saveSleepTimerRunning(false)
        onTick?(0, false)
    }

    /// Pauses the timer countdown when playback pauses, keeping remaining time intact.
    public func pause() {
        guard running && !isPaused else { return }
        pausedRemaining = remainingTime
        endDate = nil
        isPaused = true
        clock.invalidate()
    }

    /// Resumes a paused sleep timer from its stored remaining duration.
    public func resume() {
        guard running && isPaused && pausedRemaining > 0 else { return }
        endDate = clock.now.addingTimeInterval(pausedRemaining)
        isPaused = false
        clock.schedule(every: TransistorKeys.sleepTimerInterval) { [weak self] in
            self?.tick()
        }
    }

    /// Evaluates the clock and fires tick or expiration.
    public func tick() {
        guard running else { return }
        if isPaused {
            onTick?(pausedRemaining, true)
            return
        }
        let rem = remainingTime
        if rem <= 0 {
            clock.invalidate()
            endDate = nil
            pausedRemaining = 0
            running = false
            isPaused = false
            preferences.saveSleepTimerRunning(false)
            onTick?(0, false)
            onExpire?()
        } else {
            onTick?(rem, true)
        }
    }
}
