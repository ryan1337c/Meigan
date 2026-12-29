# 09: Joystick for assemblies

**What to build:** With an assembly selected, the joystick turns and tilts it as one rigid object around its centre.

**Blocked by:** 04 (Hold to select a Design Assembly), 07 (Joystick for single items)

**Status:** ready-for-agent

- [x] The assembly rotates about its overall bounding-box centre
- [x] Its lowest point stays at the contact height
- [x] Parts keep their positions and orientations relative to each other after repeated rotation
- [x] Parts are never obstacles for each other
- [x] If any part is blocked, the whole assembly turns red and every part reverts on release
- [x] Settling on 15° steps applies to the assembly as a whole
- [x] The Rotation tab is not offered for assemblies
