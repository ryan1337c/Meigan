# 13: Copy an assembly

**What to build:** With an assembly selected, Copy turns the live preview into the whole assembly. Each tap of **+** places all of it or nothing.

**Blocked by:** 03 (Copy a single item), 04 (Hold to select a Design Assembly)

**Status:** ready-for-agent

- [x] The preview, fit check, post-place suppression and placement are first refactored to work on a list of parts, with a normal new item as a list of one
- [x] The preview shows every part with its exact size, tilt and relative position; the heading follows the camera
- [x] If any part is blocked, the whole preview shows as blocked and **+** is disabled
- [x] **+** places every part or none
- [x] When there aren't enough slots, a message states how many are needed and left, such as "Needs 5 slots, 3 left"
- [x] Holding a placed copy selects it as its own assembly
- [x] Dimension controls are read-only while an assembly is previewed
- [x] Copying ends the same way as for a single item
