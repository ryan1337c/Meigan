# Design Assemblies, flush contact, and copy

Status: ready-for-agent

## Problem Statement

In Design Mode I want to build furniture out of simple shapes, such as a table from a tabletop and four legs. Three things get in the way:

- **Items won't quite touch.** When I put a leg under a tabletop and increase its height, it stops short and leaves a visible gap, as if there were an invisible wall.
- **I can't treat the finished table as one thing.** Moving, turning or resizing it means handling every part separately.
- **I can't reuse a shape.** To place four identical legs, I have to set up each one again.

## Solution

- Resizing an item grows it until it touches whatever is in the way, then stops there.
- Holding a finger on an item selects everything connected to it as one **Design Assembly**, which I can move, turn, tilt, resize, copy or delete.
- A Copy button turns the live preview into what I copied, and the existing **+** button places as many copies as I want.
- Pinching resizes the selection, and an on-screen joystick rotates it.

## User Stories

### Flush contact

1. As a designer, I want a leg to grow until it touches the underside of a tabletop, so that the table looks connected.
2. As a designer, I want this to work with the stepper, slider and keypad, so that the result doesn't depend on which control I use.
3. As a designer, I want an item to stop at contact when I ask for a size that is too big, so that I get the largest size that fits instead of no change.
4. As a designer, I want resizing to stop at walls and scanned surfaces as well as other items, so that all obstacles behave the same way.
5. As a designer, I want the panel to show the item's real size after it stops, so that I can trust the number.
6. As a designer, I want the number I'm typing left alone until I close the keypad, so that it isn't rewritten mid-entry.
7. As a designer, I want to always be able to make an item smaller, so that it never gets stuck at contact.
8. As a designer, I want to drag an item under a tabletop and have it stay there if it fits, so that I can position legs by dragging.
9. As a designer, I want an item that is too tall to stop at the table, so that it doesn't unexpectedly jump on top.
10. As a designer, I want an item to climb onto another only when my finger points at the top surface, so that I can still put a lamp on a table.

### Copy

11. As a designer, I want a Copy button when something is selected, so that I can duplicate it.
12. As a designer, I want the preview to become the copied shape, so that I can see what I'm about to place.
13. As a designer, I want copies to keep the exact size and tilt, so that they match the original.
14. As a designer, I want a copy's heading to follow my camera, so that aiming works as it does for new items.
15. As a designer, I want each tap of **+** to place another copy, so that I can place four legs quickly.
16. As a designer, I want picking a shape from the Shape Picker to end copying, so that I can go back to placing new items.
17. As a designer, I want the original to stay as it was, so that copying is safe.

### Selecting an assembly

18. As a designer, I want to hold an item for about half a second to select everything connected to it, so that I can treat it as one object.
19. As a designer, I want indirectly connected items included, so that a lamp on a tabletop comes along with the legs.
20. As a designer, I want items that touch side by side to count as connected, so that connection matches what I see.
21. As a designer, I want a haptic when the assembly is selected, so that I know the hold worked.
22. As a designer, I want to keep sliding the same finger to move the assembly, so that selecting and moving is one motion.
23. As a designer, I want holding an unconnected item to select just that item, so that the gesture always does something sensible.
24. As a designer, I want every part highlighted, so that I can see what is included.
25. As a designer, I want only the overall dimensions labelled, so that the view stays readable.
26. As a designer, I want to tap one part to switch to editing it alone, so that I can change just the tabletop.
27. As a designer, I want tapping empty space to deselect the assembly, so that it works like a single item.
28. As a designer, I want a normal tap to keep selecting one item, so that existing behaviour doesn't change.
29. As a VoiceOver user, I want an assembly's selection and part count announced, so that I know what I'm controlling.

### Moving and deleting an assembly

30. As a designer, I want an assembly to move as a rigid whole, so that its parts stay connected.
31. As a designer, I want it to stop or slide when any part hits an obstacle, so that no part passes through walls or items.
32. As a designer, I want to be asked before deleting an assembly, so that I don't lose several items by accident.
33. As a designer, I want single items to delete immediately, so that simple edits stay fast.

### Resizing

