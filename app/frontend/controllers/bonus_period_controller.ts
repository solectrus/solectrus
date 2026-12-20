import { Controller } from '@hotwired/stimulus';

// The period of a bonus in its form (see Bonus). A change of the start moves the
// end along, so the period keeps its length, also one from the 12th to the
// 11th. A change between a consumer and the contract gives a period of the
// usual length the one of the other kind. The contract and the consumers have a
// hint each.
export default class extends Controller<HTMLElement> {
  static readonly targets = [
    'assignment',
    'start',
    'end',
    'contractHint',
    'consumerHint',
  ];

  // The usual period in months (see Bonus)
  static readonly values = { consumerMonths: Number, contractMonths: Number };

  declare readonly assignmentTarget: HTMLSelectElement;
  declare readonly startTarget: HTMLInputElement;
  declare readonly endTarget: HTMLInputElement;
  declare readonly contractHintTarget: HTMLElement;
  declare readonly consumerHintTarget: HTMLElement;
  declare readonly consumerMonthsValue: number;
  declare readonly contractMonthsValue: number;

  private start: Date | null = null;
  private usualMonths = 0;
  private form?: HTMLFormElement | null;

  connect() {
    this.read();
    this.form = this.element.closest('form');
    this.form?.addEventListener('reset', this.handleReset);
  }

  disconnect() {
    this.form?.removeEventListener('reset', this.handleReset);
  }

  // The discard button resets the form. The event fires before the fields
  // change, so the part waits for them.
  private readonly handleReset = () => {
    setTimeout(() => this.read());
  };

  change() {
    const before = this.usualMonths;
    this.read();

    const end = this.endTarget.valueAsDate;
    if (!this.start || !end) return;
    if (monthsOf(this.start, end) !== before) return;

    this.endTarget.valueAsDate = endAfter(this.start, this.usualMonths);
  }

  // While the user types the year, the field has a year like 0002
  move() {
    const start = this.startTarget.valueAsDate;
    const end = this.endTarget.valueAsDate;
    if (!start || start.getUTCFullYear() < 1000) return;

    if (this.start && end) {
      const months = monthsOf(this.start, end);
      this.endTarget.valueAsDate = months
        ? endAfter(start, months)
        : new Date(end.getTime() + start.getTime() - this.start.getTime());
    }
    this.start = start;
  }

  private read() {
    const contract = this.assignmentTarget.value === 'contract';
    this.start = this.startTarget.valueAsDate;
    this.usualMonths = contract
      ? this.contractMonthsValue
      : this.consumerMonthsValue;
    this.contractHintTarget.hidden = !contract;
    this.consumerHintTarget.hidden = contract;
  }
}

// The last day of a period of whole months from the start. A start late in the
// month ends with a shorter month. Date fields count in UTC.
function endAfter(start: Date, months: number) {
  const year = start.getUTCFullYear();
  const month = start.getUTCMonth() + months;
  const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
  return new Date(
    Date.UTC(year, month, Math.min(start.getUTCDate(), lastDay) - 1),
  );
}

// The length of a period in months, undefined if they are not whole
function monthsOf(start: Date, end: Date) {
  const months =
    (end.getUTCFullYear() - start.getUTCFullYear()) * 12 +
    end.getUTCMonth() -
    start.getUTCMonth();

  return [months, months + 1].find(
    (count) => count > 0 && endAfter(start, count).getTime() === end.getTime(),
  );
}
