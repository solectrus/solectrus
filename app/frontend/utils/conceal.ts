// Hides a part of a form and takes its fields out of the form. A hidden field
// must not stop the save by a check of the browser, which it cannot show, and
// the server drops its value anyway. The part is a fieldset, whose disabled
// state holds for all of its fields, also for those of a fieldset inside it.
// The view renders the same state, so the data of the form does not change on
// connect (see form_dirty_controller.ts).
//
// A later change of the fields changes the data of the form, but fires no
// event, as a switch can conceal a part after the event of its input: at the
// end of a fade, or after a reset. So the part fires a change of its own.
export function conceal(part: HTMLFieldSetElement, hidden: boolean) {
  part.hidden = hidden;
  if (part.disabled === hidden) return;

  part.disabled = hidden;
  part.dispatchEvent(new Event('change', { bubbles: true }));
}
