export function isTouchEnabled(): boolean {
  return 'ontouchstart' in window || navigator.maxTouchPoints > 0;
}

export function isReducedMotion(): boolean {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

// The breakpoint lg of Tailwind, from which a page shows its desktop layout.
// A media query takes no CSS variable, so the width stands here as well.
export const desktop = window.matchMedia('(min-width: 64rem)');
