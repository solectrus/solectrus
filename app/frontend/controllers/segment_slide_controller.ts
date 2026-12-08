import { Controller } from '@hotwired/stimulus';
import { isReducedMotion } from '@/utils/device';
import { EASE_GLIDE } from '@/utils/motion';

// Slides the marking of a segmented control from the selected segment to the
// tapped one, as the tab bar does (see optimistic_nav_controller).
//
// The segments are the elements that wear the marking: a label around a
// radio, or a button. A segment is selected when its radio is checked, or
// when it is a disabled button, like the current language. This copies the
// look of the marking onto an element of its own, which moves below the
// segments, while the two segments show no marking themselves.
//
// A button that submits a form, like a change of the language, selects
// nothing here. The marking then stays on the tapped segment until the page
// that the form renders arrives. The request of the form waits until the
// marking has arrived, because the render of its answer would cut the slide
// short.
//
// The element needs `relative isolate`, so the marking lies inside it and
// below its content.
const DURATION = 250;
const SELECTED = ':has(> input:checked), :disabled';

type BeforeFetchRequestEvent = CustomEvent<{ resume: () => void }>;

export default class extends Controller<HTMLElement> {
  static readonly targets = ['segment'];
  declare readonly segmentTargets: HTMLElement[];

  declare marking: HTMLElement | null;
  declare sliding: Promise<void> | null;
  // The two segments of the slide, which wear no marking while it runs
  private segments: HTMLElement[] = [];

  disconnect() {
    this.marking?.remove();
  }

  // On the click, before the radio changes. A click on a label sends a second
  // click to its radio, which finds the change already done.
  move(event: Event) {
    if (isReducedMotion()) return;

    const to = this.segmentTargets.find((segment) =>
      segment.contains(event.target as Node),
    );
    const from = this.selected();
    if (!to || !from || to === from) return;

    const start = this.offset(from);
    // The request of a form starts before the next frame, so the slide is
    // known at once
    let done = () => {};
    const sliding = new Promise<void>((resolve) => (done = resolve));
    this.sliding = sliding;
    sliding.then(() => {
      if (this.sliding === sliding) this.sliding = null;
    });

    // The marking takes over at once, while the old segment is still
    // selected, so no frame shows the segments without it. The radio changes
    // after the click, and a new theme with it, so the slide takes the look
    // of the new segment in the next frame, before the browser paints.
    const marking = this.mark(from, to, start);
    requestAnimationFrame(() => this.slide(marking, start, to, done));
  }

  async hold(event: BeforeFetchRequestEvent) {
    if (!this.sliding) return;

    event.preventDefault();
    await this.sliding;
    event.detail.resume();
  }

  // Puts a marking with the look of the selected segment in its place. The
  // segments show no marking themselves, without a transition, so their
  // marking neither fades out at the start nor fades in at the end.
  private mark(from: HTMLElement, to: HTMLElement, start: DOMRect) {
    this.marking?.remove();
    this.restore();

    this.segments = [from, to];
    this.segments.forEach((segment) => (segment.style.transition = 'none'));

    const marking = document.createElement('div');
    Object.assign(marking.style, {
      position: 'absolute',
      zIndex: '-1',
      pointerEvents: 'none',
      top: `${start.top}px`,
      left: `${start.left}px`,
      height: `${start.height}px`,
      width: `${start.width}px`,
    });
    this.copyLook(from, marking);
    this.element.prepend(marking);
    this.marking = marking;

    this.segments.forEach((segment) =>
      Object.assign(segment.style, {
        backgroundColor: 'transparent',
        boxShadow: 'none',
      }),
    );
    return marking;
  }

  private slide(
    marking: HTMLElement,
    start: DOMRect,
    to: HTMLElement,
    done: () => void,
  ) {
    if (this.marking !== marking) return done();

    const arrived = to.matches(SELECTED);
    if (arrived) this.copyLook(to, marking);
    const target = this.offset(to);

    const end = () => {
      done();
      if (!arrived || this.marking !== marking) return;

      this.restore();
      marking.remove();
      this.marking = null;
    };

    marking
      .animate(
        [
          { left: `${start.left}px`, width: `${start.width}px` },
          { left: `${target.left}px`, width: `${target.width}px` },
        ],
        { duration: DURATION, easing: EASE_GLIDE, fill: 'forwards' },
      )
      .finished.then(end, end);
  }

  // Copies the look of the marking of a segment, which the slide hides on
  // the segment for a moment to read it
  private copyLook(segment: HTMLElement, marking: HTMLElement) {
    const { backgroundColor, boxShadow } = segment.style;
    segment.style.removeProperty('background-color');
    segment.style.removeProperty('box-shadow');
    const style = getComputedStyle(segment);
    Object.assign(marking.style, {
      backgroundColor: style.backgroundColor,
      borderRadius: style.borderRadius,
      boxShadow: style.boxShadow,
    });
    Object.assign(segment.style, { backgroundColor, boxShadow });
  }

  // The segments wear their marking again. The browser takes their look
  // before the transition comes back, or the marking would fade in.
  private restore() {
    for (const segment of this.segments) {
      segment.style.removeProperty('background-color');
      segment.style.removeProperty('box-shadow');
      void getComputedStyle(segment).backgroundColor;
      segment.style.removeProperty('transition');
    }
    this.segments = [];
  }

  private selected() {
    return this.segmentTargets.find((segment) => segment.matches(SELECTED));
  }

  // The box of a segment within the element
  private offset(segment: HTMLElement) {
    const rect = segment.getBoundingClientRect();
    const box = this.element.getBoundingClientRect();
    return new DOMRect(
      rect.left - box.left,
      rect.top - box.top,
      rect.width,
      rect.height,
    );
  }
}
