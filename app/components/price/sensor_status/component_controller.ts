import { Controller } from '@hotwired/stimulus';

// Shows whether the chosen price sensor has prices for the period of the
// entry (see Price::SensorStatus::Component). The period runs from the date
// of the entry to the day before the next entry, or up to now. The dates are ISO dates, which compare as text.
interface Coverage {
  first: string | null;
  last: string | null;
  current: boolean;
  from: string | null;
  to: string | null;
}

type Text =
  | 'covered'
  | 'covered_until'
  | 'from'
  | 'until'
  | 'between'
  | 'none'
  | 'none_until'
  | 'future'
  | 'missing';

// The next entry, which ends the period, and its last day as the text shows it
interface Start {
  date: string;
  end: string;
}

// The line of each text, which gives its icon and its color
const STATES: Record<Text, string> = {
  covered: 'covered',
  covered_until: 'covered',
  from: 'partial',
  until: 'partial',
  between: 'partial',
  none: 'none',
  none_until: 'none',
  future: 'future',
  missing: 'missing',
};

export default class extends Controller<HTMLElement> {
  static readonly targets = ['state', 'text'];
  static readonly values = {
    sensors: Object,
    starts: Array,
    texts: Object,
    today: String,
    variables: Object,
  };

  declare readonly stateTargets: HTMLElement[];
  declare readonly textTargets: HTMLElement[];
  declare readonly sensorsValue: Record<string, Coverage>;
  declare readonly startsValue: Start[];
  declare readonly textsValue: Record<Text, string>;
  declare readonly todayValue: string;
  declare readonly variablesValue: Record<string, string>;

  private form?: HTMLFormElement | null;

  connect() {
    this.form = this.element.closest('form');
    this.form?.addEventListener('change', this.update);
    this.form?.addEventListener('input', this.update);
    this.form?.addEventListener('reset', this.handleReset);
    this.update();
  }

  disconnect() {
    this.form?.removeEventListener('change', this.update);
    this.form?.removeEventListener('input', this.update);
    this.form?.removeEventListener('reset', this.handleReset);
  }

  private readonly update = () => {
    const judged = this.judge();
    const state = judged && STATES[judged.text];
    for (const target of this.stateTargets)
      target.hidden = target.dataset.state !== state;

    const target = this.textTargets.find((t) => t.dataset.state === state);
    if (judged && target)
      target.textContent = this.textsValue[judged.text].replace(
        /%\{(\w+)\}/g,
        (_, key: string) => judged.dates[key] ?? '',
      );
  };

  // The event fires before the fields change, so the update waits for them
  private readonly handleReset = () => {
    setTimeout(this.update);
  };

  // The text for the period with its dates, or null without a date. A period
  // in the future is not checked, as its prices come later. A period that the
  // next entry ends names its last day. A sensor that is not configured names
  // its variable first, as the save fails without it.
  private judge(): { text: Text; dates: Record<string, string> } | null {
    const date = this.field('price[starts_at]')?.value;
    const variable = this.variable();
    if (variable) return { text: 'missing', dates: { variable } };

    const coverage = this.coverage();
    if (!date || !coverage) return null;

    const { first, last, current, from, to } = coverage;
    const next = this.startsValue.find((other) => other.date > date);
    const bounded = !!next && next.date <= this.todayValue;
    const end = bounded ? previousDay(next.date) : this.todayValue;
    const dates = { from: from ?? '', to: to ?? '', end: next?.end ?? '' };
    const result = (text: Text) => ({ text, dates });

    if (date > this.todayValue) return result('future');
    if (!first || !last || first > end || last < date)
      return result(bounded ? 'none_until' : 'none');

    const late = first > date;
    const early = bounded ? last < end : !current;
    if (late && early) return result('between');
    // Prices from a later day up to the end of a bounded period
    if (late)
      return bounded
        ? { text: 'between', dates: { ...dates, to: next.end } }
        : result('from');
    if (early) return result('until');
    return result(bounded ? 'covered_until' : 'covered');
  }

  private variable(): string | undefined {
    const number = this.field('price[spot_sensor]')?.value;
    return number ? this.variablesValue[number] : undefined;
  }

  private coverage(): Coverage | undefined {
    const number = this.field('price[spot_sensor]')?.value;
    return number ? this.sensorsValue[number] : undefined;
  }

  private field(name: string) {
    return this.form?.elements.namedItem(name) as
      HTMLInputElement | HTMLSelectElement | null;
  }
}

// The ISO date of the day before an ISO date
function previousDay(date: string): string {
  const day = new Date(`${date}T00:00:00Z`);
  day.setUTCDate(day.getUTCDate() - 1);
  return day.toISOString().slice(0, 10);
}
