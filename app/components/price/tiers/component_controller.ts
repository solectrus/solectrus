import { Controller } from '@hotwired/stimulus';
import { isReducedMotion } from '@/utils/device';
import { EASE_QUICK } from '@/utils/motion';
import { resize } from '@/utils/resize';

// The tiers of an electricity price in its form (see Price::Tiers::Component).
//
// A button adds a tier, up to the rows that the server rendered, and each
// tier above 1 has a button that removes it. The tiers above it move down
// one place, with their names, amounts and painted times. From two tiers on,
// the form shows the times of the tiers: a bar of 96 quarter hours for each
// type of day. A drag over a bar paints the chosen tier, a tap paints a
// whole hour. A drag that starts on the chosen tier paints tier 1 instead, so
// the same tier erases what it painted.
//
// Each bar is a slider for the keyboard as well. The arrow keys move a mark
// by a quarter hour, Page Up and Page Down by an hour, Home and End to the
// edges. Space or Enter paints the chosen tier at the mark, and an arrow key
// with Shift paints the quarter hours that the mark passes. The brush of
// tier 1 erases. A screen reader reads the time and the tier at the mark.
//
// The times belong to seasons of months. The first season holds the months
// that no other season names. The grids go to the server as JSON in a hidden
// field (see Price::TierSchedule), one digit per quarter hour. With more than
// one season, a switch above the bars shows one season at a time. Each of its
// segments names the months short, like "Q1, Q4" or "Oct–Mar". A season
// besides the first one can have amounts of its own, an empty one keeps the
// amount of the tier above (see PriceSeasons).
//
// A part that opens or closes, like the times of the tiers, a season or the
// holidays, does not jump: the form grows or shrinks to its new height, and
// the page below follows (see #resize). A part that comes fades in, and a
// part that goes fades out first (see #appear and #vanish).

const CELLS_PER_HOUR = 4;
const CELLS = 24 * CELLS_PER_HOUR;
const MINUTES_PER_CELL = 60 / CELLS_PER_HOUR;
const DAY_TYPES = ['weekday', 'saturday', 'sunday'] as const;

const APPEAR_DURATION = 250;
const VANISH_DURATION = 150;

type DayType = (typeof DAY_TYPES)[number];
type Row = number[];

interface Season {
  months: number[];
  days: Record<DayType, Row>;
  // The amount of each tier as the input holds it, empty for the amount of
  // the price
  amounts: string[];
}

interface Texts {
  dayTypes: Record<DayType, string>;
  months: string[];
  allYear: string;
  restMonths: string;
  noRestMonths: string;
  pickMonths: string;
  restShort: string;
  noMonths: string;
  seasons: string;
  seasonAmounts: string;
  seasonAmountsHint: string;
  seasonAmountOf: string;
  currency: string;
  suggestions: Record<string, string[]>;
  holidaysCount: Record<'zero' | 'one' | 'other', string>;
}

// The classes of the look of the parts this controller draws, from the
// component (see Price::Tiers::Component::LOOKS)
interface Looks {
  tip: string;
  switch: string;
  season: string;
  month: string;
  bar: string;
}

interface Drag {
  day: DayType;
  bar: HTMLElement;
  start: number;
  current: number;
  tier: number;
  moved: boolean;
  before: Row;
}

// An element with its classes and its text
function el<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  className = '',
  text?: string,
) {
  const element = document.createElement(tag);
  element.className = className;
  if (text !== undefined) element.textContent = text;
  return element;
}

export default class extends Controller {
  static readonly targets = [
    'count',
    'row',
    'amount',
    'addTierCell',
    'single',
    'multi',
    'label',
    'times',
    'brush',
    'seasons',
    'addSeason',
    'input',
    'seasonRemoval',
    'axis',
    'holidayCount',
    'keys',
  ];

  static readonly values = {
    texts: Object,
    colors: Object,
    looks: Object,
    switched: Boolean,
  };

  declare readonly countTarget: HTMLInputElement;
  declare readonly rowTargets: HTMLElement[];
  declare readonly amountTargets: HTMLInputElement[];
  declare readonly addTierCellTarget: HTMLElement;
  declare readonly singleTargets: HTMLElement[];
  declare readonly multiTargets: HTMLElement[];
  declare readonly labelTargets: HTMLInputElement[];
  declare readonly timesTarget: HTMLElement;
  declare readonly brushTargets: HTMLButtonElement[];
  declare readonly seasonsTarget: HTMLElement;
  declare readonly addSeasonTarget: HTMLButtonElement;
  declare readonly inputTarget: HTMLInputElement;
  declare readonly seasonRemovalTarget: HTMLTemplateElement;
  declare readonly axisTarget: HTMLTemplateElement;
  declare readonly holidayCountTarget: HTMLElement;
  declare readonly keysTarget: HTMLElement;
  declare readonly textsValue: Texts;
  declare readonly colorsValue: Record<string, string>;
  declare readonly looksValue: Looks;
  // The kind of the price switches between one tier and more (see
  // price_kind_controller.ts), so one tier offers no button for another
  declare readonly switchedValue: boolean;