34. As a designer, I want pinching to scale an assembly evenly, so that a sphere on a prism shrinks and stays on top of it.
35. As a designer, I want pinching to work on a single item too, so that the gesture is consistent.
36. As a designer, I want the base to stay on its support while pinching, so that nothing floats or sinks.
37. As a designer, I want pinching to stop at contact or at a part's size limit, so that the result is always valid.
38. As a designer, I want to make a table taller without thickening its legs, so that its proportions stay realistic.
39. As a designer, I want whatever rests on the growing parts to ride up unchanged, so that a sphere on a prism keeps its size.
40. As a designer, I want to widen a table and have its legs move with the edges, so that it stays a sensible table.
41. As a designer, I want a centre leg to stay centred, so that pedestal tables work.
42. As a designer, I want a control disabled when it can't resize the assembly without breaking it, so that I never end up with separated or distorted parts.

### Rotating

43. As a designer, I want an on-screen joystick near my right thumb, so that I can rotate one-handed.
44. As a designer, I want left and right to turn the selection, and up and down to tilt it, so that the control is intuitive.
45. As a designer, I want diagonal pushes to do both at once, so that it behaves like a real joystick.
46. As a designer, I want a further push to rotate faster, so that I can be quick or precise.
47. As a designer, I want the tilt to settle on nearby 15° steps when I let go, so that upright is easy to find.
48. As a designer, I want a blocked rotation shown in red and reverted on release, so that I never leave an item inside something.
49. As a designer, I want exact angles to stay in the Rotation tab for single items, so that I can still be precise.
50. As a designer, I want the joystick shown only when something is selected and no keypad is open, so that it doesn't clutter the screen.

### Copying an assembly

51. As a designer, I want to copy a whole assembly and preview all of it, so that I can place a second table.
52. As a designer, I want **+** to place all the parts or none, so that I never get half a table.
53. As a designer, I want to be told how many slots are needed and left when a copy won't fit under the limit, so that I know what to remove.
54. As a designer, I want a higher item limit, so that I can place several assemblies.

## Implementation Decisions

### Cause of the gap

This comes from reading the code and has not been reproduced on a device. Collision already allows flush contact. The resize path applies a requested size only if all of it fits, and otherwise rejects it, so coarse steps leave a gap. The first task is a failing test that confirms this.

### Contact-limited resizing

- A blocked resize resolves to the largest valid size between the current and requested sizes, found by search. It must land within the existing 0.5 mm placed-item overlap tolerance of contact.
- The search samples along the way rather than testing only the end, because a torus can have valid sizes on both sides of a blocked one.
- The resolved size is stored in exact metres. The panel shows it rounded, and the rounded text is never fed back as the size.
- Steppers, slider and pinch show the resolved size immediately. Keypad text is reconciled when the keypad closes.
- If an item already overlaps something, for example after a scan update, changes that reduce the overlap are allowed.

### Dragging under and climbing

- An item stays on its current support unless the finger ray hits another item's Design Support Face directly.
- The rule that climbs whenever 60% of the footprint overlaps no longer applies to the tops of placed items. Climbing onto real surfaces is unchanged.
- This deliberately reverses the tested behaviour where dragging sideways into a neighbour stacks onto it. Those tests should be updated, not worked around.

### Selection and Design Assemblies

- Selection becomes a set of Design Item IDs plus the item that was touched. One ID means single-item behaviour.
- Two items are connected when their Design Collision Volumes are within 2 mm. An assembly is everything reachable through those connections. Bounding boxes may be used only to rule pairs out early.
- Membership is worked out once, on the hold, and stays fixed until deselection. It is not saved in the Design Session.
- Pushing an assembly against another item doesn't add that item until the next hold.
- Members are ignored as obstacles for each other while the assembly moves or rotates.
- A move, rotation or resize is applied to every member or to none.

### Resizing an assembly

- **Pinch** multiplies every part's parameters, and its offset from a fixed point, by one factor. The fixed point is the centre of the assembly's base at its support height. The factor is limited by contact and by each part's parameter range.
- **Height** grows every part resting on the assembly's support by the same amount. Parts resting on those, directly or through others, move up by that amount. Parts attached only at the sides stay where they are.
- **Width and Depth** use the assembly's own axes, taken from the touched item. Parts wider than half the assembly along that axis stretch by the change. Other parts keep their size and their distance from the nearest edge, and centred parts stay centred.
- Height is disabled if a part that must grow can't grow only upwards, such as a sphere, a torus or a tilted part.
- Width or Depth is disabled if it would stretch a part that can't stretch along that axis alone, or a part not aligned with it.
- Any of the three also stops, or is disabled, where touching parts would separate or overlap.
- Pinch remains available whenever another control is disabled.

### Rotation

