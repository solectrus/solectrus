import { Controller } from '@hotwired/stimulus';
import { isReducedMotion } from '@/utils/device';
import { EASE_QUICK } from '@/utils/motion';
import { conceal } from '@/utils/conceal';
import { resize } from '@/utils/resize';

const FADE_OUT = 120;
const FADE_IN = 200;

// The tiers of the form, which the choice of the kind sets
interface Tiers {
  tiered(on: boolean): void;
  restore(): void;
}

// The kind of a price in its form (see Price::Kind::Component): fixed,
// time-variable or dynamic. A dynamic price shows the part of its sensor and
// hides the amounts and the tiers, also before the form is saved. Fixed and
// time-variable set the number of tiers. The other way round, the removal of
// the last but one tier makes the price fixed. The factor and the surcharge
// of a dynamic price show only for the exchange price of PublicGrid (see
// PriceDynamic), as the price of a supplier applies as it is.
//
// A switch fades out the part that goes, lets the form glide to its new height
// and fades in the part that comes. Between fixed and time-variable, that part
// is the tiers.
export default class extends Controller<HTMLElement> {
  static readonly targets = ['radio', 'dynamic', 'other', 'sensor', 'terms'];
  static readonly outlets = ['price--tiers--component'];
  static readonly values = { publicGrid: Number };

  declare readonly radioTargets: HTMLInputElement[];
  declare readonly dynamicTargets: HTMLFieldSetElement[];
  declare readonly otherTargets: HTMLFieldSetElement[];
  declare readonly hasSensorTarget: boolean;
  declare readonly sensorTarget: HTMLSelectElement;
  declare readonly hasTermsTarget: boolean;
  declare readonly termsTarget: HTMLFieldSetElement;
  declare readonly publicGridValue: number;
  declare readonly hasPriceTiersComponentOutlet: boolean;
  declare readonly priceTiersComponentOutlet: Tiers;
  declare readonly priceTiersComponentOutletElement: HTMLElement;

  private resizing?: Animation;
  // The parts that faded out and stay faded until the change
  private faded: Animation[] = [];
  // The number of the last switch, so a quick second one takes over
  private switches = 0;
  private form?: HTMLFormElement | null;

  connect() {
    this.show();
    this.form = this.element.closest('form');
    this.form?.addEventListener('reset', this.handleReset);
  }

  disconnect() {
    this.form?.removeEventListener('reset', this.handleReset);
  }

  // The discard button resets the form and so the radios and the sensor. The
  // tiers bring back their hidden fields, and the form glides to the height
  // of the kind.
  // The event fires before the fields change, so the restore waits for them.
  private readonly handleReset = () => {
    setTimeout(() => {
      this.switches++;
      for (const animation of this.faded) animation.cancel();
      this.faded = [];
      this.resizing = resize(
        this.element,
        () => {
          if (this.hasPriceTiersComponentOutlet)
            this.priceTiersComponentOutlet.restore();
          this.show();
        },
        this.resizing,
      );
    });
  };

  async change() {
    const kind = this.kind;
    const switched = ++this.switches;
    // Between fixed and time-variable, the tiers change in place
    const inPlace = (kind === 'dynamic') === this.dynamicShown;
    await this.fadeOut(inPlace ? this.tiers : this.shown);
    if (switched !== this.switches) return;

    this.resizing = resize(
      this.element,
      () => {
        if (kind !== 'dynamic' && this.hasPriceTiersComponentOutlet)
          this.priceTiersComponentOutlet.tiered(kind === 'tiered');
        this.show();
      },
      this.resizing,
    );
    for (const animation of this.faded) animation.cancel();
    this.faded = [];
    this.fadeIn(inPlace ? this.tiers : this.shown);
  }

  // The choice of the sensor shows or hides the factor and the surcharge
  toggle() {
    if (this.termsTarget.hidden === !this.publicGrid) return;

    this.resizing = resize(this.element, () => this.show(), this.resizing);
  }

  // The tiers tell their number after each change
  count(event: CustomEvent<{ count: number }>) {
    if (this.kind === 'dynamic') return;

    const kind = event.detail.count > 1 ? 'tiered' : 'fixed';
    const radio = this.radioTargets.find((input) => input.value === kind);
    if (radio) radio.checked = true;
  }

  private show() {
    const dynamic = this.kind === 'dynamic';
    for (const part of this.dynamicTargets) conceal(part, !dynamic);
    for (const part of this.otherTargets) conceal(part, dynamic);
    if (this.hasTermsTarget) conceal(this.termsTarget, !this.publicGrid);
  }

  private async fadeOut(parts: HTMLElement[]) {
    if (isReducedMotion()) return;

    const animations = parts.map((part) =>
      part.animate([{ opacity: 1 }, { opacity: 0 }], {
        duration: FADE_OUT,
        easing: 'ease-out',
        fill: 'forwards',
      }),
    );
    this.faded.push(...animations);
    await Promise.allSettled(animations.map((animation) => animation.finished));
  }

  private fadeIn(parts: HTMLElement[]) {
    if (isReducedMotion()) return;

    for (const part of parts)
      part.animate([{ opacity: 0 }, { opacity: 1 }], {
        duration: FADE_IN,
        easing: EASE_QUICK,
      });
  }

  private get dynamicShown() {
    return this.dynamicTargets.some((part) => !part.hidden);
  }

  // The parts of the kind that the form shows
  private get shown() {
    return [...this.dynamicTargets, ...this.otherTargets].filter(
      (part) => !part.hidden,
    );
  }

  private get tiers() {
    return this.hasPriceTiersComponentOutlet
      ? [this.priceTiersComponentOutletElement]
      : [];
  }

  private get publicGrid() {
    return (
      this.hasSensorTarget &&
      Number(this.sensorTarget.value) === this.publicGridValue
    );
  }

  private get kind() {
    return this.radioTargets.find((input) => input.checked)?.value;
  }
}
