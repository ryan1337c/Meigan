# More Design Shapes, Compound Hulls, and a Dropdown Picker

Design Mode adds Sphere, Cone, Square Pyramid, Triangular Pyramid, Triangular Prism, and Torus next to the Cuboid (the existing `.box` case, relabelled in the UI only) and Cylinder. Each follows ADR 0001: one `DesignShapeDefinition` struct per file, one `DesignShape` case, one `DesignShapeCatalog` entry. Pose-independent geometry (hulls, support points, edge loops) is built once per dimensions value in a `DesignGeometryCache` and placed in O(1) through `DesignLocalHull.placed`, so collision runs in local space through `DesignConvexSAT`.

**One pyramid case, two kinds.** `DesignShape.pyramid(DesignPyramidDimensions)` carries `baseSides` (3 or 4), and its `kind` is `.triangularPyramid` or `.squarePyramid`. The catalog lists both, so each keeps its own stashed draft, and the parameter system stays length-only (no integer "sides" parameter type).

**Lean collision hulls.** Hulls are sized for SAT cost, not looks; the render meshes stay smooth (48 segments).
- Sphere: an inscribed UV hull with 12 longitudes, latitude rings at −45°, 0°, and +45°, and both poles. That is 38 vertices, 24 unique face normals, and 30 unique edge directions. An icosphere of similar size has about twice as many unique edge directions, and SAT edge-pair cost grows with their product.
- Cone: 16 base-rim vertices plus the apex.
- Pyramids and the prism: exact.

**Compound hulls for the torus.** A torus is not convex, so `DesignCollisionVolume` gains `.compoundHulls([DesignConvexHull])`. The torus uses 12 segment hulls. Each joins the 8-gon tube cross-sections at both ends of its segment (16 vertices), with one vertex on the outer equator. The volume collides if any part collides, which keeps the hole open: things can sit inside the ring. Every exhaustive switch handles the new case:
- inset, translate, AABB, projection, and `convexParts` (which overlap and depth already iterate);
- trimmed scene volumes;
- the wall slab, checked per hull with its AABB and XZ separation;
- the triangle test.

Compound pairs also get a per-part AABB reject before SAT.

**Resting and stacking.**
- Support points find the lowest point of a tilted shape:
  - Sphere: 96 Fibonacci points, for ≤ ~2% error.
  - Cone, pyramids, and prism: their hull vertices.
  - Torus: 16 × 8 tube samples.
- None of the new shapes exposes support faces, so nothing stacks on a point, ridge, or curve. This matches the cuboid and cylinder, which offer only their upright tops.
- Upright footprints:
  - The base polygon for the cone, pyramids, and prism.
  - A 16-gon outline for the sphere and torus.
- Tilted footprints are the XZ convex hull of the support points.
- Footprints are always emitted with positive signed area.

**Edges.** The flat-faced shapes (pyramids and prism) draw their real edges with pooled edge entities. The sphere, cone, and torus set `hasCurvedWall`: they draw only a rim or equator loop through the merged edge mesh, and split previews omit vertical seams.

**Torus parameters.** Outer Diameter and Tube Diameter, with the hole (outer − 2 × tube) at least 1 cm. Lowering the outer diameter clamps the tube instead of failing, so a draft can apply Outer Diameter before Tube Diameter starting from the catalog default.

**Picker.** The iPad sidebar's side-by-side buttons could not fit eight shapes. One SwiftUI `Menu` holding an inline `Picker` now drives both layouts: full width with the shape name on iPad, an icon pill on iPhone. Every SF Symbol used is available on iOS 16 (`cube`, `cylinder`, `globe`, `cone`, `pyramid`, `triangle`, `tent`, `circle.circle`).
