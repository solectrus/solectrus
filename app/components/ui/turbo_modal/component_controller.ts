import { Controller } from '@hotwired/stimulus';
import { BottomSheet } from '@/utils/bottomSheet';
import { hideModalBackdrop, isModalBackdropPreloaded } from '@/utils/modal';
import { SHEET_PAGE_FRAME } from '../frames';
import type ConfirmDialogController from '../confirm_dialog/component_controller';

// Shows the page of a modal frame request in a BottomSheet, and removes it from
// the frame once it is closed. Before a form with unsaved changes closes, it
// asks in Ui::ConfirmDialog::Component, its outlet.
//
// A save closes the modal, but a sheet with pages (Ui::SheetPage::Component)
// stays open after a save in it. Once it closes after a save, it announces
// the change (`changed` on the document), and the stats and the charts of the
// page behind it load again (see stats_with_chart), like the timeline of a
// day on the car page.
export default class extends Controller<HTMLElement> {
  static readonly targets = ['dialog'];
  static readonly outlets = ['ui--confirm-dialog--component'];

  declare readonly dialogTarget: HTMLDialogElement;
  declare readonly hasUiConfirmDialogComponentOutlet: boolean;
  declare readonly uiConfirmDialogComponentOutlet: ConfirmDialogController;

  private sheet: BottomSheet | null = null;
  private changed = false;

  connect(): void {
    // A link inside the sheet leaves the page with the sheet open, and Turbo
    // caches it like that. On the way back, the dialog is open but not modal,
    // and showModal() fails on it. The page shows without the sheet instead.
    if (this.dialogTarget.open) {
      this.element.remove();
      return;
    }

    this.sheet = new BottomSheet(this.dialogTarget, {
      onClosed: () => {
        this.element.remove();
        if (this.changed) this.dispatch('changed', { target: document });
      },
      // An open <details> inside takes Escape first
      canCancel: () => !this.dialogTarget.querySelector('details[open]'),
      confirmDiscard: () =>
        this.hasUiConfirmDialogComponentOutlet
          ? this.uiConfirmDialogComponentOutlet.confirmDiscard()
          : Promise.resolve(true),
    });

    // modal-launcher shows this backdrop at the click, while the frame loads.
    // The sheet dims the page itself. It takes over from the preloaded
    // backdrop without a fade, because both have the same color.
    this.sheet.open({ instant: isModalBackdropPreloaded() });
    hideModalBackdrop();
  }

  disconnect(): void {
    hideModalBackdrop();
    this.sheet?.destroy();
    this.sheet = null;
  }

  // Stimulus Action: Close with animation, for a button inside the content
  closeDialog(): void {
    this.sheet?.close();
  }

  // Stimulus Action: Close on successful form submission
  // Called via data-action="turbo:submit-end->ui--turbo-modal--component#submitEnd"
  submitEnd(event: CustomEvent): void {
    if (!event.detail.success) return;

    this.changed = true;
    if (!isInSheetPage(event.target)) this.closeDialog();
  }
}

const SHEET_PAGE = `turbo-frame#${SHEET_PAGE_FRAME}`;

function isInSheetPage(target: EventTarget | null): boolean {
  return target instanceof Element && target.closest(SHEET_PAGE) !== null;
}
