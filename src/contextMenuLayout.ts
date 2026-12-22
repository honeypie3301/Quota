export interface MenuPosition {
  left: number;
  top: number;
}

export function clampMenuPosition(
  x: number,
  y: number,
  menuWidth: number,
  menuHeight: number,
  viewportWidth: number,
  viewportHeight: number,
  margin = 8
): MenuPosition {
  const rawLeft = x + menuWidth + margin > viewportWidth ? x - menuWidth : x;
  const maxLeft = Math.max(margin, viewportWidth - menuWidth - margin);
  const left = Math.min(Math.max(rawLeft, margin), maxLeft);

  const rawTop = y + menuHeight + margin > viewportHeight ? y - menuHeight : y;
  const maxTop = Math.max(margin, viewportHeight - menuHeight - margin);
  const top = Math.min(Math.max(rawTop, margin), maxTop);

  return { left, top };
}