  private seasons: Season[] = [];
  private brush = 2;
  // The season that the form shows, an index of #seasons
  private selected = 0;
  private drag?: Drag;
  private tip?: HTMLElement;
  private hover?: { bar: HTMLElement; cell: number };
  // The quarter hour of the mark of the keyboard, the same in each bar
  private cursor = 0;
  private resizing?: Animation;
  private vanishing = false;
  // The number of tiers before the switch to one, which a switch back brings
  private kept?: number;
  // The number of tiers and the times as the page brought them, which a
  // reset of the form brings back
  private initialCount = '';
  private initialSchedule = '';
  private form?: HTMLFormElement | null;

  connect() {
    this.initialCount = this.countTarget.value;
    this.initialSchedule = this.inputTarget.value;
    this.seasons = this.parse(this.inputTarget.value);
    this.selected = this.seasons.length > 1 ? 1 : 0;
    this.brush = this.count > 1 ? 2 : 1;
    this.update();
    this.render();

    this.form = this.element.closest('form');
    this.form?.addEventListener('reset', this.handleReset);
  }

  disconnect() {
    this.form?.removeEventListener('reset', this.handleReset);
  }

  // The discard button resets the form. A reset leaves the hidden fields as
  // the script set them, so the tiers bring back their own. The kind of the
  // price does it for them, if there is one (see price_kind_controller.ts).
  // The event fires before the fields change, so the restore waits for them.
  private readonly handleReset = () => {
    if (this.switchedValue) return;

    setTimeout(() => this.resize(() => this.restore()));
  };

  restore() {
    this.countTarget.value = this.initialCount;
    this.inputTarget.value = this.initialSchedule;
    this.seasons = this.parse(this.initialSchedule);
    this.selected = this.seasons.length > 1 ? 1 : 0;
    this.brush = this.count > 1 ? 2 : 1;
    this.kept = undefined;
    this.update();
    this.render();
    this.holidayCountTarget
      .closest('details')
      ?.dispatchEvent(new Event('change'));
    // The form-dirty controller compares the data of the form again
    this.inputTarget.dispatchEvent(new Event('change', { bubbles: true }));
  }

  // Shows the rows, the brushes and the times of the number of tiers
  private update() {
    const count = this.count;
    const above = (element: HTMLElement) =>
      Number(element.dataset.tier) > count;

    for (const row of this.rowTargets) row.hidden = above(row);
    for (const brush of this.brushTargets) brush.hidden = above(brush);
    for (const element of this.singleTargets) element.hidden = count > 1;
    for (const element of this.multiTargets) element.hidden = count === 1;
    this.timesTarget.hidden = count === 1;
    this.addTierCellTarget.hidden =
      count >= this.rowTargets.length || (count === 1 && this.switchedValue);
    this.dispatch('count', { detail: { count } });
  }

  // The switch of the kind of the price, to more than one tier or to one.
  // The tiers above tier 1 keep their names, amounts and times while they
  // hide, so a switch back brings them again. The switch resizes the whole
  // form, so the tiers change here without a resize of their own.
  tiered(on: boolean) {
    if (on === this.count > 1) return;

    if (!on) this.kept = this.count;
    const count = on ? (this.kept ?? 2) : 1;
    this.countTarget.value = String(count);
    if (on && !this.kept) this.suggestLabels(count);
    this.brush = count > 1 ? 2 : 1;
    this.update();
    this.changed();
  }

  addTier() {
    const count = this.count + 1;
    const times = this.timesTarget.hidden ? this.timesTarget : undefined;
    this.resize(() => {
      this.countTarget.value = String(count);
      this.suggestLabels(count);
      this.brush = count;
      this.update();
      this.changed();
    });
    this.appear(
      this.field(this.rowTargets, count),
      this.field(this.brushTargets, count),
      times,
    );
    this.field(this.amountTargets, count)?.focus();
  }

