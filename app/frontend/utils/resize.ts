import { isReducedMotion } from '@/utils/device';
import { EASE_GLIDE } from '@/utils/motion';

const DURATION = 300;

// From md on, a sheet stands in the middle of the screen as a dialog (see
// Ui::BottomSheet::Component)
const DIALOG = '(min-width: 48rem)';

// Makes a change of an element and lets its height grow or shrink from its
// old height to the new one, so the parts below it glide instead of jumping.
// A change during a resize starts from the height of that moment: the caller
// passes the running animation, which this cancels, and keeps the new one.
//
// In a dialog in the middle of the screen, the change keeps the upper edge
// of the dialog where it is, so the dialog grows and shrinks at its lower
// edge alone. It moves up only as far as the screen needs.
export function resize(
  element: HTMLElement,
  change: () => void,
  running?: Animation,
): Animation | undefined {
  const panel = dialogPanel(element);
  const top = panel?.getBoundingClientRect().top;
  const from = extent(element);
  running?.cancel();
  change();
  const to = extent(element);
  if (panel && top !== undefined) pinTop(panel, top);
  if (isReducedMotion() || Math.abs(from - to) < 1) return undefined;

  return element.animate(
    [
      { height: `${from}px`, overflow: 'clip' },
      { height: `${to}px`, overflow: 'clip' },
    ],
    { duration: DURATION, easing: EASE_GLIDE },
  );
}

// The panel of the dialog around the element, only while the sheet stands in
// the middle of the screen
function dialogPanel(element: HTMLElement) {
  if (!window.matchMedia(DIALOG).matches) return null;

  return element.closest<HTMLElement>('.bottom-sheet-panel');
}

// Puts the upper edge of the panel at its old place, or as far up as the
// screen needs for the new height, which it has after the change. The dialog
// centers the panel, so the panel takes a margin from its upper edge instead.
// A move glides with the height.
function pinTop(panel: HTMLElement, top: number) {
  const dialog = panel.parentElement;
  if (!dialog) return;

  const box = dialog.getBoundingClientRect();
  const style = getComputedStyle(dialog);
  const start = box.top + parseFloat(style.paddingTop);
  const end = box.bottom - parseFloat(style.paddingBottom);
  const height = panel.getBoundingClientRect().height;
  const pinned = Math.max(start, Math.min(top, end - height));

  const margin = `${pinned - start}px`;
  const before = `${top - start}px`;
  panel.style.alignSelf = 'flex-start';
  panel.style.marginTop = margin;
  unpinLater(panel, dialog);
  if (isReducedMotion() || before === margin) return;

  panel.animate([{ marginTop: before }, { marginTop: margin }], {
    duration: DURATION,
    easing: EASE_GLIDE,
  });
}

// The panels with a pin (see pinTop)
const pins = new WeakSet<HTMLElement>();

// The pin holds while the sheet is open as a dialog. When the sheet closes or
// the screen gets too narrow for a dialog, the panel takes its place from the
// sheet again. A lower window, as at a turn of a tablet, would push the lower
// edge of a pinned panel off the screen, so the sheet centers it again too.
function unpinLater(panel: HTMLElement, dialog: HTMLElement) {
  if (pins.has(panel)) return;

  pins.add(panel);
  const media = window.matchMedia(DIALOG);
  const unpin = () => {
    pins.delete(panel);
    panel.style.alignSelf = '';
    panel.style.marginTop = '';
    media.removeEventListener('change', unpin);
    dialog.removeEventListener('close', unpin);
    window.removeEventListener('resize', unpin);
  };
  media.addEventListener('change', unpin);
  dialog.addEventListener('close', unpin);
  window.addEventListener('resize', unpin);
}

// The height that the element takes up to the part after it. The margin of
// its last group juts out below it and merges with the margin of that part.
// A fixed height during a resize keeps the margin inside, so the resize runs
// to this height, or the part after it jumps at the end. An empty marker
// with the margin of that part finds the merged edge.
function extent(element: HTMLElement) {
  let next = element.nextElementSibling;
  while (next && !next.getClientRects().length) next = next.nextElementSibling;
  const gap = next ? getComputedStyle(next).marginTop : '0px';

  const marker = document.createElement('div');
  marker.style.marginTop = gap;
  element.after(marker);
  const height =
    marker.getBoundingClientRect().top -
    element.getBoundingClientRect().top -
    parseFloat(gap);
  marker.remove();
  return height;
}
