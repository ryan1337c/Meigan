# Meigan

An AR measurement and spatial staging app for measuring real-world geometry and placing sized objects in space.

## Language

### Design Mode

**Design Mode**:
A free AR mode where a user specifies physical dimensions and stages virtual objects in the real-world scene.
_Avoid_: Sandbox mode, Box mode, Placement mode

**Design Dimensions**:
A validated triple of physical extents — width (left–right), depth (front–back), and height (vertical) — stored in metres.
_Avoid_: Size, Measurements, Bounds, BoxSize

**Design Dimension Draft**:
The unvalidated text input and active **Design Input Unit** currently being edited in the **Design Mode** side panel before becoming a valid **Design Shape**.
_Avoid_: Form state, Raw dimensions

**Design Input Unit**:
The single linear unit (`cm`, `m`, `in`, or `ft`) currently active in the **Design Mode** side panel, seeded from app Settings on start and switched independently thereafter.
_Avoid_: MeasurementUnit, Settings unit

**Design Shape**:
The geometric definition of a **Design Item** (such as a cuboid, cylinder, sphere, cone, pyramid, triangular prism, torus, or 3D model), supplying its parameter schema, local bounding box, render geometry, dimension labels, support points, and **Design Collision Volume**.
_Avoid_: Shape geometry, Geometry source, Item kind

**Design Shape Parameter**:
A named, bounded scalar input belonging to a **Design Shape** (such as width, depth, height, diameter, outer diameter, or tube diameter) with a unit kind and valid range.
_Avoid_: Axis, Form field, Dimension input

**Design Shape Catalog**:
The ordered list of selectable **Design Shapes** offered in the **Design Mode** panel, pairing each shape with its display name, icon, and starting size.
_Avoid_: Shape list, Shape registry, Shape menu

**Shape Picker**:
The single dropdown in the **Design Mode** panel that lists the **Design Shape Catalog** and sets the shape of the next **Design Item**; each shape keeps its own draft size.
_Avoid_: Shape tabs, Shape buttons

**Cuboid**:
A **Design Shape** defined by width, depth, and height with six rectangular faces (code name `box`).
_Avoid_: Box (in UI text), Cube (unless all sides are equal)

**Cylinder**:
A **Design Shape** defined by a circular diameter and a vertical height, with flat top and bottom caps.
_Avoid_: Tube, Pillar, Drum

**Sphere**:
A **Design Shape** defined by a single diameter; it collides as a 38-vertex convex hull and nothing can rest on it.

**Cone**:
A **Design Shape** defined by a base diameter and a height, with a flat circular base and a point at the top.

**Pyramid**:
A **Design Shape** with a regular square or triangular base (Base Width) and a point above the base centre (Height). Square and triangular pyramids are separate catalog entries.

**Triangular Prism**:
A **Design Shape** shaped like a tent: an isosceles triangle (Width × Height, ridge on top) extruded along its Length.

**Torus**:
A **Design Shape** shaped like a ring lying flat, defined by its outer diameter and tube diameter; the hole must stay at least 1 cm wide.

**Compound Hulls**:
A **Design Collision Volume** made of several convex hulls that collides if any part collides, used for shapes with a hole such as the **Torus**.

**Design Footprint**:
The two-dimensional ground shadow of a **Design Item** projected onto the horizontal plane at its current pose, used for support coverage and wall-split checks.
_Avoid_: Base rect, Shadow polygon, Ground outline

**Design Support Face**:
An upward-facing flat surface on a **Design Item** onto which another **Design Item** can be stacked.
_Avoid_: Top face, Top rect, Stacking plane

**Design Collision Volume**:
The three-dimensional solid region occupied by a **Design Item** at a given pose, used to test clearance against walls, reconstructed room geometry, and other placed **Design Items**.
_Avoid_: Hitbox, Bounding box, Physics body

**Design Item**:
A virtual object placed in the AR scene during **Design Mode**, defined by its **Design Shape** and world pose.
_Avoid_: Box, Placed box, Prop, Model

**Design Assembly**:
Two or more **Design Items** joined by touching surfaces, directly or through one another, selected and manipulated as one until deselected.
_Avoid_: Group, Compound, Cluster, Merged item

**Design Session**:
The active collection of placed **Design Items** in the current AR view, capped at a maximum count and cleared when leaving **Design Mode** or resetting the AR session.
_Avoid_: Box list, Placed objects, Scene items
