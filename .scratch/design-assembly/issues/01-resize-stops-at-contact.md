# 01: Resize stops at contact

**What to build:** When I resize a selected Design Item and something is in the way, it grows until it touches the obstacle and stops there. A leg under a tabletop can always close the last few millimetres. The panel shows the item's real size.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] A failing test first confirms the suspected cause: an oversized request is rejected outright, leaving the gap. If the cause is different, record that here before continuing.
- [ ] A leg 3 mm short of a tabletop reaches contact from the stepper, slider and keypad, in cm, m, in and ft
- [ ] The result is within the existing 0.5 mm overlap tolerance of contact
- [ ] Resizing stops the same way at placed items, walls and scanned surfaces
- [ ] The resolved size is kept in exact metres; the rounded panel text is never fed back as the size
- [ ] The stepper and slider show the resolved size immediately; keypad text is left alone until the keypad closes, then reconciled
- [ ] An item at contact can still be made smaller, and an already overlapping item accepts changes that reduce the overlap
- [ ] A torus never skips past a blocked size to a larger valid one
- [ ] The logic lives in a new pure geometry module that takes the fit check as an input and has no RealityKit or ARKit dependency
- [ ] Checked on a device: no visible gap between a leg and a tabletop
