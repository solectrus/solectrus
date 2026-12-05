import { Controller } from '@hotwired/stimulus';
import { isReducedMotion } from '@/utils/device';
import { EASE_GLIDE } from '@/utils/motion';

// Slides the marking of the current page from the item of the page that
// leaves to the item of the page that comes.
//
// Each page brings a navigation of its own, and the current section shows
// its pages, so the place of the new marking is known only once the next page
// is there. The navigation that leaves notes where its marking is. The
// navigation that comes slides a copy of its marking from there, below the
// labels, and shows its own marking again at the end. A page of a section
// stands further in than a section, so the copy changes its width too.
type Place = { top: number; left: number; width: number; height: number };

let from: Place | null = null;

const DURATION = 250;

export default class extends Controller<HTMLElement> {
  declare marking: HTMLElement | null;

  connect() {
    const start = from;
    from = null;

    // A hidden navigation, like the one of a phone, has no boxes
    const link = this.currentLink();
    if (!start || !link || isReducedMotion()) return;
    if (!this.element.getClientRects().length) return;

    this.slide(start, link);
  }

  // Only a next page with this navigation takes the place, so a later visit
  // from another page does not slide from a stale one. A slide under way
  // goes on from where it is.
  note(event: Event) {
    const next = (event as CustomEvent).detail?.newBody as Element | undefined;
    if (!next?.querySelector(`[data-controller~="${this.identifier}"]`)) return;

    const element = this.marking ?? this.currentLink();
    from = element ? this.place(element) : null;
  }

  // The current page, or a current section of one page
  private currentLink() {
    return this.element.querySelector<HTMLElement>('a[aria-current="page"]');
  }

  private place(element: Element): Place {
    const rect = element.getBoundingClientRect();
    const nav = this.element.getBoundingClientRect();
    return {
      top: rect.top - nav.top,
      left: rect.left - nav.left,
      width: rect.width,
      height: rect.height,
    };
  }

  // The copy lies below the labels: it comes first in the navigation, and the
  // links after it are positioned as well, so they paint over it
  private slide(start: Place, link: HTMLElement) {
    const target = this.place(link);
    if (Math.abs(start.top - target.top) < 1) return;

    const style = getComputedStyle(link);
    const marking = document.createElement('div');
    Object.assign(marking.style, {
      position: 'absolute',
      pointerEvents: 'none',
      backgroundColor: style.backgroundColor,
      borderRadius: style.borderRadius,
    });
    this.element.prepend(marking);
    this.marking = marking;

    link.style.backgroundColor = 'transparent';

    const end = () => {
      marking.remove();
      link.style.removeProperty('background-color');
      if (this.marking === marking) this.marking = null;
    };

    marking
      .animate(
        [start, target].map(({ top, left, width, height }) => ({
          top: `${top}px`,
          left: `${left}px`,
          width: `${width}px`,
          height: `${height}px`,
        })),
        { duration: DURATION, easing: EASE_GLIDE, fill: 'forwards' },
      )
      .finished.then(end, end);
  }
}