  // The tiers above the removed one move down one place: their names and
  // amounts in the rows, and their number in the painted times. The times
  // of the removed tier fall back to tier 1.
  async removeTier(event: Event) {
    const tier = Number((event.currentTarget as HTMLElement).dataset.tier);
    const count = this.count;
    const row = this.field(this.rowTargets, tier)!;
    const shown = await this.vanish(
      row,
      this.field(this.brushTargets, count),
      count === 2 ? this.timesTarget : undefined,
    );
    if (!shown) return;

    for (const fields of [this.labelTargets, this.amountTargets]) {
      for (let place = tier; place <= count; place++) {
        this.field(fields, place)!.value =
          place < count ? this.field(fields, place + 1)!.value : '';
      }
    }

    for (const season of this.seasons) {
      season.amounts.splice(tier - 1, 1);
      for (const day of DAY_TYPES) {
        season.days[day] = season.days[day].map((value) => {
          if (value === tier) return 1;
          return value > tier ? value - 1 : value;
        });
      }
    }

    // The removed tiers are gone, so a switch back starts anew
    this.kept = undefined;
    this.resize(() => {
      this.countTarget.value = String(count - 1);
      if (this.brush >= tier) this.brush = Math.max(this.brush - 1, 1);
      this.update();
      this.changed();
    });
    shown();
    if (!row.hidden) this.appear(row);
  }

  // A label changes the names of the tiers in the brushes and the bars
  rename() {
    this.render();
  }

  pickBrush(event: Event) {
    const button = this.closest(event, '[data-tier]');
    if (!button) return;

    this.brush = Number(button.dataset.tier);
    this.renderBrushes();
  }

  addSeason() {
    const several = this.seasons.length > 1;
    this.resize(() => {
      this.seasons.push({
        months: [],
        days: structuredClone(this.seasons[0].days),
        amounts: [],
      });
      this.selected = this.seasons.length - 1;
      this.changed();
    });
    this.appear(
      this.seasonsTarget.lastElementChild,
      several
        ? this.segmentOf(this.selected)
        : this.seasonsTarget.firstElementChild,
    );
  }

  // A click on a button of the shown season: a segment of the switch, a
  // month or the removal
  seasonClick(event: Event) {
    const segment = this.closest(event, '[data-select-season]');
    if (segment) {
      this.resize(() => {
        this.selected = Number(segment.dataset.selectSeason);
        this.renderSeasons();
      });
      return this.appear(this.seasonsTarget.lastElementChild);
    }

    if (this.closest(event, '[data-remove-season]'))
      return void this.removeSeason();

    const button = this.closest(event, '[data-month]');
    if (!button || button.matches(':disabled')) return;

    const season = this.seasons[this.selected];
    const month = Number(button.dataset.month);
    season.months = season.months.includes(month)
      ? season.months.filter((m) => m !== month)
      : [...season.months, month].sort((a, b) => a - b);
    this.changed();
  }

  // An amount of the shown season. The form is not drawn again, so the
  // input keeps the focus.
  seasonAmount(event: Event) {
    const input = (event.target as Element).closest<HTMLInputElement>(
      'input[data-season-amount]',
    );
    if (!input) return;

    const amounts = this.seasons[this.selected].amounts;
    const index = Number(input.dataset.seasonAmount) - 1;
    while (amounts.length < index) amounts.push('');
    amounts[index] = input.value;
    this.store();
  }

  // The summary opens or closes the holidays here, so the form can resize
  toggleHolidays(event: Event) {
    event.preventDefault();
    const details = (event.currentTarget as HTMLElement).closest('details')!;
    this.resize(() => (details.open = !details.open));
    if (details.open) this.appear(details.querySelector(':scope > div'));
  }

  // The number of holidays in the folded list: the boxes and the further
  // days of the text. A further day like "25.12." that is a box as well
  // counts once, as the list of the price holds it once (see
  // Price::Holiday.parse).
  countHolidays(event: Event) {
    const list = event.currentTarget as HTMLElement;
    const rules = new Set(
      [
        ...list.querySelectorAll<HTMLInputElement>(
          'input[type="checkbox"]:checked',
        ),
      ].map((box) => box.value),
    );
    const extra = list.querySelector<HTMLInputElement>('input[type="text"]');
    for (const day of extra?.value.split(/[\s,;]+/).filter(Boolean) ?? []) {
      const match = /^(\d{1,2})\.(\d{1,2})\.?$/.exec(day);
      rules.add(
        match
          ? `${match[2].padStart(2, '0')}-${match[1].padStart(2, '0')}`
          : day,
      );
    }
    const count = rules.size;
    const forms = this.textsValue.holidaysCount;
    const form =
      count === 0 ? forms.zero : count === 1 ? forms.one : forms.other;
    this.holidayCountTarget.textContent = form.replace(
      '%{count}',
      String(count),
    );
  }

