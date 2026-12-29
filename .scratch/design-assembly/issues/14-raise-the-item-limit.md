# 14: Raise the item limit to 30

**What to build:** I can place up to 30 items, enough for several assemblies, without Design Mode slowing down.

**Blocked by:** 05 (Move an assembly), 10 (Pinch an assembly), 13 (Copy an assembly)

**Status:** ready-for-human

The frame-rate check needs a person with the oldest supported device. An agent can do the rest.

- [ ] Frame rate is measured on the oldest supported device with 10 items as a baseline, then with 30
- [ ] The measurements cover aiming a preview, moving a large assembly, pinching one, and previewing a copied assembly
- [ ] The scene includes toruses and spheres, which cost the most to check for collisions
- [ ] The results are recorded here, and the limit is lowered if 30 isn't smooth
- [ ] The limit still counts individual parts
- [ ] Messages and tests that mention the old limit are updated
