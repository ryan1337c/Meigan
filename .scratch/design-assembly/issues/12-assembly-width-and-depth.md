# 12: Assembly Width and Depth

**What to build:** Changing an assembly's Width or Depth in the panel stretches its wide parts and moves the others with the edges. A table gets wider and its legs follow.

**Blocked by:** 11 (Assembly Height)

**Status:** ready-for-agent

- [x] Width and depth follow the axes of the item that was held
- [x] Parts wider than half the assembly along that axis stretch by the change
- [x] Other parts keep their size and their distance from the nearest edge; centred parts stay centred
- [x] A four-leg table gets wider with its leg size and insets unchanged
- [x] A pedestal table keeps its leg centred
- [x] The stepper, slider and keypad all work, stop at contact and show the real overall size
- [x] A control is disabled, with a short explanation, if it would stretch a part that can't stretch along that axis alone or isn't aligned with it
- [x] A tabletop made of two halves can't be pulled apart
- [x] Width and Depth are enabled or disabled independently
- [x] Every part changes or none does