  // The shown season and its segment fade out, then the form shows the first
  // segment of the switch, or the only season that is left
  private async removeSeason() {
    const shown = await this.vanish(
      this.seasonsTarget.lastElementChild,
      this.segmentOf(this.selected),
    );
    if (!shown) return;

    this.resize(() => {
      this.seasons.splice(this.selected, 1);
      this.selected = this.seasons.length > 1 ? 1 : 0;
      this.changed();
    });
    shown();
    this.appear(this.seasonsTarget.lastElementChild);
  }

  private segmentOf(index: number) {
    return this.seasonsTarget.querySelector(`[data-select-season="${index}"]`);
  }

  // The element of an event. The buttons and the bars that the controller
  // draws take their events through a container of the server, which stays
  // while they are drawn again.
  private closest(event: Event, selector: string) {
    return (event.target as Element).closest<HTMLElement>(selector);
  }

  // Painting

  startPaint(event: PointerEvent) {
    const bar = this.closest(event, '[data-day]');
    if (event.button !== 0 || !bar) return;

    const day = bar.dataset.day as DayType;
    const row = this.seasons[this.selected].days[day];
    const cell = this.cellAt(bar, event.clientX);
    const tier = this.brush > 1 && row[cell] === this.brush ? 1 : this.brush;

    this.drag = {
      day,
      bar,
      start: cell,
      current: cell,
      tier,
      moved: false,
      before: [...row],
    };
    // A touch keeps its events on the bar while it leaves it
    try {
      bar.setPointerCapture(event.pointerId);
    } catch {
      // An event without an active pointer, like one of a test
    }
    this.paint();
  }

  movePaint(event: PointerEvent) {
    if (!this.drag) {
      const bar = this.closest(event, '[data-day]');
      if (!bar || event.pointerType !== 'mouse') return this.hideTip();

      const cell = this.cellAt(bar, event.clientX);
      if (bar === this.hover?.bar && cell === this.hover.cell) return;

      this.hover = { bar, cell };
      return this.showTip(bar, cell, cell);
    }

    const cell = this.cellAt(this.drag.bar, event.clientX);
    if (cell === this.drag.current) return;

    this.drag.current = cell;
    this.drag.moved = true;
    this.paint();
  }

  endPaint() {
    const drag = this.drag;
    if (!drag) return;

    // A tap paints its whole hour, a quarter hour alone is hard to hit
    if (!drag.moved) {
      const hour = Math.floor(drag.start / CELLS_PER_HOUR) * CELLS_PER_HOUR;
      drag.start = hour;
      drag.current = hour + CELLS_PER_HOUR - 1;
      this.paint();
    }

    this.drag = undefined;
    this.hideTip();
    this.changed();
  }

  cancelPaint() {
    const drag = this.drag;
    if (!drag) return;

    this.seasons[this.selected].days[drag.day] = drag.before;
    this.drag = undefined;
    this.hideTip();
    this.render();
  }

  leaveBar() {
    if (!this.drag) this.hideTip();
  }

  // The keyboard

  keyPaint(event: KeyboardEvent) {
    const bar = this.closest(event, '[data-day]');
    if (!bar || this.drag || event.altKey || event.ctrlKey || event.metaKey)
      return;

    const target = this.keyTarget(event.key);
    const stamp = event.key === ' ' || event.key === 'Enter';
    if (target === undefined && !stamp) return;
    event.preventDefault();

    const from = this.cursor;
    if (target !== undefined) this.cursor = target;

    if (stamp || event.shiftKey) {
      const day = bar.dataset.day as DayType;
      const row = [...this.seasons[this.selected].days[day]];
      const to = this.cursor;
      for (let cell = Math.min(from, to); cell <= Math.max(from, to); cell++)
        row[cell] = this.brush;
      this.seasons[this.selected].days[day] = row;
      this.store();
    }
    this.refreshBar(bar);
  }

  // The tip shows the time of the mark while a bar has the focus of the
  // keyboard. A pointer that focuses the bar shows its own tip.
  focusBar(event: FocusEvent) {
    const bar = this.closest(event, '[data-day]');
    if (bar?.matches(':focus-visible'))
      this.showTip(bar, this.cursor, this.cursor);
  }

  blurBar() {
    if (!this.drag) this.hideTip();
  }

  // The quarter hour that a key moves the mark to, undefined for another key
  private keyTarget(key: string) {
    const steps: Record<string, number> = {
      ArrowLeft: -1,
      ArrowDown: -1,
      ArrowRight: 1,
      ArrowUp: 1,
      PageDown: -CELLS_PER_HOUR,
      PageUp: CELLS_PER_HOUR,
    };
    if (key === 'Home') return 0;
    if (key === 'End') return CELLS - 1;
    if (!(key in steps)) return undefined;

    return Math.min(CELLS - 1, Math.max(0, this.cursor + steps[key]));
  }

