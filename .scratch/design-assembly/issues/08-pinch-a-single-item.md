# 08: Pinch a single item

**What to build:** With an item selected, pinching two fingers scales it evenly. Its base stays on its support, and it stops at contact.

**Blocked by:** 01 (Resize stops at contact), 07 (Joystick for single items)

**Status:** ready-for-agent

- [x] Every shape parameter scales by the same factor, for every Design Shape
- [x] The centre of the base stays in place, and tilted items keep their contact height
- [x] Growth stops at contact, or when any parameter reaches its limit
- [x] Shrinking stops when any parameter reaches its limit
- [x] The panel and dimension labels show the real size during the pinch
- [x] One-finger dragging and two-finger pinching never run at the same time
- [x] Pinching does nothing without a selection
