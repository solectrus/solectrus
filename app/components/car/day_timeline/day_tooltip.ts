import type { Chart } from 'chart.js';

import {
  createTooltipElement,
  escapeHtml,
  hideTooltip,
  positionTooltipElement,
} from '../../chart_loader/helpers/tooltip_utils';
import type { DayEvent } from './types';

// The pointer rests this long on a drive before the tooltip asks for the name
// of its goal, so a pointer on its way asks for nothing
const GOAL_DELAY = 200;

interface TooltipContent {
  time: string;
  // The state of charge at this time
  soc?: string;
  // The markup of the icon in front of it
  socIcon?: string;
  event?: DayEvent;
  // The color of the bar of the event
  color: string;
}

const swatch = (color: string): string =>
  `<span class="label-value-swatch" style="background:${color}"></span>`;

const row = (label: string, value: string): string => `
  <div class="label-value-row">
    <div class="chart-tooltip-label">${label}</div>
    <div class="chart-tooltip-value">${value}</div>
  </div>`;

const notes = (texts: string[]): string =>
  texts
    .map(
      (text) =>
        `<div class="chart-tooltip-note chart-tooltip-wrap">${escapeHtml(text)}</div>`,
    )
    .join('');

// The tooltip of the day of a car: the time of the pointer with the state of
// charge, and below them what the car did at that time
export default class DayTooltip {
  private element?: HTMLDivElement;
  private event?: DayEvent;
  private goalTimer?: number;
  private redraw?: () => void;

  show(chart: Chart, caretX: number, content: TooltipContent) {
    const { event } = content;
    if (event !== this.event) {
      window.clearTimeout(this.goalTimer);
      this.event = event;
      if (event?.goal)
        this.goalTimer = window.setTimeout(
          () => void this.loadGoal(event),
          GOAL_DELAY,
        );
    }
    // Each move of the pointer draws the tooltip, and the last one draws it
    // again with the name
    this.redraw = () => this.draw(chart, caretX, content);
    this.redraw();
  }

  hide() {
    window.clearTimeout(this.goalTimer);
    this.event = undefined;
    if (this.element) hideTooltip(this.element);
  }

  destroy() {
    this.hide();
    this.element?.remove();
    this.element = undefined;
  }

  private draw(chart: Chart, caretX: number, content: TooltipContent) {
    this.element ??= createTooltipElement();
    this.element.querySelector('.chart-tooltip-content')!.innerHTML =
      this.html(content);

    const { top } = chart.canvas.getBoundingClientRect();
    const { chartArea } = chart;
    positionTooltipElement(
      this.element,
      chart,
      caretX,
      top + (chartArea.top + chartArea.bottom) / 2,
    );
  }

  // The name of the goal of a drive, which the server asks for once. Without
  // an answer, the tooltip keeps its lines.
  private async loadGoal(event: DayEvent) {
    const { url, lines } = event.goal!;
    event.goal = undefined;

    const response = await fetch(url).catch(() => undefined);
    const name = response?.ok && (await response.text());
    if (!name) return;

    event.lines = lines.map((line) => line.replace(':place', () => name));
    if (event === this.event) this.redraw?.();
  }

  private html({ time, soc, socIcon, event, color }: TooltipContent): string {
    return [
      row(
        `<span class="chart-tooltip-title">${escapeHtml(time)}</span>`,
        soc ? `${socIcon} ${escapeHtml(soc)}` : '',
      ),
      event ? this.eventHtml(event, color) : '',
    ].join('');
  }

  private eventHtml(
    { title, lines, parts, notes: remarks }: DayEvent,
    color: string,
  ): string {
    const rows = parts.map(([label, value]) =>
      row(escapeHtml(label), escapeHtml(value)),
    );
    return [
      '<div class="label-value-separator my-1"></div>',
      `<div class="flex items-center gap-2 font-bold">${swatch(color)}${escapeHtml(title)}</div>`,
      notes(lines),
      rows.length
        ? `<div class="chart-tooltip-group mt-1">${rows.join('')}</div>`
        : '',
      notes(remarks),
    ].join('');
  }
}
