---
worth: later
where: Sources/ControlAppKit/ControlAppCoordinator.swift:302
added: 2026-12-09
---
# stale trigger follow-up can clear a newer follow-up flag

A microphone follow-up scheduled before `stop()` is not cancelled; it runs, clears
`triggerConfirmationPending` and then does nothing because `isRunning` is false. If the app starts
again within 0.2 s and a new microphone trigger schedules a second follow-up, the stale job can clear the
new job's flag first, letting a third microphone trigger schedule one more follow-up. Impact is one or
two extra evaluations, bounded and self-correcting; no stuck flag and no wrong switch, because any tick
confirms a pending candidate. Worth revisiting only if stop/start ever becomes a normal runtime
operation rather than app termination: the fix would capture a generation counter that `stop()` bumps and
have the closure return when it no longer matches. Surfaced in the final review of the microphone-latency
fix on `fix/microphone-trigger-confirmation`.
