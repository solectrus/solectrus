// A click with a modifier or with the middle button opens a link in a new tab
// or window, so a handler that loads the link itself leaves such a click to
// the browser
export function isModifiedClick(event: Event): boolean {
  return (
    event instanceof MouseEvent &&
    (event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.altKey ||
      event.button === 1)
  );
}

// An element that is a link by its role alone, like the price inside the link
// of a segment, has no navigation of its own. So a click with a modifier opens
// its target in a new tab, as the browser does for a real link.
export function openLinkByRole(event: Event, element: HTMLElement): void {
  if (element instanceof HTMLAnchorElement) return;

  const href = element.dataset.href;
  if (!href) return;

  event.preventDefault();
  window.open(href, '_blank', 'noopener');
}
