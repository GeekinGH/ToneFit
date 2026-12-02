//
//  ToneOperationQueue.swift
//  ToneZero
//
//  Serializes device operations that move real system tone files.
//

import Foundation

/// One FIFO chain for every operation that touches the device's tone files.
///
/// A tap on the home screen and — in a future release — an AppIntent or
/// Shortcut can ask for a silence, check or restore at the same moment. Each
/// of those reads moves three files out of their system folder and writes them
/// back. Running two at once could move the same file twice and leave it
/// stranded in Media, so requests are queued rather than dropped.
///
/// The queue is main-actor bound, matching `CallRecordingToneService`, so no
/// extra locking is needed. `enqueue` carries the wrapped operation's value
/// back to the caller, which lets the preview read return its `ToneReadout`.
@MainActor
final class ToneOperationQueue {
    private var tail: Task<Void, Never>?

    func enqueue<T>(_ operation: @escaping @MainActor () async -> T) async -> T {
        let previous = tail
        // `current` carries the result; `tail` is only a join handle so the
        // next caller waits for this one to finish, including its cleanup.
        let current = Task { () -> T in
            await previous?.value
            return await operation()
        }
        tail = Task { _ = await current.value }
        return await current.value
    }
}
