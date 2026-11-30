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
The unvalidated text input and active **Design Input Unit** currently being edited in the **Design Mode** side panel before becoming valid **Design Dimensions**.
_Avoid_: Form state, Raw dimensions

**Design Input Unit**:
The single linear unit (`cm`, `m`, `in`, or `ft`) currently active in the **Design Mode** side panel, seeded from app Settings on start and switched independently thereafter.
_Avoid_: MeasurementUnit, Settings unit

**Design Item**:
A virtual object placed in the AR scene during **Design Mode**, defined by its **Design Dimensions**, world pose, and geometry source (such as a box or a 3D model).
_Avoid_: Box, Placed box, Prop, Model

**Design Session**:
The active collection of placed **Design Items** in the current AR view, capped at a maximum count and cleared when leaving **Design Mode** or resetting the AR session.
_Avoid_: Box list, Placed objects, Scene items
