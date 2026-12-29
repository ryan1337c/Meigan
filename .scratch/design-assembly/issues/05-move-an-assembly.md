# 05: Move an assembly

**What to build:** After holding to select an assembly, I can keep sliding the same finger to move it, or drag it later. It moves as a rigid whole and stops at obstacles.

**Blocked by:** 02 (Drag under, climb only when pointing), 04 (Hold to select a Design Assembly)

**Status:** ready-for-agent

- [ ] Sliding after the hold moves the assembly without lifting the finger
- [ ] An assembly that is already selected can be dragged by any part
- [ ] Parts keep their exact positions relative to each other
- [ ] The assembly stops or slides when any part meets an obstacle
- [ ] Parts are never obstacles for each other
- [ ] Every part moves or none does
- [ ] Pushing against another item doesn't add it to the assembly until the next hold
- [ ] Support changes follow the single-item rules, applied to the whole assembly
- [ ] Blocked moves use the existing red tint and haptic on the whole assembly
