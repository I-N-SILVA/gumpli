# Gumpli motion

Motion should explain a state change or respond to an action. It never delays capture, persistence, copy or paste, and it never causes clipboard reads by itself.

| Interaction | Treatment |
|---|---|
| Card hover | 1.2% lift in scale, 2 pt rise and a quiet shadow; no layout change |
| Card press | Compress to 98.5%; action runs immediately |
| Selection | Ring settles over 160 ms; no animated search-result reordering |
| Detail change | 160 ms dissolve with 5 pt travel |
| Completed copy/save | Feedback banner enters; mascot makes one 380 ms squash-and-settle response |
| Capture state | Persistent text and icon; no looping pulse or celebratory error animation |
| Onboarding | Step pill changes and a short page dissolve; footer adapts when actions cannot fit |
| Search focus | Quiet focus ring settles over 160 ms |
| Copy button | Confirmed success changes Copy to Copied for 1.6 seconds; failed actions never trigger it |

The shared SwiftUI implementation lives in `GumpliMotion.swift`. Native tray transitions retain their existing cancellation/epoch logic. Reduce Motion removes transforms and reaction keyframes; hover brightness and explicit state text remain available. Sound preferences remain independent.

Review pointer, keyboard, repeated actions and interrupted transitions on physical devices before release. Automated tests verify underlying actions; native UI checks verify that feedback does not replace an action or conceal a failure.
