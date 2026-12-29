# 14: Raise the item limit to 30

**What to build:** I can place up to 30 items, enough for several assemblies, without Design Mode slowing down.

**Blocked by:** 05 (Move an assembly), 10 (Pinch an assembly), 13 (Copy an assembly)

**Status:** ready-for-human

The frame-rate check needs a person with the oldest supported device. An agent can do the rest.

- [ ] Frame rate is measured on the oldest supported device with 10 items as a baseline, then with 30
- [ ] The measurements cover aiming a preview, moving a large assembly, pinching one, and previewing a copied assembly
- [ ] The scene includes toruses and spheres, which cost the most to check for collisions
- [ ] The results are recorded here, and the limit is lowered if 30 isn't smooth
- [x] The limit still counts individual parts
- [x] Messages and tests that mention the old limit are updated

## Device check

The limit is set to 30, but nobody has measured the frame rate on a phone yet. Use the oldest iPhone that runs iOS 16.4 and supports the app. If you can, repeat it on a LiDAR iPhone or iPad, which also checks every part against the scanned room.

**Set up**

1. In Xcode, choose Product > Scheme > Edit Scheme > Run, and set Build Configuration to Release. Debug builds are much slower and would give a false result.
2. On the phone, turn on Settings > Developer > Graphics HUD to show the frame rate over the app. If it isn't there, use the FPS gauge in Xcode's Debug navigator.
3. Use a well-lit room with a few square metres of clear floor. Let the phone cool down between runs.

**Build the scene**

1. Make a five-part block: three Cuboids side by side and touching, with a Torus on one and a Sphere on another.
2. For the 10-item baseline, one block is the large assembly.
3. For 30 items, copy the block twice and push the three together, so that holding any part selects all 15. This is the large assembly.

**Measure**

Do each step for about 10 seconds, first with 10 items and then with 30. Write down the usual frame rate and the lowest one.

1. **Preview a copied assembly:** hold the large assembly, tap Copy, and aim the preview around and close to the original. Then tap **+**, which brings the total to 10 or 30.
2. **Move:** hold one assembly and drag it freely, then keep pushing it against the other one.
3. **Pinch:** push the two assemblies together, hold to select all the parts, and pinch slowly in and out. This is the step most likely to be slow.
4. **Aim a preview:** delete one part so there is a free slot, choose Torus, and aim around and between the items.

| Case | 10 items: usual / lowest | 30 items: usual / lowest |
| --- | --- | --- |
| Preview a copied assembly | | |
| Move | | |
| Pinch | | |
| Aim a preview | | |

Device and iOS version:

**Read the result**

- **Keep 30** if every case usually stays at 55 fps or more and looks smooth.
- **Lower the limit** if any case with 30 items stays below 50 fps, or visibly stutters, while 10 items is smooth. Try 25, 20 and 15 items, and set `DesignSession.defaultMaxCount` to the largest count that passes. Messages and tests follow it.
- **In between**, go by whether it looks smooth.
- If 10 items is slow too, the limit isn't the cause, so look into that first.
- If only pinching fails, consider making it cheaper before lowering the limit: each step rebuilds the meshes of every part.

The 50 and 55 fps figures are suggestions based on a 60 fps target.
