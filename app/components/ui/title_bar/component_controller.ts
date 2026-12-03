import { Controller } from '@hotwired/stimulus';
import { isReducedMotion } from '@/utils/device';
import { isEntryBefore } from '@/utils/historyTrail';

type BeforeFetchRequestEvent = CustomEvent<{ resume: () => void }>;
type BeforeRenderEvent = CustomEvent<{ newBody: HTMLElement }>;
type TurboClickEvent = CustomEvent<{ originalEvent: Event }>;

// Slides between the pages of a drill-down hierarchy (see component.css).
//
// A tap on a link with data-nav-title slides at once to a skeleton of the next
// page: that title over an empty page. The link leads up when it points to the
// parent, else down. The request waits until the slide has ended, because the
// render of the response would cut the slide short. The response then fades in
// over the skeleton. These links opt out of the hover prefetch: a tap is faster
// than its delay, and after the slide the finger rests over a row, which would
// be prefetched for nothing.
//
// The back button goes back in the history when the entry before is the
// parent. It slides first, and the browser
// goes back when the slide has ended. So the page leaves the history, and the
// back button of Android or a back gesture later does not lead to it again.
// Without such an entry, like after a reload, the button visits the parent.
//
// Any other visit, the back button of the browser included, slides when Turbo
// renders. Its direction comes from the hierarchy: the next page is a child
// when its parent is this page, and it is the parent when this page names it
// as such.
//
// A back gesture can bring its own animation, like the predictive back of
// Chrome on Android. A browser that animates reports hasUAVisualTransition,
// and the page then changes at once: a second slide would repeat the one the
// finger just made. The back button of Android has no such animation and
// slides as before.
let browserAnimated = false;

addEventListener('popstate', (event) => {
  browserAnimated =
    (event as PopStateEvent & { hasUAVisualTransition?: boolean })
      .hasUAVisualTransition === true;
});
// A popstate that Turbo does not follow, like a change of the hash, must not
// keep the flag for the next visit
addEventListener('turbo:load', () => (browserAnimated = false));
addEventListener('turbo:visit', (event) => {
  const { action } = (event as CustomEvent<{ action: string }>).detail;
  if (action !== 'restore') browserAnimated = false;
});

// A page can render while the document is hidden, like the reload of a tab in
// the background once its summaries are built. The browser aborts a view
// transition there with an InvalidStateError, which Turbo leaves unhandled.
// So the tag goes away while the document is hidden, also after such a render
// brought it back, and returns when the document shows again.
//
// On desktop, the title bar is hidden and nothing slides, so the tag goes away
// as well. A view transition there would show nothing, but the page takes no
// input until it has ended. The server cannot know the width of the window,
// so each page brings the tag with its head, and it returns when the window
// gets narrow.
const desktop = window.matchMedia('(min-width: 64rem)');
let parkedTag: HTMLMetaElement | undefined;

const syncTag = () => {
  const tag = document.head.querySelector<HTMLMetaElement>(
    'meta[name="view-transition"]',
  );

  if (document.hidden || desktop.matches) {
    if (!tag) return;
    parkedTag = tag;
    tag.remove();
  } else if (parkedTag) {
    if (!tag) document.head.append(parkedTag);
    parkedTag = undefined;
  }
};
document.addEventListener('visibilitychange', syncTag);
desktop.addEventListener('change', syncTag);
// The tag of a page before must not come back on a page without a title bar
addEventListener('turbo:load', () => {
  parkedTag = undefined;
  syncTag();
});

export default class extends Controller<HTMLElement> {
  #slide?: Promise<void>;
  #skeleton?: HTMLElement;
  #leaving = false;

  // Each page with a title bar asks for view transitions (see the component).
  // A page that Turbo restores from its cache lacks the tag, because a slide
  // removed it before Turbo took the page into its cache (see #startSlide).
  connect() {
    if (!document.head.querySelector('meta[name="view-transition"]')) {
      const meta = document.createElement('meta');
      meta.name = 'view-transition';
      meta.content = 'same-origin';
      document.head.append(meta);
    }
    syncTag();
  }

