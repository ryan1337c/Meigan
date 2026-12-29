# 02: Drag under, climb only when pointing

**What to build:** I can drag an item under a tabletop and it stays there if it fits. If it is too tall, it stops at the table. It climbs onto another item only when my finger points at that item's top surface.

**Blocked by:** None (can start immediately)

**Status:** ready-for-human

- [x] An item short enough to fit stays on its current support when dragged under another item
- [x] An item that is too tall stops at, or slides along, the obstacle and does not climb
- [x] Pointing directly at another item's Design Support Face still climbs onto it
- [x] Footprint overlap alone no longer causes a climb onto a placed item
- [x] Climbing onto real surfaces and dropping off an edge are unchanged
- [x] Existing tests that expect sideways dragging to stack are updated to the new rule
- [ ] Checked on a device: a leg can be dragged into place under a table, and a lamp onto it
