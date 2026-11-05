// Design tokens and shared widgets (docs/PLAN.md section B1).

/// The element of [list] at [index], or null when [index] is out of range.
/// Use it for every index that comes from a chart callback (see docs/wiki/grey-screen-in-release.md).
T? safeIndex<T>(List<T> list, int index) => index >= 0 && index < list.length ? list[index] : null;
