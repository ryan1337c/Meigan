# 07: Joystick for single items

**What to build:** When an item is selected, a joystick near my right thumb rotates it. Left and right turn it, up and down tilt it, and diagonals do both. It replaces the two-finger rotation gestures.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] Horizontal deflection turns about the vertical axis; vertical deflection tilts relative to the camera, with up tipping the top away and down tipping it closer
- [ ] Both apply together, with no direction lock
- [ ] Speed is proportional to deflection, with a small dead zone, and doesn't depend on frame rate
- [ ] The item keeps its contact height while rotating
- [ ] A blocked pose is red and reverts to the last valid pose on release
- [ ] On release, tilt settles on a nearby 15° step only if that pose fits; it never snaps mid-push
- [ ] The Rotation tab still works and reflects joystick changes
- [ ] The joystick appears only with a selection and no open keypad: above the panel in portrait, beside the action buttons in landscape and on iPad
- [ ] It doesn't overlap other controls in any layout
- [ ] Two-finger twist and tilt are removed, along with their tests
- [ ] VoiceOver users can still rotate through the Rotation tab
- [ ] Checked on a device: reach and speed feel right
