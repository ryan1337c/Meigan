# 11: Assembly Height

**What to build:** Changing an assembly's Height in the panel makes its floor parts taller and lifts what rests on them. A table gets taller without its legs getting thicker.

**Blocked by:** 01 (Resize stops at contact), 04 (Hold to select a Design Assembly)

**Status:** ready-for-agent

- [x] Every part on the assembly's support grows or shrinks by the same amount
- [x] Parts resting on those, directly or through others, move by that amount and keep their size
- [x] A four-leg table gets taller with its leg thickness unchanged; a sphere on a prism rides up at the same size
- [x] Parts attached only at the sides stay where they are
- [x] The stepper, slider and keypad all work, stop at contact and show the real overall height
- [x] Height is disabled, with a short explanation, if a floor part can't grow only upwards (a sphere, a torus or a tilted part)
- [x] A change stops where touching parts would separate or overlap
- [x] Every part changes or none does
