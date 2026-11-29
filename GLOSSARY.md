# Spraywall

Setting and browsing boulder problems on a spray wall, using photos of the wall.

## Language

**Wall**:
A physical climbing wall, such as a home spray wall, that problems are set on.
_Avoid_: Board, panel

**Layout**:
A wall as it stands between two resets: one arrangement of holds. A wall has one current layout; earlier layouts are archived along with their photos and problems.
_Avoid_: Set, setup, version, configuration

**Wall photo**:
A picture of a layout. A layout can have several photos showing it from different angles or covering different parts of it.
_Avoid_: Image, picture, background

**Problem**:
A named boulder climb on a layout, defined by the holds it highlights. No two problems on the same layout share a name.
_Avoid_: Route, climb, boulder

**Hold**:
A climbing hold as outlined on one wall photo. The same physical hold seen on two photos is two holds; a reset archives a layout's holds with its photos.
_Avoid_: Hold outline, shape, blob, segment

**Detected hold**:
A hold the app found on a wall photo by itself and no problem uses yet. A tap on it outlines the hold afresh rather than taking the detected outline as it is.
_Avoid_: Suggestion, candidate, auto hold

**Mark**:
A highlight on a wall photo showing that a hold belongs to one problem, in the colour of its role: the hold's outline, or a circle where no hold was found. Marks belong to their problem; a mark on a hold shares that hold's outline with every other problem marking it.
_Avoid_: Highlight, annotation, ring (for every mark: an outline mark isn't round)

**Overlapping marks**:
Marks from different problems on the same wall photo whose shapes cross or touch, one inside the other included, where they aren't on the same hold. They often mean the problems share a hold that was marked twice.
_Avoid_: Collision

**Role**:
What a marked hold is for in its problem: start, hand, foot or finish.
_Avoid_: Type, hold type, colour

**Grade**:
How hard a problem is, given on its wall's grade scale. A problem may be ungraded while it is still a project.
_Avoid_: Difficulty, level

**Grade scale**:
The system a wall's problems are graded in: Font or V. Each wall has one; grades are never converted between scales.
_Avoid_: Grading system, grade type

**Retired problem**:
A problem taken out of use while its layout is still current, usually because one of its holds was moved. It is kept and can be viewed, like an archived layout.
_Avoid_: Deleted, broken, archived (that's for layouts)

**Backup**:
A file holding walls with their layouts, photos and problems, exported from the app and imported back into it. Importing adds what isn't already there; it never removes anything.
_Avoid_: Export file, archive (that's for layouts), snapshot

**Reset**:
Changing the holds on a wall so that its current layout no longer matches it. A reset starts a new layout; the old one is archived, not deleted.
_Avoid_: Rebuild, re-set
