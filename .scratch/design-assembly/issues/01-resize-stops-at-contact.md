# 01: Resize stops at contact

**What to build:** When I resize a selected Design Item and something is in the way, it grows until it touches the obstacle and stops there. A leg under a tabletop can always close the last few millimetres. The panel shows the item's real size.

**Blocked by:** None (can start immediately)

**Status:** ready-for-human

- [x] A failing test first confirms the suspected cause: an oversized request is rejected outright, leaving the gap. If the cause is different, record that here before continuing.
- [x] A leg 3 mm short of a tabletop reaches contact from the stepper, slider and keypad, in cm, m, in and ft
- [x] The result is within the existing 0.5 mm overlap tolerance of contact
- [x] Resizing stops the same way at placed items, walls and scanned surfaces
- [x] The resolved size is kept in exact metres; the rounded panel text is never fed back as the size
- [x] The stepper and slider show the resolved size immediately; keypad text is left alone until the keypad closes, then reconciled
- [x] An item at contact can still be made smaller, and an already overlapping item accepts changes that reduce the overlap
- [x] A torus never skips past a blocked size to a larger valid one
- [x] The logic lives in a new pure geometry module that takes the fit check as an input and has no RealityKit or ARKit dependency
- [ ] Checked on a device: no visible gap between a leg and a tabletop

## Notes

- **Cause confirmed.** With a leg 3 mm short of a tabletop, one 5 mm step left the height at exactly 70 cm: the request was rejected outright.
- **Second cause found.** For every shape except the cuboid, the 0.5 mm tolerance was applied by scaling the whole collision hull, so a 70 cm × 5 cm cylinder could sink about 7 mm into a tabletop. The tolerance now comes off each measured overlap.
- **Scanned surfaces overhead, fixed later.** Other shapes, and tilted cuboids, stopped 1.5 cm below a scanned surface above them, because the scene check raised the whole item by the supporting-surface margin. A hit on the raised item now counts only if the item where it really is touches something too (`DesignSceneMeshCheck`). Tested with made-up scan triangles, not on a device.
- Scanned bumps up to 3 cm above the support are ignored under a tilted item if the raised item clears them. If the raised item touches anything that low, they all count, so low objects still block.
