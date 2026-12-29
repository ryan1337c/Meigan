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
