# 04: Hold to select a Design Assembly

**What to build:** Holding an item for about half a second selects everything connected to it as one Design Assembly. Every part is highlighted and the overall dimensions are shown. Tapping one part switches to editing just that part.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] Selection is first refactored to hold a set of items plus the touched item, with single-item behaviour unchanged
- [ ] Items whose Design Collision Volumes are within 2 mm are connected, in any direction and through one another; 1 mm apart is included and 3 mm apart is excluded
- [ ] A leg, a tabletop and a lamp on top form one assembly
- [ ] The hold gives a haptic, if haptics are enabled
- [ ] Holding an unconnected item selects just that item
- [ ] A normal tap still selects one item
- [ ] Every part is highlighted, and only the overall width, depth and height are labelled
- [ ] The panel shows the overall dimensions as read-only; tickets 11 and 12 make them editable
- [ ] Tapping a part switches to editing it alone; tapping empty space deselects
- [ ] Membership stays fixed until deselection and is not saved
- [ ] Actions that don't support assemblies yet are hidden or disabled, never applied to only one part
- [ ] VoiceOver announces the selection and its part count
- [ ] Checked on a device: the hold doesn't interfere with tapping or dragging
