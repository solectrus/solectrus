import { Controller } from '@hotwired/stimulus';
import {
  Chart,
  Filler,
  LineController,
  LineElement,
  LinearScale,
  PointElement,
  TimeScale,
  Tooltip,
  type ChartDataset,
  type Plugin,
  type Scale,
  type ScaleOptionsByType,
} from 'chart.js';
import 'chartjs-adapter-luxon';

import { buildNowShadePlugin } from '@/utils/chartPluginNowShade';
import { computedColor } from '@/utils/color';
import { isTouchEnabled } from '@/utils/device';
import { appLocale } from '@/utils/locale';

import { crosshair } from '../comparison_chart_base';
import { getAxisColors } from '../../chart_loader/helpers/axis_styles';
import {
  applyChartDefaults,
  chartContext,
} from '../../chart_loader/helpers/chart_defaults';
import { handleTouchOrClick } from '../../chart_loader/helpers/interactions';
import DayTooltip from './day_tooltip';
import {
  buildLanesPlugin,
  laneAt,
  laneOn,
  lanesRoom,
  type Lane,
} from './lanes_plugin';
import type { DayData, DayEvent, SocPoint } from './types';

// The hover steps through the day in this pace, and stops at now
const HOVER_STEP = 5 * 60 * 1000;

// The bar of an event is at least this wide for the pointer (px), because a
// short drive is only some pixels wide
const HIT_WIDTH = 16;

// The bar of an event is at least this long, so a short drive stays visible
const MIN_SHOWN = 7 * 60 * 1000;

// Room right of the plot for the dot at the end of the line
const EDGE_ROOM = 6;

// The least width at the left for the titles of the lanes, so the hours of
// several cars stand one below the other
const Y_AXIS_WIDTH = 68;

// The height of the hours below the plot, and their gap to it
const HOURS_HEIGHT = 18;
const HOURS_GAP = 8;

// The dashes of an estimate
const DASH = [3, 4];

Chart.register(
  LineController,
  LineElement,
  PointElement,
  LinearScale,
  TimeScale,
  Tooltip,
  Filler,
);

applyChartDefaults();

// `known` is 0 for an estimate, and undefined before the first reading
type Point = { x: number; y: number; known?: number };

// The day of a car (see Car::DayTimeline::Component): the line of its state of
// charge below its drives and its charges as thin bars (see lanes_plugin.ts),
// all on the hours of the day. A dashed line is an estimate.
export default class extends Controller<HTMLElement> {
  static readonly targets = ['socIcons', 'canvas', 'data', 'link'];

  declare readonly canvasTarget: HTMLCanvasElement;
  declare readonly socIconsTarget: HTMLTemplateElement;
  declare readonly dataTarget: HTMLScriptElement;
  declare readonly linkTargets: HTMLAnchorElement[];

  private chart?: Chart<'line', Point[]>;
  private readonly tooltip = new DayTooltip();
  private day!: DayData;
  private source = '';
  private lastTouched: string | null = null;
  private clock!: Intl.DateTimeFormat;
  // Chart.js asks for a color at each point, and each one costs a layout
  private readonly colors = new Map<string, string>();
  // The event at the pointer, and the last tooltip for another one
  private pointed?: DayEvent;
  private showAgain?: () => void;

  private readonly redraw = () => this.build();
  // A finger that lifts leaves the tooltip open, so a tap elsewhere or a scroll
  // closes it
  private readonly tapElsewhere = ({ target }: Event) => {
    if (target !== this.canvasTarget) this.leave();
  };
  private readonly scroll = () => {
    // The browser scrolls to a link with the focus, whose tooltip stays
    if (!this.element.contains(document.activeElement)) this.leave();
  };

  connect() {
    this.build();
    document.addEventListener('pointerdown', this.tapElsewhere);
    window.addEventListener('scroll', this.scroll, {
      capture: true,
      passive: true,
    });
    document.addEventListener('theme:changed', this.redraw);
  }

  disconnect() {
    document.removeEventListener('pointerdown', this.tapElsewhere);
    window.removeEventListener('scroll', this.scroll, { capture: true });
    document.removeEventListener('theme:changed', this.redraw);
    this.tooltip.destroy();
    this.chart?.destroy();
    this.chart = undefined;
  }

  // A link with the focus has no place on the screen, so its event shows its
  // tooltip
  focusLink({ currentTarget }: Event) {
    const { event: index } = (currentTarget as HTMLElement).dataset;
    const event = this.day.events[Number(index)];
    this.leave();
    this.pointed = event;
    this.activate((event.from + event.to) / 2);
  }

  leave() {
    if (!this.showAgain) return;

    this.activate();
    this.hideTooltip();
  }