  // The bar, its summary and the tip after a key, without drawing the form
  // again, so the bar keeps the focus
  private refreshBar(bar: HTMLElement) {
    const row = this.seasons[this.selected].days[bar.dataset.day as DayType];
    this.drawBar(bar, row);
    const text = this.describeBar(bar, row);
    const summary = bar
      .closest('[data-day-row]')
      ?.querySelector('[data-summary]');
    if (summary) summary.textContent = text;
    this.showTip(bar, this.cursor, this.cursor);
  }

  // The name and the value of the slider: the day with its tiers, and the
  // time and the tier at the mark. Answers the summary of the tiers.
  private describeBar(bar: HTMLElement, row: Row) {
    const text = this.summary(row);
    const name = this.textsValue.dayTypes[bar.dataset.day as DayType];
    bar.setAttribute('aria-label', `${name}: ${text || this.tierName(1)}`);
    bar.setAttribute('aria-valuenow', String(this.cursor));
    bar.setAttribute(
      'aria-valuetext',
      `${this.time(this.cursor)}, ${this.tierName(row[this.cursor])}`,
    );
    return text;
  }

  private paint() {
    const drag = this.drag;
    if (!drag) return;

    const from = Math.min(drag.start, drag.current);
    const to = Math.max(drag.start, drag.current);
    const row = [...drag.before];
    for (let cell = from; cell <= to; cell++) row[cell] = drag.tier;

    this.seasons[this.selected].days[drag.day] = row;
    this.drawBar(drag.bar, row);
    this.showTip(drag.bar, from, to);
  }

  private cellAt(bar: HTMLElement, clientX: number) {
    const rect = bar.getBoundingClientRect();
    const share = (clientX - rect.left) / rect.width;
    return Math.min(CELLS - 1, Math.max(0, Math.floor(share * CELLS)));
  }

  // The tip above the bar names the time under the pointer, or the range of
  // a drag
  private showTip(bar: HTMLElement, from: number, to: number) {
    this.tip ??= el(
      'div',
      `pointer-events-none absolute bottom-full z-10 mb-1 -translate-x-1/2 px-1.5 py-0.5 text-caption font-medium whitespace-nowrap text-fg tabular-nums ${this.looksValue.tip}`,
    );
    const host = bar.parentElement;
    if (host && this.tip.parentElement !== host) host.append(this.tip);

    this.tip.textContent =
      from === to && !this.drag
        ? this.time(from)
        : `${this.time(from)}–${this.time(to + 1)}`;
    const center = ((from + to + 1) / 2 / CELLS) * 100;
    this.tip.style.left = `clamp(1.75rem, ${center}%, calc(100% - 1.75rem))`;
  }

  private hideTip() {
    this.tip?.remove();
    this.hover = undefined;
  }

  // Drawing

  private render() {
    this.renderBrushes();
    this.renderSeasons();
    this.addSeasonTarget.disabled = this.restMonths().length === 0;
  }

  // The server renders a brush for each tier. The controller marks the
  // chosen one and writes the names.
  private renderBrushes() {
    for (const button of this.brushTargets) {
      const tier = Number(button.dataset.tier);
      button.setAttribute('aria-pressed', String(tier === this.brush));
      button.querySelector('[data-name]')!.textContent = this.tierName(tier);
    }
  }

  // The shown season, below the switch where there are more
  private renderSeasons() {
    const several = this.seasons.length > 1;
    const season = this.seasons[this.selected];

    const block = el('div');
    if (several) block.append(this.seasonHead(season));

    const inactive =
      several && this.selected === 0 && !this.restMonths().length;
    const rows = el('div', inactive ? 'pointer-events-none opacity-40' : '');
    for (const day of DAY_TYPES)
      rows.append(this.dayRow(season, day, inactive));
    rows.append(this.axisTarget.content.cloneNode(true));
    block.append(rows);

    this.seasonsTarget.replaceChildren(
      ...(several ? [this.seasonSwitch(), block] : [block]),
    );
  }

  // A segment for each season, the rest of the months last. It scrolls to
  // the side where the segments do not fit.
  private seasonSwitch() {
    const list = el(
      'div',
      `mb-4 flex gap-1 overflow-x-auto p-1 ${this.looksValue.switch}`,
    );
    list.setAttribute('role', 'tablist');
    list.setAttribute('aria-label', this.textsValue.seasons);

    const order = [...this.seasons.keys()].slice(1).concat(0);
    for (const index of order) {
      const current = index === this.selected;
      const empty = index > 0 && !this.seasons[index].months.length;
      const button = el(
        'button',
        `flex-[1_0_auto] ${this.looksValue.season} px-2.5 py-1.5 text-callout font-medium whitespace-nowrap focus-ring`,
      );
      button.type = 'button';
      button.dataset.selectSeason = String(index);
      button.setAttribute('role', 'tab');
      button.setAttribute('aria-selected', String(current));
      button.append(
        el(
          'span',
          empty ? 'text-signal-negative' : '',
          this.seasonLabel(index),
        ),
      );
      list.append(button);
    }
    return list;
  }

