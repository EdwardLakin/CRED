# CRED native voice reliability — release gate

The TestFlight 6.1 crash alert establishes that the app terminated; it does not identify the exception. Obtain the shared TestFlight crash report or .ips to correlate it with the exact build. The previous per-recognition-cycle tap removal/installation and per-buffer UI task dispatch are avoidable audio lifecycle risks, not a confirmed diagnosis.

## Implementation
- Arm one signed-in voice service on foreground login/launch after microphone/speech consent; keep it armed across report navigation and screen lock. Device-only use remains opt-in. The dashboard and capture screen expose Pause/Resume, Settings can disable hands-free, logout stops audio, and no background start from a terminated app is promised.
- One microphone tap per engine; swap on-device speech requests under a lock, fence obsolete callbacks, recycle idle recognition and bound retries. Prefer Bluetooth HFP when available; pause on disconnect or audio service reset. Only commands preceded by the chosen name (optionally with “Hey”) or within an explicit follow-up window are interpreted.
- Use ProFixIQ technician Voice A (Kokoro 1.0 af_heart, speaker 3, 24kHz) with the same version-pinned SherpaOnnx package and checksum-verified model resource. No default system-voice fallback. Model resources increase installation size.
- Capture into the selected editable inspection only. A confirmed finding is durably written to the narrow voice journal before confirmation and projected into the captured-items list. Replay into the fully protected archive upon unlock or reopening. Journal protection is until first user authentication (required for a locked-device write); photos, full report and signatures retain complete file protection. No ambient transcript/audio is written. Manual editing, approval and syncing are blocked while unapplied deltas remain.
- Subscriptions and team infrastructure are outside this change.

## Required before merging / TestFlight
- Swift package tests, simulator application build and report tests via ios/Release/build.sh. Build with the pinned model and verify VoiceAModel resource and signed IPA size. No iOS SDK is available on the current Linux executor.
- Use real iPhone TestFlight: grant permissions, login, verify wake listening on dashboard and report, pause/resume, sign out, sign in, then lock for at least 10 minutes. Say CRED, new item, bathroom flooring, add note, and save item; verify saved item count and text appear immediately on unlock. Repeat several recognition rotations and inspect for duplicate items, crash or battery/heat issue.
- Test AirPods and speaker; answer a call, disconnect/reconnect headset, deny mic or speech permissions, toggle hands-free off, and verify no unintended restart. Verify no incorrect report is modified when navigating. Test camera and editor cancellation, approved report read-only, revision editing and sync after unlock.
- Test Airplane Mode with a preloaded inspection. Force quit after a confirmed locked capture, reopen after unlock, and verify exactly one saved item. Verify pending unconfirmed finding remains recoverable and doesn't increment report count.
- Test spoken Voice A from speaker and AirPods. Compare to ProFixIQ on actual device. Check audio interruption, music mixing, response timing and thermal performance.
- Apple background audio can continue an active permitted session while locked; iOS may stop it for OS reasons. Force-quit, reboot and revoked permissions require reopening/rearming. Camera requires unlock/foreground.

## CRED Voice device checks

- From Settings → CRED Voice, test a new name three times, including one wrong name and a command. Verify the score, no report changes and no photos. Cancel mid-test and background the app. Confirm the test microphone stops.
- Apply and save, reopen the app and test both forms on the dashboard and during capture. Verify the previous name no longer works. Discard a second edit and check the saved name remains.
- Test 5, 10, 15 and 30 seconds after a reply. Start speaking just before expiry, then retry after silence beyond the window. Verify “go to sleep” resets immediately.
- Check manually paused and disabled listeners stay off after leaving Settings. Repeat with AirPods and with the phone locked.
