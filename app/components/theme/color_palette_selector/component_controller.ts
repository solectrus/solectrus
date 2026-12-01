import { Controller } from '@hotwired/stimulus';
import {
  migrateFromLocalStorage,
  readCookie,
  writeCookie,
} from '@/utils/cookie';

type ColorPalette = 'contrast' | 'standard';

export default class extends Controller<HTMLElement> {
  static readonly targets = ['input'];

  declare readonly inputTargets: HTMLInputElement[];

  private boundHandleMorph?: () => void;

  connect() {
    migrateFromLocalStorage('color_palette', 'colorPalette');

    this.updateButtons();
    this.updateHtmlClass();

    this.boundHandleMorph = this.updateButtons.bind(this);
    document.addEventListener('turbo:morph', this.boundHandleMorph);
  }

  disconnect() {
    if (this.boundHandleMorph)
      document.removeEventListener('turbo:morph', this.boundHandleMorph);
  }

  standard() {
    this.colorPalette = 'standard';
    this.apply();
  }

  contrast() {
    this.colorPalette = 'contrast';
    this.apply();
  }

  private apply() {
    this.updateHtmlClass();

    document.dispatchEvent(
      new CustomEvent('theme:changed', {
        detail: { colorPalette: this.colorPalette },
      }),
    );
  }

  private updateButtons() {
    for (const input of this.inputTargets) {
      input.checked = input.value === this.colorPalette;
    }
  }

  private updateHtmlClass() {
    document.documentElement.classList.toggle(
      'palette-contrast',
      this.colorPalette === 'contrast',
    );
  }

  get colorPalette(): ColorPalette {
    return readCookie('color_palette') === 'contrast' ? 'contrast' : 'standard';
  }

  set colorPalette(value: ColorPalette) {
    writeCookie('color_palette', value === 'standard' ? null : value);
  }
}