- The joystick replaces the two-finger twist and tilt gestures. Two fingers now only pinch.
- Horizontal deflection turns about the vertical axis. Vertical deflection tilts about the camera's horizontal right axis: up tips the top away from the viewer, down tips it towards them. Both apply together, with speed proportional to deflection.
- There is a small dead zone at the centre, and no direction lock.
- Rotation is applied in small time-based increments, so its speed doesn't depend on frame rate.
- An assembly rotates about its overall bounding-box centre, and its lowest point stays at the contact height.
- The existing behaviour stays: red while blocked, then back to the last valid pose on release. Snapping happens only on release, and only if the snapped pose fits.
- Exact angle entry stays in the Rotation tab for single items only.
- The joystick sits at the lower right: above the panel in portrait, and beside the action buttons in landscape and on iPad.

### Copy and placement

- The clipboard holds one or more parts as shapes with poses relative to a base point. It lasts for the current Design Session.
- Copying clears the selection and makes the clipboard the live preview. Choosing a shape in the Shape Picker, or leaving Design Mode, clears it.
- Editing dimensions while a single-item copy is previewed changes the preview. Dimension controls are read-only while an assembly is previewed.
- The preview, fit check, post-place suppression and placement all work on a list of parts. A normal new item is a list of one.
- There is no separate Paste button.

### Limits

- The item limit counts individual parts. The target is 30, up from 10.
- 30 is provisional. Frame rate must be checked on the oldest supported device before it ships, and the limit lowered if needed.

### Architecture

- One new pure module owns assembly geometry: finding connections, and proposing moves, rotations and resizes for a list of Design Items. It has no RealityKit or ARKit dependency and takes the fit check as an input, as the drag engine does today.
- ADR 0001 still applies: base-centre origin, bounding-box pivot, two-stage collision and the 0.5 mm tolerance.
- Per-shape rules, such as which parameters control each axis, belong with each Design Shape's definition.

### Delivery order

The work is split into 14 tickets in the `issues` folder beside this spec, each listing what blocks it. Broadly:

1. Contact-limited resizing and the new drag rule (01, 02)
2. Copy for single items (03)
3. Assembly selection, move and delete (04–06)
4. Joystick for single items, with the two-finger rotation gestures removed (07)
5. Pinch for single items, then joystick and pinch for assemblies (08–10)
6. Assembly Height, then Width and Depth (11, 12)
7. Copying assemblies, then the higher limit (13, 14)

Each ticket can ship on its own and should be checked on a device. The joystick comes before pinch so that two-finger gestures are free by the time pinch needs them.

## Testing Decisions

Good tests here place Design Items, apply an action, and check the resulting items or panel state. They don't check which internal functions ran or how many search steps were taken.

**Seams**

- **New: the assembly geometry module.** Given items, an action and a fit check, it returns the resulting items. This covers contact-limited resizing, connections, assembly moves, rotation and resizing, using real collision geometry rather than a stub.
- **Existing: the drag engine**, for staying under, stopping and climbing.
- **Existing: Design Mode state and the selection controller**, for copy, panel values, keypad reconciliation, disabled controls and tap or hold results.
- **Existing: the Design Session**, for the limit and all-or-nothing placement.

**Key cases**

- A leg 3 mm short of a tabletop reaches contact from the stepper, slider and keypad, in every unit.
- A leg, a top and a lamp form one assembly. An item 3 mm away is excluded and one 1 mm away is included.
- A sphere on a prism still touches it after pinching down and up.
- A four-leg table gets taller with its leg thickness unchanged, and wider with its leg insets unchanged.
- A tabletop made of two halves disables the width control that would separate them.
- A blocked assembly rotation returns every part to its last valid pose.
- An assembly that exceeds the remaining slots places nothing.

**Prior art:** the existing Design Mode tests for collision, drag stacking, manipulation, rotation, selection, stepping and session limits. Tests for the 10-item limit, sideways stacking and the two-finger gesture arbiter need updating or removing.

**On-device checks:** gesture feel, joystick reach and speed, contact against scanned surfaces, and frame rate at the item limit.

## Out of Scope

- Saved or named groups, and explicit Group or Ungroup commands
- Working Undo and Reset buttons, which are placeholders today
- Snapping or magnetic alignment while dragging
- Items falling when their support is moved, shortened or deleted
- Exact angle entry for assemblies
- Keeping copies or layouts between sessions

## Further Notes

- These details were filled in while writing the spec and weren't discussed directly: the joystick dead zone, the clipboard's lifetime, dimension controls during a copy preview, assembly axes coming from the touched item, and allowing changes that reduce an existing overlap.
- "Design Assembly" has been added to the glossary.