  // The figures refresh every few minutes by a morph, which would empty the
  // canvas. Only its label for a screen reader takes the new state.
  keepCanvas(event: Event) {
    if (event.target !== this.canvasTarget) return;

    event.preventDefault();
    const { newElement } = (event as CustomEvent<{ newElement?: Element }>)
      .detail;
    const label = newElement?.getAttribute('aria-label');
    if (label) this.canvasTarget.setAttribute('aria-label', label);
  }

  // The running day moves on with now, also without new data
  refresh(event: Event) {
    if (event.target !== this.element) return;
    if (this.day.today || this.dataTarget.textContent !== this.source)
      this.build();
  }

  private build() {
    this.colors.clear();
    this.source = this.dataTarget.textContent ?? '';
    this.day = JSON.parse(this.source) as DayData;
    this.clock = new Intl.DateTimeFormat(appLocale(), {
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
      timeZone: this.day.zone,
    });

    this.hideTooltip();
    this.chart?.destroy();
    this.chart = new Chart(
      chartContext(this.canvasTarget) ?? this.canvasTarget,
      {
        type: 'line',
        data: { datasets: [this.line()] },
        options: this.options(),
        plugins: this.plugins(),
      },
    );
  }

  // The line of the state of charge. Its points are where it turns, and the
  // steps of the hover between them. Without a state of charge, they are there
  // for the hover alone.
  private line(): ChartDataset<'line', Point[]> {
    const { from, soc = [] } = this.day;
    const points: Point[] = soc.map(([x, y, known]) => ({ x, y, known }));
    for (let x = from; x <= this.end; x += HOVER_STEP)
      points.push({ x, y: socAt(soc, x) ?? 0, known: knownAt(soc, x) });

    return {
      data: points.sort((a, b) => a.x - b.x),
      yAxisID: 'soc',
      showLine: soc.length > 0,
      borderColor: this.color('--color-soc'),
      borderWidth: 2.5,
      borderJoinStyle: 'round',
      borderCapStyle: 'round',
      pointRadius: 0,
      pointHoverRadius: ({ raw }) => (isDrawn(raw) ? 5 : 0),
      pointHoverBackgroundColor: this.color('--color-soc'),
      pointHoverBorderColor: this.color('--color-page'),
      pointHoverBorderWidth: 2,
      // Not cut in half at 100 %
      clip: false,
      // Practically straight. Without it, Chart.js joins the points of a pixel,
      // which draws a notch into a steep line.
      tension: 0.001,
      fill: soc.length > 0 && 'origin',
      backgroundColor: ({ chart }) => this.fade(chart),
      segment: {
        borderColor: ({ p0 }) => (isDrawn(raw(p0)) ? undefined : 'transparent'),
        backgroundColor: ({ p0 }) =>
          isDrawn(raw(p0)) ? undefined : 'transparent',
        borderDash: ({ p0 }) => (raw(p0)?.known === 0 ? DASH : undefined),
      },
    };
  }

  private options(): Chart<'line', Point[]>['options'] {
    const { from, to, soc, zone } = this.day;
    const { tick, grid } = getAxisColors((name) => this.cssVar(name));
    const font = { size: 12 };

    return {
      responsive: true,
      maintainAspectRatio: false,
      layout: {
        // Also for the zoom and a new window
        padding: ({ chart }) => ({
          top: lanesRoom(chart, this.lanes()),
          right: EDGE_ROOM,
        }),
      },
      animation: false,
      // The lanes stand outside the plot, where only includeInvisible finds a
      // point
      interaction: {
        mode: 'nearest',
        axis: 'x',
        intersect: false,
        includeInvisible: true,
      },
      // Chart.js calls onHover before onClick and before the tooltip
      onClick: ({ y }) => this.open(this.clickableAt(y)),
      onHover: ({ x, y }) => {
        this.point(this.eventAt(x, y));
        const event = this.clickableAt(y);
        this.canvasTarget.style.cursor =
          event && this.linkOf(event) ? 'pointer' : 'default';
      },
      plugins: {
        // Its line ends at the plot and is red, which means grid power here
        // (see lanes_plugin.ts)
        ...crosshair(false),
        tooltip: {
          enabled: false,
          external: ({ chart, tooltip }) => {
            const x = tooltip.dataPoints?.[0]?.parsed.x;
            if (tooltip.opacity === 0 || typeof x !== 'number')
              return this.hideTooltip();

            this.showTooltip(chart, tooltip.caretX, x);
          },
        },
      },
      scales: {
        x: {
          type: 'time',
          min: from,
          // A second before midnight, so the axis has no label 00:00 at its
          // end, like the other charts of a day
          max: to - 1000,
          adapters: { date: { zone, locale: appLocale() } },
          time: { unit: 'hour', displayFormats: { hour: 'HH:mm' } },
          // The invisible tick marks keep the hours off the plot. A padding
          // makes the plot narrower, too.
          grid: { display: false, tickLength: HOURS_GAP },
          border: { display: false },
          ticks: {
            stepSize: 3,
            maxRotation: 0,
            autoSkipPadding: 12,
            padding: 0,
            color: tick,
            font,
          },
          // Chart.js gives an axis no more than half of a low chart
          afterFit: (axis: Scale) => {
            axis.height = HOURS_GAP + HOURS_HEIGHT;
          },
        } as unknown as ScaleOptionsByType<'time'>,
        soc: {
          type: 'linear',
          position: 'left',
          min: 0,
          max: 100,
          grid: { display: !!soc, color: grid, drawTicks: false },
          border: { display: false },
          ticks: {
            display: !!soc,
            stepSize: 25,
            padding: 8,
            color: tick,
            font,
            callback: (value) => `${value} %`,
          },
          afterFit: (axis: Scale) => {
            axis.width = Math.max(axis.width, Y_AXIS_WIDTH);
          },
        },
      },
    };
  }

