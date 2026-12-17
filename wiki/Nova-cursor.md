# Nova’s cursor

Nova can point, hover, click and scroll while your own mouse or trackpad stays free. Look for the purple arrow labeled **Nova**. Its tip is the destination. The tag stays out of the way near screen edges. You can click through both. Nova can still bring another app forward, so check which app has keyboard focus before you resume typing.

Earlier versions marked controls with ink, pressed buttons by name and aimed scrolling at a window’s center. The cursor adds an independent position and makes the destination visible. Existing drawing commands still work. There is no migration or new permission to enable for the pointer itself.

The [cursor preview](https://github.com/culpen90/Nova/blob/main/docs/images/nova-cursor.png) shows the tip over **Blueberry** while the text field still has a selection. The test harness allowed capture of its own cursor panel for this screenshot. Nova normally excludes the overlay from sharing where macOS supports that option. If you are checking whether input reached a window, use the fixture’s hover and scroll receipts below. A screenshot alone only shows the position of the pointer.

## Try it without controlling another app

Use a [build containing this change](https://github.com/culpen90/Nova#build-on-apple-silicon) on an unlocked Apple silicon Mac. Open chat with **Control–Option–N**. Type a request and press Return, or use **Control–Option–Space** for voice after granting Microphone access. Use the wake name if required in Settings. Both paths send the [complete request to local Qwen](https://github.com/culpen90/Nova/wiki/Natural-requests). These examples show the intended results when the matching tools run. Check the proposed destination, choose **Allow once** when appropriate, then verify the pointer and activity receipt. A text answer alone does not move the cursor.

| Request | What to look for |
| --- | --- |
| “Show your cursor” | A hidden pointer appears at the center of the display under your mouse. A visible one stays where it is. |
| “Move your cursor to the top right” | The pointer glides to the inset corner. Move your own mouse elsewhere. Nova’s pointer stays put. |
| “Move your cursor to 300, 200” | Its tip lands 300 points right and 200 points down from the top-left corner of the display under your mouse. Use points, including on Retina displays. |
| “Move your cursor to my cursor” | Nova samples your pointer once. Subsequent mouse movement leaves Nova’s position unchanged. |
| “Circle your cursor” | The circle surrounds Nova’s tip. “Circle my cursor” or “Circle the cursor” still marks your physical mouse. |
| “Point to the microphone button” | With chat active, Nova moves to its own voice control and draws an outline and arrow. No microphone starts. |
| “Hide your cursor” | The pointer disappears. Existing ink stays until dismissed or expired. |

Use **Control–Option–K** to clear text, drawings and the cursor. **Control–Option–Period** stops voice and cancels pending work as well. Neither shortcut reverses an action already delivered. The menu bar offers **Clear Overlay** and **Stop Everything**. Freehand drawing uses the physical pointer and retires Nova’s cursor. Press Esc to finish drawing before requesting another move.

Under **Nova → Settings → Voice and overlay**, the **Hide answers, marks and cursor** picker defaults to 25 seconds. Choose 10 seconds, one minute or **Only when dismissed** instead. The preference survives a relaunch. A completed move or mark schedules the shared ink and cursor timeout using the current value. A reply has its own reading timer. The position itself lives in memory and is discarded on dismissal, timeout, Stop, sleep, screen lock, display reconfiguration or quit. A typed or spoken destination can still appear in [chat history](https://github.com/culpen90/Nova#how-it-works).

## Use it in a supported app

Allow Nova in **System Settings → Privacy & Security → Accessibility** for controls, hovering and scrolling. A rebuild can require renewed permission. You do not need Screen Recording for these actions. If you enable visual search, optional Screen Recording lets Nova find text for pointing only. A screenshot match cannot supply a hover, click or scroll position.

Start with a disposable window and a harmless button. The examples below use the test fixture’s **Blueberry** button. Substitute the exact accessible name of a button in your app. Avoid purchase, send, delete, credential and confirmation controls.

1. Switch to the target app and keep its window visible. Ask “List the buttons” to check the labels. You can return to Nova’s chat. It remembers the last regular app and can bring it back to the front.
2. Say “Move your cursor to the Blueberry button”. The pointer alone moves. “Point to Blueberry” also draws an outline and arrow. The pointer does not activate buttons along its path.
3. Say “Hover over Blueberry”. Check the target and step, then choose **Allow once**. Nova sends one native mouse move to that app’s window. Some apps reveal menus or previews. Others ignore synthetic movement or consult the physical pointer. A hover receipt confirms dispatch only.
4. With the pointer still visible, say “Click there”. Verify **Click “Blueberry”** and the app in the review. Choose **Cancel** to send nothing. To try a complete request, say “Move your cursor to Blueberry then click there”. When Qwen proposes both steps together, the entire group waits for one approval. If it requests a click after a move has finished, check the new review separately. A brief turquoise ring acknowledges a successful press or sent wheel event.
5. To aim at a scrollable pane, move Nova’s cursor to a position within it and say “Scroll down”. Nova uses the current eligible position inside the same app’s focused window. Otherwise it aims at the window center. A missing or unverified window stops the action. Review the proposed scroll before allowing it.

A normal named click also moves Nova’s cursor. Presses and hovers require an exact, unique, pressable Accessibility control. Nova does not click arbitrary pixels, turn OCR into a button, or use the physical mouse as a fallback. “Click that” can still refer to a named button marked by a circle, box or underline. “Click there” specifically needs a cursor reference. A line, a position alone, an expired reference or a mark in another app cannot supply the required button. After a scroll or press, name the button again.

**Always Allow** skips reviews across the app, including hovers and clicks. It does not grant macOS permissions, unlock the screen or bypass target checks. Keep it off while testing. Turn it off in chat or in **Settings → Action approvals**. The 90-second approval deadline is independent of the overlay timeout. A separate “Click there” can become stale while the review is on screen. Cancel, point again and check the new request. If a sequence stops midway, inspect any already completed steps before retrying.

## How Nova chooses and verifies a destination

### From a request to a reviewed action

[Intent.action(for:)](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Intent.swift) validates structured calls for moves, pointing, drawing, hiding and hovering. Showing the cursor is a move with an empty destination. Coordinate commas are part of the tool argument. A [typing value](https://github.com/culpen90/Nova/wiki/Parsing-literal-text) containing “move your cursor then click there” remains data. Check the proposed tools because the model can misunderstand dictation.

[Agent.ask](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Agent.swift) calls [Desktop.resolveReferences](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Desktop.swift) before choosing the approval path. When Qwen requests a relative target such as `there`, a standalone reference takes its label from a current mark in the request’s app. In a sequence, “click there” borrows only the immediately preceding move, point or hover label. Execution still needs the actual named element from that step. A partial name might suffice to point but fail an exact chained press. Use the full label.

| Action | Requests review by default | Identifies a target app in review | How it can affect the desktop |
| --- | --- | --- | --- |
| Move, show, point | Yes | No | Position the indicator. A label lookup can activate the target app. |
| Hide | No | No | Dismiss the pointer. |
| Hover | Yes | Yes | Send a mouse move to the verified window. |
| Click or resolved pointed click | Yes | Yes | Perform one Accessibility press. |
| Scroll | Yes | Yes | Send a six-line wheel event in one direction. |

A group containing any reviewed action waits in full. [Qwen](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Qwen.swift) cannot request the internal pointed-click action directly. It can ask to list controls, examine the returned labels, then request a point. Only the live accessible target can supply a reference. If Qwen supplies a specific button label instead of `there`, that is an ordinary named click. Verify the name carefully.

### From a location to a visible pointer

1. Desktop resolves a screen landmark, Nova’s own UI anchor, an accessible control or an optional visual search result. It keeps the source alongside the frame. Only deliberate landmarks and accessible controls can anchor a scroll. Only pressable AX elements supply follow-up buttons.
2. [Geometry.swift](https://github.com/culpen90/Nova/blob/main/Sources/NovaCore/Geometry.swift) converts display-relative destinations to global AppKit points. Top and left edges count. Right and bottom edges belong to the next display or are out of bounds. A monitor left of the primary display can have a negative global x. Do not multiply by a Retina scale factor.
3. [Overlay.moveCursor](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Overlay.swift) owns a small, nonactivating panel on the main actor. It ignores mouse events and cannot become key. [CursorView](https://github.com/culpen90/Nova/blob/main/Sources/Nova/CursorView.swift) computes the exact local tip after the window is positioned. It turns the arrow and badge inward near the edge without changing the destination. The name distinguishes it without relying on color. Chat receipts describe the actions without requiring the pointer to take keyboard focus.
4. Motion starts at the previous position on the same screen or at the destination screen’s center. Elapsed time bounds the animation to about a third of a second under normal load. macOS **Reduce Motion** skips the glide. A position becomes usable only when the move finishes. A revision change or task cancellation during travel prevents the old move from restoring a cleared pointer. The timeout resumes after travel. The existing [app lifecycle handlers](https://github.com/culpen90/Nova/blob/main/Sources/Nova/AppDelegate.swift) clear the overlay on sleep, lock or display reconfiguration.

### From a pointer to real input

A successful named move stores the target app, accessible item and overlay revision. For a follow-up, Desktop checks the current revision, process and bundle identity, label, element identity and original position. A different button with the same title must not inherit the old request. Presses and hovers scan again after movement to catch a changed label, duplicate, disabled control or button that moved out from under the cursor.

[AX.verifyHit](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Accessibility.swift) flips the global y coordinate about the primary screen height. It tests the topmost accessible element and walks at most 24 levels to match a button or the focused window. A child label can belong to a button. An unrelated element, secure field, foreign process or missing ancestor blocks input. A hit can reject an action but can never create a new click target. Nova checks cancellation, lock and foreground ownership before dispatch. Keyboard and selection operations retain their separate secure-field protections.

For a press, Nova invokes AXPress once. A timeout may occur after an app has acted. Inspect the app before retrying. For a hover or wheel event, [CursorEvent.make](https://github.com/culpen90/Nova/blob/main/Sources/Nova/CursorEvent.swift) verifies the window number and owning process, reads window bounds without capturing pixels and builds a window-addressed event. Sending a plain wheel event to a PID can leave AppKit with window number zero. The event can reach the process without reaching a view.

The sender converts the tip to a top-left window offset and accounts for AppKit’s y flip when bridging a foreign window’s event into Core Graphics. Resetting the global event location afterward can erase the local offset. The wheel carries line, fixed-point and pixel deltas from the system’s six-line event. Only the final event goes to the intended PID. Nothing warps the hardware pointer or posts global mouse down or mouse up events. Apps that depend on hardware tracking, custom canvases or other event conventions may not react. A window or control can still change immediately after a check. Keep the target still and stop if it changes unexpectedly.

## Diagnose unexpected results

| Symptom | Check and recover |
| --- | --- |
| The pointer is missing | Finish freehand drawing, unlock the Mac and try “Show your cursor”. Check the timeout in [Preferences](https://github.com/culpen90/Nova/blob/main/Sources/Nova/Preferences.swift). A hardware pointer in a screenshot is a separate setting. |
| A coordinate is rejected or appears on another screen | Put your physical pointer on the desired display and try “Move your cursor to 0, 0”. Use values strictly less than the display’s width and height. |
| Nova says to name a control | Check the last mark, app and timeout. Try “List the buttons”, then give the full unique name. Visual text, the physical pointer and empty space cannot become buttons. |
| The button is covered or changed | Close unrelated popovers, restore focus, check that the button is enabled and point again. Leave protected controls alone. Never substitute a global click for a failed verification. |
| A hover or wheel appears to do nothing | Confirm the app’s Accessibility permission and the active window. Place the pointer inside a scrollable area away from the end. The receiving app may ignore the event. Test the disposable window below to separate routing problems from app-specific behavior. |
| A review times out or the app changes mid-plan | Cancel any outstanding request, inspect completed effects and start again with a fresh label. Use Control–Option–Period to stop work immediately. |

## Verify and maintain the feature

From the repository root follow the [build prerequisites](https://github.com/culpen90/Nova#build-on-apple-silicon). Prepare the pinned speech dependencies even for cursor-only tests. Use a signed-in, unlocked desktop. No test grants permissions.

```sh
./Scripts/prepare.sh
swift test -j 4 --filter CursorTests
NOVA_LIVE=1 swift test -j 4 --filter ControlTests/testControlWindow
swift test -j 4
NOVA_LIVE=1 swift test -j 4
```

- [CursorTests.swift](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/CursorTests.swift) checks tool boundaries and both typed and simulated voice review using scripted Ollama responses, a temporary journal and a substitute executor. A private preference suite also checks that the hover warning requires acknowledgment and that an automatic move-and-click plan still contains the guarded reference. It also tests negative display origins, the real click-through panel, independent drawings, cancellation and expiry. Set `NOVA_RENDER` to an existing directory to export `cursor.png` from the view alone. Remove the exported image when finished.
- [ControlTests.testControlWindow](https://github.com/culpen90/Nova/blob/main/Tests/NovaCoreTests/ControlTests.swift) requires Accessibility for the test host and temporarily activates a [disposable AppKit fixture](https://github.com/culpen90/Nova/blob/main/Tests/Fixtures/ControlWindow.swift). Keep your mouse still during the comparison. A separate scroll view must receive the off-center point and move its document down. The window must report hover over Blueberry with no press. Hiding the cursor or moving the button must invalidate pending clicks. The test waits for the restored frame and hit to agree, then checks a fresh press, the unchanged hardware pointer and rejection of typing in a secure field.
- The fixture writes only temporary test receipts. The parent terminates it and removes the temporary directory. The fixture exits independently after 20 seconds if interrupted. A skipped case means the relevant live behavior remains unverified. The full live suite also requires local Ollama and a [supported Qwen model](https://github.com/culpen90/Nova/wiki/Natural-requests). The simulated display tests cannot verify a physical multi-monitor setup.

Before changing cursor geometry, confirm the drawn tip maps back to the requested screen point on both sides of a display boundary. Before changing event construction, verify receipt and document movement in the other process. A successful call to post the event proves neither. Keep click eligibility separate from drawing and OCR. Run the [documentation checks](https://github.com/culpen90/Nova/wiki/Documentation-checks) after committing.

To return to the previous build, quit Nova and restore the earlier app bundle. No cursor data needs migration. Recheck Accessibility after replacing the app. Restoring the app cannot undo actions in another application or remove commands already recorded in chat.