  // The months of the shown season in full. The first season names the rest
  // of the year, another one has the buttons of its months and its removal.
  private seasonHead(season: Season) {
    const head = el('div', 'mb-2');
    const line = el('div', 'flex items-center justify-between gap-3');
    const title = el('div', 'text-callout font-medium text-fg');
    line.append(title);
    head.append(line);

    if (this.selected === 0) {
      const rest = this.restMonths();
      const { restMonths, noRestMonths } = this.textsValue;
      if (!rest.length) title.textContent = noRestMonths;
      else if (rest.length === 12) title.textContent = restMonths;
      else title.textContent = `${restMonths}: ${this.monthText(rest)}`;
      return head;
    }

    if (season.months.length) title.textContent = this.monthText(season.months);
    else {
      title.textContent = this.textsValue.pickMonths;
      title.classList.add('text-signal-negative');
    }

    line.append(this.seasonRemovalTarget.content.cloneNode(true));

    const taken = this.monthsOfOthers(this.selected);
    const months = el('div', 'mt-2 grid grid-cols-6 gap-1 sm:grid-cols-12');
    this.textsValue.months.forEach((name, position) => {
      const month = position + 1;
      const on = season.months.includes(month);
      const button = el(
        'button',
        `${this.looksValue.month} py-1 text-caption font-medium transition-colors focus-ring disabled:opacity-30`,
        name,
      );
      button.type = 'button';
      button.dataset.month = String(month);
      button.disabled = taken.includes(month);
      button.setAttribute('aria-pressed', String(on));
      months.append(button);
    });
    head.append(months, this.seasonAmounts(season));
    return head;
  }

  // An input for the amount of each tier in the months of a season. Its
  // placeholder is the amount of the tier above.
  private seasonAmounts(season: Season) {
    const block = el('div', 'mt-3');
    block.append(
      el(
        'div',
        'text-callout font-medium text-fg',
        this.textsValue.seasonAmounts,
      ),
    );

    const rows = el('div', 'mt-2 space-y-2');
    for (let tier = 1; tier <= this.count; tier++) {
      const label = this.textsValue.seasonAmountOf.replace(
        '%{tier}',
        String(tier),
      );
      const input = el('input', 'form-input w-full text-right pr-8');
      input.type = 'number';
      input.min = '0';
      input.max = '2';
      input.step = '0.00001';
      input.inputMode = 'decimal';
      input.value = season.amounts[tier - 1] ?? '';
      input.placeholder = this.field(this.amountTargets, tier)?.value ?? '';
      input.dataset.seasonAmount = String(tier);
      input.setAttribute('aria-label', label);

      const field = el('div', 'ui-form-input relative w-36 shrink-0');
      field.append(
        input,
        el(
          'span',
          'pointer-events-none absolute inset-y-0 right-3 flex items-center text-muted',
          this.textsValue.currency,
        ),
      );

      const row = el('div', 'flex items-center gap-3');
      row.append(
        el('span', `size-4 shrink-0 rounded-full ${this.colorsValue[tier]}`),
        el('span', 'min-w-0 flex-1 truncate text-fg', this.tierName(tier)),
        field,
      );
      rows.append(row);
    }
    block.append(
      rows,
      el(
        'p',
        'mt-1 text-caption text-muted',
        this.textsValue.seasonAmountsHint,
      ),
    );
    return block;
  }

