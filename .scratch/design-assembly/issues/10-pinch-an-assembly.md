# 10: Pinch an assembly

**What to build:** Pinching a selected assembly scales every part and the spacing between them evenly, so touching parts stay touching.

**Blocked by:** 04 (Hold to select a Design Assembly), 08 (Pinch a single item)

**Status:** ready-for-agent

- [x] Every part's size, and its offset from the centre of the assembly's base, scales by the same factor
- [x] A sphere on a prism still touches it after pinching down and back up
- [x] The assembly's base stays on its support
- [x] Scaling stops when any part meets an obstacle or reaches a parameter limit
- [x] Every part changes or none does
- [x] Tilted parts and tilted assemblies scale correctly
- [x] The overall dimensions update during the pinch

## Notes

- **Near-touching parts, fixed later.** Even scaling also scaled the gaps and overlaps between touching parts, so a 1.5 mm gap passed the 2 mm rule at 1.33 times the size and the next hold split the assembly. `DesignAssemblySpacing` now moves parts by just enough to stay in touch and within the 0.5 mm overlap tolerance. Sizes still scale exactly.
- If the parts can't all stay in touch, such as two equally placed legs where only one reaches the top, the pinch stops at the largest size that keeps them together.