  private lanes(): Lane[] {
    const { charging, driving, events } = this.day;
    const lane = (
      title: string,
      kind: DayEvent['kind'],
      details: boolean,
      quiet: DayEvent[] = [],
    ): Lane => ({
      title,
      color: this.barColor(kind),
      details,
      bars: events.filter((event) => event.kind === kind),
      quiet,
    });
    const plugged = events.filter(({ kind }) => kind === 'plugged');

    return [
      ...(driving ? [lane(driving, 'drive', false)] : []),
      lane(charging, 'charge', true, plugged),
    ];
  }

  private plugins(): Plugin<'line'>[] {
    const { soc, today } = this.day;
    const now = soc?.at(-1);

    return [
      // Over the lanes, too, which stand above the plot
      ...buildNowShadePlugin(
        { plugins: { nowShade: { enabled: today, top: 0 } } },
        (name) => this.cssVar(name),
      ),
      buildLanesPlugin({
        lanes: this.lanes(),
        span: this.shown,
        // The state of charge now, at the end of the line of the running day
        end:
          today && now
            ? { x: now[0], y: now[1], text: `${Math.round(now[1])} %` }
            : undefined,
        color: (name, percent) => this.color(name, percent),
      }),
    ] as Plugin<'line'>[];
  }

  private barColor(kind: DayEvent['kind']): string {
    return this.color(
      {
        // A charge fills the battery, so it has the color of its line
        charge: '--color-soc',
        drive: '--color-car-drive',
        plugged: '--color-car-plugged',
      }[kind],
    );
  }

  // The end of the data: now on the running day
  private get end(): number {
    return this.day.today
      ? Math.min(Date.now(), this.day.to)
      : this.day.to - 1000;
  }

  private showTooltip(chart: Chart, caretX: number, x: number) {
    const { socReadings: soc } = this.day;
    const percent = soc && socAt(soc, x);
    const known = soc && knownAt(soc, x);
    const event = this.pointed;
    this.showAgain = () => this.showTooltip(chart, caretX, x);

    this.tooltip.show(chart, caretX, {
      time: this.clock.format(x),
      soc:
        percent === undefined
          ? undefined
          : `${known ? '' : '≈ '}${Math.round(percent)} %`,
      socIcon: percent === undefined ? undefined : this.socIcon(percent),
      event,
      color: this.barColor(event?.kind ?? 'plugged'),
    });
  }

  // The battery with the nearest quarter of its fill
  private socIcon(percent: number): string {
    const icons = this.socIconsTarget.content.children;
    return icons[Math.round((percent / 100) * (icons.length - 1))].outerHTML;
  }

  private hideTooltip() {
    this.showAgain = undefined;
    this.point(undefined);
    this.tooltip.hide();
  }

  // Chart.js draws the tooltip again only for another time, so another event at
  // the same time does it here. The next tap on a session is a first one again.
  private point(event?: DayEvent) {
    if (event === this.pointed) return;

    this.pointed = event;
    this.lastTouched = null;
    this.showAgain?.();
  }

  // Shows the hover at a time without a pointer, or ends it
  private activate(time?: number) {
    const { chart } = this;
    if (!chart) return;

    const { data } = chart.data.datasets[0];
    const index = data.findIndex(({ x }) => x >= (time ?? Infinity));
    const active =
      time === undefined
        ? []
        : [{ datasetIndex: 0, index: index < 0 ? data.length - 1 : index }];
    chart.setActiveElements(active);
    chart.tooltip?.setActiveElements(active, { x: 0, y: 0 });
    chart.draw();
  }