  // The name of a type of day with the summary of its tiers, and its bar.
  // The bar of an inactive season takes no focus.
  private dayRow(season: Season, day: DayType, inactive: boolean) {
    const row = season.days[day];

    const bar = el(
      'div',
      `group relative h-9 lg:h-7 cursor-crosshair touch-pan-y overflow-hidden select-none focus-ring ${this.looksValue.bar}`,
    );
    bar.dataset.day = day;
    bar.tabIndex = inactive ? -1 : 0;
    bar.setAttribute('role', 'slider');
    bar.setAttribute('aria-valuemin', '0');
    bar.setAttribute('aria-valuemax', String(CELLS - 1));
    bar.setAttribute('aria-describedby', this.keysTarget.id);
    if (inactive) bar.setAttribute('aria-disabled', 'true');
    const text = this.describeBar(bar, row);
    this.drawBar(bar, row);

    const head = el(
      'div',
      'mb-1 flex items-baseline justify-between gap-3 text-callout',
    );
    const summary = el(
      'span',
      'truncate text-caption text-muted tabular-nums',
      text,
    );
    summary.dataset.summary = '';
    head.append(
      el('span', 'shrink-0 text-fg', this.textsValue.dayTypes[day]),
      summary,
    );

    const host = el('div', 'relative');
    host.append(bar);

    const wrapper = el('div', 'mt-3 first:mt-0 lg:mt-2');
    wrapper.dataset.dayRow = '';
    wrapper.append(head, host);
    return wrapper;
  }

  // The bar: the color of tier 1, a segment for each run of another tier,
  // a faint line at each hour, and the mark of the keyboard while the bar
  // has the focus
  private drawBar(bar: HTMLElement, row: Row) {
    const parts = [el('div', `absolute inset-0 ${this.colorsValue[1]}`)];

    for (const run of this.runs(row)) {
      if (run.tier === 1) continue;
      const segment = el(
        'div',
        `absolute inset-y-0 ${this.colorsValue[run.tier]}`,
      );
      segment.style.left = `${(run.from / CELLS) * 100}%`;
      segment.style.width = `${((run.to - run.from) / CELLS) * 100}%`;
      parts.push(segment);
    }

    const lines = el('div', 'pointer-events-none absolute inset-0 opacity-60');
    lines.style.backgroundImage =
      'repeating-linear-gradient(to right, transparent 0 calc(100% / 24 - 1px), rgb(255 255 255 / 0.55) calc(100% / 24 - 1px) calc(100% / 24))';
    parts.push(lines);

    const mark = el(
      'div',
      'pointer-events-none absolute inset-y-0 hidden ring-2 ring-fg ring-inset group-focus-visible:block',
    );
    mark.style.left = `${(this.cursor / CELLS) * 100}%`;
    mark.style.width = `${100 / CELLS}%`;
    parts.push(mark);

    bar.replaceChildren(...parts);
  }

  // Texts

  // The runs of the tiers other than tier 1, like "NT 0–6, 22–24"
  private summary(row: Row) {
    const byTier = new Map<number, string[]>();
    for (const run of this.runs(row)) {
      if (run.tier === 1) continue;
      const list = byTier.get(run.tier) ?? [];
      list.push(`${this.hour(run.from)}–${this.hour(run.to)}`);
      byTier.set(run.tier, list);
    }
    return [...byTier.entries()]
      .sort(([a], [b]) => a - b)
      .map(([tier, list]) => `${this.tierName(tier)} ${list.join(', ')}`)
      .join(' · ');
  }

  private runs(row: Row) {
    const runs: { tier: number; from: number; to: number }[] = [];
    row.forEach((tier, cell) => {
      const last = runs.at(-1);
      if (last && last.tier === tier) last.to = cell + 1;
      else runs.push({ tier, from: cell, to: cell + 1 });
    });
    return runs;
  }

  // The placeholder of a label is the name of a tier without one
  private tierName(tier: number) {
    const input = this.field(this.labelTargets, tier)!;
    return input.value.trim() || input.placeholder;
  }

  // "06:15" for a quarter hour
  private time(cell: number) {
    const hours = Math.floor(cell / CELLS_PER_HOUR);
    const minutes = (cell % CELLS_PER_HOUR) * MINUTES_PER_CELL;
    return `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}`;
  }

  // "6" for a full hour, "6:15" otherwise
  private hour(cell: number) {
    const hours = Math.floor(cell / CELLS_PER_HOUR);
    const minutes = (cell % CELLS_PER_HOUR) * MINUTES_PER_CELL;
    return minutes ? `${hours}:${minutes}` : String(hours);
  }

  // The short name of a season in the switch: whole quarters as "Q1, Q4",
  // other months as ranges
  private seasonLabel(index: number) {
    if (index === 0) return this.textsValue.restShort;

    const months = this.seasons[index].months;
    if (!months.length) return this.textsValue.noMonths;

    const quarters = [1, 2, 3, 4].filter((quarter) =>
      [0, 1, 2].every((step) => months.includes(quarter * 3 - 2 + step)),
    );
    if (quarters.length * 3 === months.length && quarters.length < 4) {
      return quarters.map((quarter) => `Q${quarter}`).join(', ');
    }
    return this.monthText(months);
  }