  slide(event: TurboClickEvent) {
    const target = event.target as HTMLElement;
    const back = target.closest<HTMLAnchorElement>('a.ui-title-bar-back');
    if (back && this.element.contains(back) && isEntryBefore(back)) {
      // Neither Turbo nor the browser follows the link
      event.preventDefault();
      event.detail.originalEvent.preventDefault();
      // The entry before stays the parent until the browser has gone back,
      // so a second tap would go back a second step
      if (!this.#leaving) void this.#goBack(back);
      return;
    }

    const link = target.closest<HTMLAnchorElement>('a[data-nav-title]');
    if (!link || this.#slide || !this.#canSlide()) return;

    this.#startSlide(link);
  }

  // The render of the parent would cut the slide short, so the browser goes
  // back only when the slide has ended
  async #goBack(link: HTMLAnchorElement) {
    this.#leaving = true;
    if (link.dataset.navTitle && !this.#slide && this.#canSlide()) {
      this.#startSlide(link);
      await this.#slide;
    }
    history.back();
  }

  #startSlide(link: HTMLAnchorElement) {
    const direction =
      link.pathname === this.element.dataset.parent ? 'pop' : 'push';
    const { dataset } = document.documentElement;
    dataset.navDirection = direction;
    // The slide is the answer to the tap, so the content does not go away for
    // the visit (see application.css). The old page goes into the slide as it is.
    dataset.navSliding = '';
    // The skeleton already shows the title of the next page, so the response
    // replaces it at once, without a view transition of its own. Turbo runs one
    // only when this page asks for it, and the next page brings the tag back
    // with its head. In an app installed on an iPhone, that transition blurred
    // the title bar until it had ended.
    document.head.querySelector('meta[name="view-transition"]')?.remove();
    this.#slide = document.startViewTransition(() =>
      this.#showSkeleton(link.dataset, direction),
    ).finished;
  }

  async hold(event: BeforeFetchRequestEvent) {
    if (!this.#slide) return;

    event.preventDefault();
    await this.#slide;
    event.detail.resume();
  }

  prepare({ detail: { newBody } }: BeforeRenderEvent) {
    delete document.documentElement.dataset.navSliding;
    const current = this.element.dataset;
    const next = newBody.querySelector<HTMLElement>('.ui-title-bar')?.dataset;

    // A page beside this one, with the same parent, like the other kind of a
    // list or its next timeframe, takes the place of this one at once
    let direction = 'none';
    if (this.#skeleton) this.#skeleton.remove();
    else if (browserAnimated) direction = 'across';
    else if (next?.parent === current.path) direction = 'push';
    else if (current.parent && current.parent === next?.path) direction = 'pop';
    else if (current.parent && current.parent === next?.parent)
      direction = 'across';

    // A morph keeps this controller, so the next slide starts afresh
    this.#skeleton = undefined;
    this.#slide = undefined;

    document.documentElement.dataset.navDirection = direction;
    this.#markRendering();
  }

  // The response is here, so nothing loads any more. Turbo would still show
  // the progress bar until the view transition has ended, over the new page,
  // and still mark the document as busy, which hides the content (see
  // application.css). The mark hides the bar and keeps the content in view
  // until turbo:load. Turbo starts to fade the bar out before turbo:load.
  #markRendering() {
    const { dataset } = document.documentElement;

    dataset.navRendering = '';
    document.addEventListener('turbo:load', () => delete dataset.navRendering, {
      once: true,
    });
  }

  #canSlide() {
    return (
      'startViewTransition' in document &&
      this.element.checkVisibility() &&
      !isReducedMotion()
    );
  }

  // Covers the title bar and the content area with a copy that shows the next
  // page. The layer sits beside <body>, not in it: Turbo neither caches it nor
  // replaces it, so it stays until prepare() removes it within the transition
  // to the response. Turbo removes data-turbo-temporary before that, from the
  // live page, and the old page would flash.
  //
  // The page of the skeleton covers the content area where it is, so this
  // page slides out to the side alone. The accessories of this page leave
  // the bar above it, and the gray of the content area fills the gap (see
  // component.css).
  //
  // The link names the title of the next page or its logo, and whether that
  // page keeps its own background instead of the gray of a grouped list.
  #showSkeleton(next: DOMStringMap, direction: string) {
    const bar = this.element.cloneNode(true) as HTMLElement;
    bar.removeAttribute('data-controller');
    bar.removeAttribute('data-action');
    bar.classList.add('ui-title-bar-skeleton-title');
    const title = bar.querySelector('h1')!;
    title.textContent = next.navTitle ?? '';
    if (next.navLogo) {
      const logo = document.createElement('img');
      logo.src = next.navLogo;
      logo.alt = next.navTitle ?? '';
      logo.className = 'ui-title-bar-logo';
      title.replaceChildren(logo);
    }
    bar
      .querySelector('.ui-title-bar-back')
      ?.classList.toggle('invisible', direction === 'pop');
    // The actions belong to this page, the next one brings its own. The
    // backdrop stays with the header, a second one would repeat its name.
    bar
      .querySelectorAll('.ui-title-bar-action')
      .forEach((action) => action.remove());
    bar.querySelector('.ui-title-bar-backdrop')?.remove();

    const page = document.createElement('div');
    page.className = 'ui-title-bar-skeleton-page';
    page.classList.toggle('ui-title-bar-skeleton-plain', 'navPlain' in next);

    this.#skeleton = document.createElement('div');
    this.#skeleton.className = 'ui-title-bar-skeleton';
    this.#skeleton.inert = true;
    this.#skeleton.append(
      this.#cover(bar, this.element),
      this.#cover(page, document.querySelector('main')!),
    );
    document.documentElement.append(this.#skeleton);
  }

  #cover(element: HTMLElement, target: Element) {
    const { top, left, width, height } = target.getBoundingClientRect();
    Object.assign(element.style, {
      top: `${top}px`,
      left: `${left}px`,
      width: `${width}px`,
      height: `${height}px`,
    });
    return element;
  }
}