  // The time in which the chart shows an event. A short one, like a drive of
  // some minutes, keeps the width of a mark, but not over the end of a charge
  // before a drive, or the other way round: a car does one or the other.
  private readonly shown = ({ kind, from, to }: DayEvent): [number, number] => {
    const ends = this.day.events
      .filter((event) => event.kind !== kind && event.kind !== 'plugged')
      .map((event) => event.to)
      .filter((end) => end <= from);
    return [Math.min(from, Math.max(to - MIN_SHOWN, ...ends)), to];
  };

  // The event at a place on the canvas. The drive or the charge at this time
  // comes first. Beside it, a short bar has more room for the pointer: an event
  // in the lane below the pointer comes first, and a time plugged in last. Short
  // bars share the room, so the one with the nearest middle wins.
  private eventAt(x: number | null, y: number | null): DayEvent | undefined {
    const { chart } = this;
    if (!chart || x === null || y === null) return;

    const scale = chart.scales.x;
    const lane = laneAt(chart, this.lanes(), y);

    return this.day.events
      .map((event) => {
        const [left, right] = this.shown(event).map((time) =>
          scale.getPixelForValue(time),
        );
        return {
          event,
          width: Math.max(right - left, HIT_WIDTH),
          distance: Math.abs(x - (left + right) / 2),
          rank:
            event.kind !== 'plugged' && x >= left && x <= right
              ? -1
              : rankIn(lane, event),
        };
      })
      .filter(({ distance, width }) => distance <= width / 2)
      .sort((a, b) => a.rank - b.rank || a.distance - b.distance)[0]?.event;
  }

  // The pointed event if the pointer is on its bar or its texts. The tooltip
  // shows at each height, but a click opens only what is below the pointer.
  private clickableAt(y: number | null): DayEvent | undefined {
    const { chart, pointed } = this;
    if (!chart || !pointed || y === null) return;

    const lane = laneOn(chart, this.lanes(), y);
    return lane?.bars.includes(pointed) ? pointed : undefined;
  }

  // The link of an event for this width: the desktop and the phone have one
  // each
  private linkOf(event: DayEvent): HTMLAnchorElement | undefined {
    const index = String(this.day.events.indexOf(event));
    return this.linkTargets.find(
      (link) =>
        link.dataset.event === index &&
        window.getComputedStyle(link).display !== 'none',
    );
  }

  private open(event?: DayEvent) {
    const link = event && this.linkOf(event);
    if (!link) return;

    handleTouchOrClick(
      isTouchEnabled,
      {
        get: () => this.lastTouched,
        set: (value) => (this.lastTouched = value),
      },
      link.dataset.event!,
      () => {
        link.click();
        // Chart.js still handles the click and would show the hover again
        queueMicrotask(() => this.leave());
      },
    );
  }

  // The color of the line, which fades over the height of the plot. Chart.js
  // asks for it before it knows the size of the plot.
  private fade({ ctx, chartArea }: Chart): CanvasGradient | undefined {
    if (!chartArea) return;

    const { top, bottom } = chartArea;
    const gradient = ctx.createLinearGradient(0, top, 0, bottom);
    gradient.addColorStop(0, this.color('--color-soc', 40));
    gradient.addColorStop(1, this.color('--color-soc', 5));
    return gradient;
  }

  // A color token for the canvas, with `percent` of its opacity
  private color(name: string, percent = 100): string {
    const value = `color-mix(in srgb, var(${name}) ${percent}%, transparent)`;
    const known = this.colors.get(value);
    if (known) return known;

    const color = computedColor(value);
    this.colors.set(value, color);
    return color;
  }

  private cssVar(name: string): string {
    return window
      .getComputedStyle(document.documentElement)
      .getPropertyValue(name)
      .trim();
  }
}

const rankIn = (lane: Lane | undefined, event: DayEvent): number => {
  const plugged = event.kind === 'plugged';
  const inLane = (plugged ? lane?.quiet : lane?.bars)?.includes(event);
  return (inLane ? 0 : 2) + (plugged ? 1 : 0);
};

const raw = (element: unknown) => (element as { raw?: Point }).raw;
const isDrawn = (point: unknown): boolean =>
  (point as Point | undefined)?.known !== undefined;

// The last item that meets the condition
const last = <T>(items: T[], meets: (item: T) => boolean): T | undefined =>
  items.filter(meets).at(-1);

const between = (
  x: number,
  [from, a]: readonly number[],
  [to, b]: readonly number[],
): number => (to === from ? b : a + ((b - a) * (x - from)) / (to - from));

// Whether the line is known at a time, undefined before it starts
const knownAt = (points: SocPoint[], x: number): number | undefined =>
  last(points, ([time]) => time <= x)?.[2];

// The state of charge on a line at a time. A step gives its new value.
const socAt = (points: SocPoint[], x: number): number | undefined => {
  const start = last(points, ([time]) => time <= x);
  if (!start) return;

  const next = points[points.indexOf(start) + 1];
  return next ? between(x, start, next) : start[1];
};