  // "Oct–Mar" for a range over the turn of the year, "Jan–Mar, Jul" otherwise
  private monthText(months: number[]) {
    const names = this.textsValue.months;
    const ranges: [number, number][] = [];
    for (const month of months) {
      const last = ranges.at(-1);
      if (last && last[1] === month - 1) last[1] = month;
      else ranges.push([month, month]);
    }
    if (ranges.length === 1 && ranges[0][0] === 1 && ranges[0][1] === 12) {
      return this.textsValue.allYear;
    }
    if (ranges.length > 1 && ranges[0][0] === 1 && ranges.at(-1)![1] === 12) {
      const first = ranges.shift()!;
      const last = ranges.pop()!;
      ranges.unshift([last[0], first[1]]);
    }
    return ranges
      .map(([from, to]) =>
        from === to ? names[from - 1] : `${names[from - 1]}–${names[to - 1]}`,
      )
      .join(', ');
  }

  // State

  // The usual names of the tiers, like HT and NT, in each name that is
  // empty or still holds a name of another number of tiers. Tier 1 is the
  // rest of the day, so three tiers name it ST and the short window HT.
  private suggestLabels(count: number) {
    const all = Object.values(this.textsValue.suggestions).flat();
    const names = this.textsValue.suggestions[count] ?? [];

    for (const input of this.labelTargets) {
      const name = names[Number(input.dataset.tier) - 1];
      const value = input.value.trim();
      if (name && (value === '' || all.includes(value))) input.value = name;
    }
  }

  private get count() {
    return Number(this.countTarget.value) || 1;
  }

  private field<T extends HTMLElement>(fields: T[], tier: number) {
    return fields.find((element) => Number(element.dataset.tier) === tier);
  }

  private monthsOfOthers(index: number) {
    return this.seasons
      .filter((_, position) => position > 0 && position !== index)
      .flatMap((season) => season.months);
  }

  private restMonths() {
    const named = this.monthsOfOthers(0);
    return Array.from({ length: 12 }, (_, i) => i + 1).filter(
      (month) => !named.includes(month),
    );
  }

  // The value comes from Price::TierSchedule#to_json, with one season at
  // least and a digit for each quarter hour
  private parse(text: string): Season[] {
    const data = JSON.parse(text) as {
      seasons: {
        months: number[];
        days: Record<DayType, string>;
        amounts?: (number | string | null)[];
      }[];
    };
    return data.seasons.map(({ months, days, amounts }) => ({
      months,
      days: Object.fromEntries(
        DAY_TYPES.map((day) => [day, [...days[day]].map(Number)]),
      ) as Record<DayType, Row>,
      amounts: (amounts ?? []).map((amount) =>
        amount === null ? '' : String(amount),
      ),
    }));
  }

  private serialize() {
    return JSON.stringify({
      seasons: this.seasons.map((season) => ({
        months: season.months,
        days: Object.fromEntries(
          DAY_TYPES.map((day) => [day, season.days[day].join('')]),
        ),
        amounts: season.amounts
          .slice(0, this.count)
          .map((amount) => (amount.trim() === '' ? null : amount)),
      })),
    });
  }

  private changed() {
    this.render();
    this.store();
  }

  // The form-dirty controller compares the data of the form on a change
  private store() {
    this.inputTarget.value = this.serialize();
    this.inputTarget.dispatchEvent(new Event('change', { bubbles: true }));
  }

  // Motion

  // Makes a change of the form and lets it grow or shrink from its old
  // height to the new one
  private resize(change: () => void) {
    this.resizing = resize(this.element as HTMLElement, change, this.resizing);
  }

  // A part that comes fades in and glides down a little
  private appear(...elements: (Element | null | undefined)[]) {
    if (isReducedMotion()) return;

    for (const element of elements) {
      element?.animate(
        [
          { opacity: 0, transform: 'translateY(-4px)' },
          { opacity: 1, transform: 'none' },
        ],
        { duration: APPEAR_DURATION, easing: EASE_QUICK },
      );
    }
  }

  // Parts that go fade out first and stay faded. The answer shows them again,
  // once the change took them away or gave them another content. It is
  // undefined while parts fade out, so a second click does not count twice.
  private async vanish(...elements: (Element | null | undefined)[]) {
    if (this.vanishing) return undefined;
    if (isReducedMotion()) return () => {};

    this.vanishing = true;
    const animations = elements
      .filter((element): element is Element => !!element)
      .map((element) =>
        element.animate([{ opacity: 1 }, { opacity: 0 }], {
          duration: VANISH_DURATION,
          easing: 'ease-out',
          fill: 'forwards',
        }),
      );
    await Promise.allSettled(animations.map((animation) => animation.finished));
    this.vanishing = false;
    return () => animations.forEach((animation) => animation.cancel());
  }
}
