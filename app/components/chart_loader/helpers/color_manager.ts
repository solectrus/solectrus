// Manages dataset colors, scales, gradients, and hatch patterns for charts.
import type { Chart, ChartData, ChartDataset, ChartType } from 'chart.js';

import ChartBackgroundGradient from '@/utils/chartGradientDefault';
import {
  resolveColor,
  colorToRgba,
  darkenColor,
  lightenColor,
  toRgb,
} from '@/utils/color';

import type {
  ChartDataWithOverlap,
  ColorScaleStop,
  DatasetWithId,
  LineDatasetWithSegment,
  ResolvedColorScaleStop,
} from './types';

// The share (%) of a tint in a dataset color
const TINT_SHARE = 35;

// Applies dataset colors, gradients, and color scales based on chart data.
export class ColorManager {
  private readonly colorCache = new Map<string, string>();
  private readonly hatchPatternCache = new Map<string, CanvasPattern>();
  private typeValue: ChartType = 'line';

  constructor(
    private readonly isOverlapping: (datasets: ChartDataset[]) => boolean,
  ) {}

  setChartType(typeValue: ChartType): void {
    this.typeValue = typeValue;
  }

  clearCache(): void {
    this.colorCache.clear();
    this.hatchPatternCache.clear();
  }

  applyDatasetColors(
    data: ChartData,
    minValue: number,
    maxValue: number,
  ): void {
    const isDarkTheme = document.documentElement.classList.contains('dark');

    const lineColorFactor =
      data.datasets.length > 1
        ? isDarkTheme
          ? 0.3
          : 0.6
        : isDarkTheme
          ? 0.2
          : 0;

    // Resolve colorClass to actual CSS colors
    for (const dataset of data.datasets) {
      const datasetWithId = dataset as DatasetWithId;
      const lineDataset = dataset as ChartDataset<'line'>;
      if (datasetWithId.hideZeroSegments) this.hideZeroSegments(lineDataset);
      if (datasetWithId.dashFrom !== undefined)
        this.applyDashFrom(lineDataset, datasetWithId.dashFrom);

      // A faint line can be stronger on the dark background
      if (isDarkTheme && typeof datasetWithId.darkOpacity === 'number')
        datasetWithId.opacity = datasetWithId.darkOpacity;
      if (
        isDarkTheme &&
        datasetWithId.darkFillOpacity !== undefined &&
        datasetWithId.fillOpacity
      ) {
        const factor =
          datasetWithId.darkFillOpacity / datasetWithId.fillOpacity;
        datasetWithId.fillOpacity = datasetWithId.darkFillOpacity;
        if (datasetWithId.fillOpacityBottom !== undefined)
          datasetWithId.fillOpacityBottom *= factor;
      }
      const opacity =
        typeof datasetWithId.opacity === 'number'
          ? datasetWithId.opacity
          : undefined;

      if (datasetWithId.colorClass) {
        const resolvedColor = this.tinted(
          this.resolveColorClass(datasetWithId.colorClass),
          datasetWithId.tintColor,
        );
        if (resolvedColor) {
          datasetWithId.tooltipColor =
            datasetWithId.tooltipOpacity === undefined
              ? resolvedColor
              : colorToRgba(resolvedColor, datasetWithId.tooltipOpacity);
          const isStacked = lineDataset.stack !== undefined;
          const baseLineColor = datasetWithId.contrastLine
            ? this.contrastColor(resolvedColor, isDarkTheme)
            : isStacked || isDarkTheme
              ? (lightenColor(resolvedColor, lineColorFactor) ?? resolvedColor)
              : resolvedColor;
          const lineColor =
            opacity === undefined
              ? baseLineColor
              : colorToRgba(baseLineColor, opacity);
          const fillColor =
            opacity === undefined
              ? resolvedColor
              : colorToRgba(resolvedColor, opacity);

          const hatchFill = datasetWithId.hatchFill;
          if (hatchFill) {
            dataset.backgroundColor = (context: {
              chart: Chart;
              dataIndex: number;
            }): CanvasPattern | string | undefined => {
              if (Array.isArray(hatchFill) && !hatchFill[context.dataIndex])
                return fillColor;

              const { ctx, chartArea } = context.chart;
              if (!chartArea) return;
              return this.createHatchPattern(ctx, resolvedColor);
            };
            dataset.borderColor = lineColor;
            continue;
          }

          // A faint fill below a line fades out toward the foot of the chart,
          // while the line stays solid. The default gradient leaves it alone.
          if (datasetWithId.fillOpacity !== undefined) {
            const topColor = colorToRgba(
              resolvedColor,
              datasetWithId.fillOpacity,
            );
            const fadedColor = colorToRgba(
              resolvedColor,
              datasetWithId.fillOpacityBottom ?? 0,
            );
            dataset.backgroundColor = (context: {
              chart: Chart;
            }): CanvasGradient | string => {
              const { ctx, chartArea } = context.chart;
              if (!chartArea) return topColor;

              const gradient = ctx.createLinearGradient(
                0,
                chartArea.top,
                0,
                chartArea.bottom,
              );
              gradient.addColorStop(0, topColor);
              gradient.addColorStop(1, fadedColor);
              return gradient;
            };
            dataset.borderColor = lineColor;
            continue;
          }

          // If opacities array is provided, create color array with color-mix
          // Only lighten line color for stacked datasets to distinguish border from fill

          dataset.backgroundColor = datasetWithId.opacities?.length
            ? datasetWithId.opacities.map((opacity) =>
                colorToRgba(resolvedColor, opacity),
              )
            : fillColor;
          dataset.borderColor = lineColor;
        }
      }
    }

    const minAlpha = this.getMinAlpha(data);

    for (const dataset of data.datasets) {
      if (!dataset.data) continue;

      const datasetWithId = dataset as DatasetWithId;
      const resolvedScale = this.resolveColorScale(datasetWithId.colorScale);

      if (resolvedScale && this.applyColorScale(dataset, resolvedScale)) {
        continue;
      }

      if (
        maxValue > minValue &&
        !Array.isArray(dataset.backgroundColor) &&
        !datasetWithId.noGradient &&
        datasetWithId.fillOpacity === undefined
      ) {
        // Apply gradient only when backgroundColor is a single color (not an array)
        // and noGradient is not set
        this.setDefaultGradient(dataset, minValue, maxValue, minAlpha);
      }
    }
  }

  // A line along zero has nothing to show, and with spanGaps it would bridge
  // a night. Chart.js styles each pair of neighbouring points, the empty ones
  // between the values included. So each pair between two zero values goes
  // transparent. The server makes a value next to the night exactly zero.
  private hideZeroSegments(dataset: ChartDataset<'line'>): void {
    const values = dataset.data.map((value) => this.extractLineValue(value));
    const isZero = (value: number | null) => value === 0;

    const hidden = values.map(() => false);
    let last: number | undefined;
    values.forEach((value, index) => {
      if (value === null) return;
      if (last !== undefined && isZero(values[last]) && isZero(value))
        hidden.fill(true, last, index);
      last = index;
    });

    this.mergeSegment(dataset, {
      borderColor: ({ p0DataIndex }) =>
        hidden[p0DataIndex] ? 'transparent' : undefined,
    });
  }

  // A segment that ends at or before `dashFrom` is solid, every later one
  // keeps the dash of the dataset
  private applyDashFrom(dataset: ChartDataset<'line'>, dashFrom: number): void {
    this.mergeSegment(dataset, {
      borderDash: ({ p1 }) => {
        const { x } = p1.parsed;
        return x !== null && x <= dashFrom ? [] : undefined;
      },
    });
  }

  // Several features style the segments of one line, so each one adds its
  // own callbacks instead of replacing those of the others
  private mergeSegment(
    dataset: ChartDataset<'line'>,
    segment: NonNullable<ChartDataset<'line'>['segment']>,
  ): void {
    dataset.segment = { ...dataset.segment, ...segment };
  }

  // A line that stands out from an area of its own color: darker on the light
  // theme, lighter on the dark one
  private contrastColor(color: string, isDarkTheme: boolean): string {
    return (
      (isDarkTheme ? lightenColor(color, 0.5) : darkenColor(color, 0.45)) ??
      color
    );
  }

  private getMinAlpha(data: ChartData): number {
    const overlapping =
      (data as ChartDataWithOverlap).overlapping ??
      this.isOverlapping(data.datasets);
    const isSparseLine = this.typeValue === 'line' && !overlapping;
    return isSparseLine ? 0.2 : 0.7;
  }

  private setDefaultGradient(
    dataset: ChartDataset,
    min: number,
    max: number,
    minAlpha: number,
  ): void {
    const backgroundGradient = new ChartBackgroundGradient(
      dataset,
      min,
      max,
      minAlpha,
    );

    backgroundGradient.applyToDataset(dataset);
  }

  private resolveColorScale(
    scale?: ColorScaleStop[],
  ): ResolvedColorScaleStop[] | undefined {
    if (!scale?.length) return;

    const resolved = scale
      .map((stop) => {
        const color = this.resolveColorClass(stop.colorClass);
        if (!color) return;
        return { value: stop.value, color };
      })
      .filter(Boolean) as ResolvedColorScaleStop[];

    if (resolved.length < 2) return;

    return resolved.sort((a, b) => a.value - b.value);
  }

  private applyColorScale(
    dataset: ChartDataset,
    scale: ResolvedColorScaleStop[],
  ): boolean {
    const datasetType =
      (dataset as { type?: ChartType }).type ?? this.typeValue;

    switch (datasetType) {
      case 'bar':
        this.applyColorScaleToBar(dataset as ChartDataset<'bar'>, scale);
        return true;
      case 'line':
        this.applyColorScaleToLine(dataset as ChartDataset<'line'>, scale);
        return true;
    }

    return false;
  }

  private applyColorScaleToBar(
    dataset: ChartDataset<'bar'>,
    scale: ResolvedColorScaleStop[],
  ): void {
    dataset.backgroundColor = (context: { chart: Chart }) => {
      const { ctx, chartArea } = context.chart;
      if (chartArea)
        return this.createBarScaleGradient(
          ctx,
          context.chart,
          chartArea,
          scale,
        );
    };

    dataset.borderWidth = 0;
  }

  private applyColorScaleToLine(
    dataset: ChartDataset<'line'>,
    scale: ResolvedColorScaleStop[],
  ): void {
    const lineDataset = dataset as LineDatasetWithSegment;
    const opacity = lineDataset.opacity;
    const defaultColor =
      this.colorWithOpacity(scale[0].color, opacity) ?? '#000000';
    const lighten = document.documentElement.classList.contains('dark')
      ? lineDataset.darkLineLighten
      : undefined;
    const lineColorFor = (value: number) => {
      const color = this.colorForValue(value, scale, opacity) ?? defaultColor;
      return lighten ? (lightenColor(color, lighten) ?? color) : color;
    };

    // The color of a point of the line, from its value: the live view adds
    // and drops points, so a list by index would shift
    const pointColorOf = (value: unknown) => {
      const numeric = this.extractLineValue(value);
      return numeric == null ? defaultColor : lineColorFor(numeric);
    };

    // The swatch of the tooltip takes the color of the value, as the line
    const tooltipOpacity = (dataset as DatasetWithId).tooltipOpacity;
    (dataset as DatasetWithId).tooltipColorOf = (value) => {
      const color = pointColorOf(value);
      return tooltipOpacity === undefined
        ? color
        : colorToRgba(color, tooltipOpacity);
    };

    if (lineDataset.showLine === false) {
      const values = dataset.data ?? [];
      const pointColors = values.map((value) => {
        const numeric = this.extractLineValue(value);
        if (numeric == null) return 'transparent';
        return this.colorForValue(numeric, scale, 1) ?? defaultColor;
      });

      lineDataset.pointBackgroundColor = pointColors;
      lineDataset.pointBorderColor = pointColors;
      lineDataset.pointHoverBackgroundColor = pointColors;
      lineDataset.pointHoverBorderColor = pointColors;
      lineDataset.pointBorderWidth ??= 2;
      lineDataset.borderWidth = 0;
      return;
    }

    dataset.backgroundColor = (context: {
      chart: Chart;
      datasetIndex: number;
    }) => {
      const { ctx, chartArea } = context.chart;
      if (chartArea)
        return this.createLineScaleGradient(
          ctx,
          context.chart,
          chartArea,
          context.datasetIndex,
          scale,
          opacity,
        );
    };

    // An area without a line takes no colors per segment: Chart.js would
    // fill it piece by piece, with a seam at each piece. A fill to the
    // dataset 0, like that of a band, is a fill too.
    const filled = lineDataset.fill != null && lineDataset.fill !== false;
    if (lineDataset.borderWidth === 0 && filled) return;

    // Break the line (and its fill) at data gaps for colour-scale lines, so
    // sensor outages show as gaps like plain-colour charts. The per-segment
    // styling below otherwise makes Chart.js bridge every gap regardless of the
    // numeric spanGaps limit. Datasets with spanGaps:true (forecasts,
    // forward-filled SOC) connect sparse samples on purpose, so those keep
    // spanning.
    if (lineDataset.spanGaps !== true) {
      lineDataset.spanGaps = false;
    }

    this.mergeSegment(dataset, {
      borderColor: (ctx: { p0DataIndex: number }) => {
        const data = dataset.data ?? [];
        const index = ctx.p0DataIndex;

        if (index >= data.length - 1) return defaultColor;

        const current = this.extractLineValue(data[index]);
        const next = this.extractLineValue(data[index + 1]);

        // A step holds the value of its start
        if (lineDataset.stepped && current != null)
          return lineColorFor(current);
        if (current != null && next != null)
          return lineColorFor((current + next) / 2);
        if (current != null) return lineColorFor(current);
        if (next != null) return lineColorFor(next);

        return defaultColor;
      },
    });

    // The points of a line take the color of their value, as its segments.
    // A line in steps takes them for the mark of its hovered step.
    if (Number(lineDataset.pointRadius) > 0 || lineDataset.stepped) {
      const pointColor = (context: { raw: unknown }) =>
        pointColorOf(context.raw);
      lineDataset.pointBackgroundColor = pointColor;
      lineDataset.pointBorderColor = pointColor;
      lineDataset.pointHoverBackgroundColor = pointColor;
      lineDataset.pointHoverBorderColor = pointColor;
    }

    // At least 2, so the colors show, a wider line keeps its width
    dataset.borderWidth = Math.max(Number(dataset.borderWidth) || 0, 2);
  }

  private createLineScaleGradient(
    ctx: CanvasRenderingContext2D,
    chart: Chart,
    chartArea: { top: number; bottom: number },
    datasetIndex: number,
    scale: ResolvedColorScaleStop[],
    opacity?: number,
  ): CanvasGradient {
    const zeroY = chart.scales.y.getPixelForValue(0);
    const startY = Math.min(zeroY, chartArea.bottom);
    const endY = chartArea.top;
    const values = this.collectLineValues(chart, datasetIndex);
    const opacityFactor = opacity ?? 1;

    return this.createScaleGradient({
      ctx,
      startY,
      endY,
      scale,
      values,
      opacityFn: (position) => (0.05 + 0.25 * position) * opacityFactor,
      emptyWhenFlat: true,
    });
  }

  private createBarScaleGradient(
    ctx: CanvasRenderingContext2D,
    chart: Chart,
    chartArea: { top: number; bottom: number },
    scale: ResolvedColorScaleStop[],
  ): CanvasGradient {
    // Align gradient to the Y axis range so every pixel renders the color
    // matching its value, keeping bars and same-value point markers in sync.
    const yScale = chart.scales.y;

    return this.createScaleGradient({
      ctx,
      startY: chartArea.bottom,
      endY: chartArea.top,
      scale,
      values: [yScale.min, yScale.max],
      opacityFn: () => 1,
      emptyWhenFlat: false,
    });
  }

  private collectLineValues(chart: Chart, datasetIndex: number): number[] {
    const data = chart.data.datasets[datasetIndex].data ?? [];
    return data
      .map((value) => this.extractLineValue(value))
      .filter((value): value is number => value != null);
  }

  private extractLineValue(value: unknown): number | null {
    if (typeof value === 'number') return value;
    if (value && typeof value === 'object' && 'y' in value) {
      const y = (value as { y: unknown }).y;
      if (typeof y === 'number') return y;
    }
    return null;
  }

  private createScaleGradient({
    ctx,
    startY,
    endY,
    scale,
    values,
    opacityFn,
    emptyWhenFlat,
  }: {
    ctx: CanvasRenderingContext2D;
    startY: number;
    endY: number;
    scale: ResolvedColorScaleStop[];
    values: number[];
    opacityFn: (position: number) => number;
    emptyWhenFlat: boolean;
  }): CanvasGradient {
    const gradient = ctx.createLinearGradient(0, startY, 0, endY);
    if (values.length === 0) return this.createEmptyGradient(gradient);

    const minValue = Math.min(...values);
    const maxValue = Math.max(...values);

    if (emptyWhenFlat && minValue === maxValue) {
      return this.createEmptyGradient(gradient);
    }

    this.addScaleStops(gradient, scale, minValue, maxValue, opacityFn);
    return gradient;
  }

  private createEmptyGradient(gradient: CanvasGradient): CanvasGradient {
    gradient.addColorStop(0, 'rgba(0,0,0,0)');
    gradient.addColorStop(1, 'rgba(0,0,0,0)');
    return gradient;
  }

  private addScaleStops(
    gradient: CanvasGradient,
    scale: ResolvedColorScaleStop[],
    startValue: number,
    endValue: number,
    opacityFn: (position: number) => number,
  ): void {
    const minValue = Math.min(startValue, endValue);
    const maxValue = Math.max(startValue, endValue);

    if (minValue === maxValue) {
      const color = this.colorForValue(minValue, scale, opacityFn(0));
      if (color) gradient.addColorStop(0, color);
      if (color) gradient.addColorStop(1, color);
      return;
    }

    const stops = [
      minValue,
      ...scale
        .map((stop) => stop.value)
        .filter((value) => value > minValue && value < maxValue),
      maxValue,
    ];

    for (const value of stops) {
      const position = (value - minValue) / (maxValue - minValue);
      const color = this.colorForValue(value, scale, opacityFn(position));
      if (color) gradient.addColorStop(position, color);
    }
  }

  private colorForValue(
    value: number,
    scale: ResolvedColorScaleStop[],
    opacity?: number,
  ): string | undefined {
    const sorted = scale;
    const minStop = sorted[0];
    const maxStop = sorted[sorted.length - 1];

    if (value <= minStop.value)
      return this.colorWithOpacity(minStop.color, opacity);
    if (value >= maxStop.value)
      return this.colorWithOpacity(maxStop.color, opacity);

    let lower = minStop;
    let upper = maxStop;

    for (const stop of sorted) {
      if (stop.value <= value) lower = stop;
      if (stop.value >= value) {
        upper = stop;
        break;
      }
    }

    const range = upper.value - lower.value;
    if (range <= 0) return this.colorWithOpacity(lower.color, opacity ?? 1);

    const ratio = (value - lower.value) / range;
    return this.interpolateColor(lower.color, upper.color, ratio, opacity);
  }

  private interpolateColor(
    from: string,
    to: string,
    ratio: number,
    opacity?: number,
  ): string | undefined {
    const start = toRgb(from);
    const end = toRgb(to);
    if (!start || !end) return;

    const clamped = Math.min(Math.max(ratio, 0), 1);
    const r = Math.round(start.r + (end.r - start.r) * clamped);
    const g = Math.round(start.g + (end.g - start.g) * clamped);
    const b = Math.round(start.b + (end.b - start.b) * clamped);

    const startAlpha = start.a ?? 1;
    const endAlpha = end.a ?? 1;
    let alpha = startAlpha + (endAlpha - startAlpha) * clamped;
    if (opacity !== undefined) alpha *= opacity;

    if (opacity === undefined && alpha >= 1) {
      return `#${this.toHex(r)}${this.toHex(g)}${this.toHex(b)}`;
    }

    return `rgba(${r}, ${g}, ${b}, ${Math.min(Math.max(alpha, 0), 1)})`;
  }

  private colorWithOpacity(
    color: string,
    opacity?: number,
  ): string | undefined {
    const rgb = toRgb(color);
    if (!rgb) return;

    if (opacity === undefined) {
      if (rgb.a === undefined || rgb.a >= 1) {
        return `#${this.toHex(rgb.r)}${this.toHex(rgb.g)}${this.toHex(rgb.b)}`;
      }
      return `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${rgb.a})`;
    }

    const baseAlpha = rgb.a ?? 1;
    const finalAlpha = Math.min(Math.max(baseAlpha * opacity, 0), 1);
    return `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${finalAlpha})`;
  }

  private toHex(value: number): string {
    return value.toString(16).padStart(2, '0');
  }

  // The color of the class with a share of the tint. The palette color stays
  // the base, so it fits the other charts in light and dark mode. The tint is
  // the color of a car, dimmed in dark mode like everywhere else (see the
  // utility car-color).
  private tinted(
    color: string | undefined,
    tint: string | undefined,
  ): string | undefined {
    if (!color || !tint) return color;

    return (
      this.probeBackground(`${color}|${tint}`, (element) => {
        element.className = 'car-color';
        element.style.setProperty('--car-color', tint);
        element.style.backgroundColor = `color-mix(in oklab, ${color}, var(--car-color-shown) ${TINT_SHARE}%)`;
      }) ?? color
    );
  }

  private resolveColorClass(colorClass: string): string | undefined {
    // A color of the user, like the color of a car, is a hex code, because
    // Tailwind has no class for a color that only the database knows.
    if (colorClass.startsWith('#')) return resolveColor(colorClass);

    return this.probeBackground(colorClass, (element) => {
      element.className = colorClass;
    });
  }

  // The computed background color of a hidden element, cached under the key
  private probeBackground(
    key: string,
    style: (element: HTMLElement) => void,
  ): string | undefined {
    const cached = this.colorCache.get(key);
    if (cached) return cached;

    const element = document.createElement('div');
    style(element);
    element.style.position = 'absolute';
    element.style.left = '-9999px';
    element.style.width = '1px';
    element.style.height = '1px';
    element.style.pointerEvents = 'none';
    document.body.appendChild(element);

    const computed = window.getComputedStyle(element).backgroundColor;
    document.body.removeChild(element);

    if (
      !computed ||
      computed === 'transparent' ||
      computed === 'rgba(0, 0, 0, 0)'
    )
      return;

    const resolved = resolveColor(computed);
    if (!resolved) return;

    this.colorCache.set(key, resolved);
    return resolved;
  }

  private createHatchPattern(
    ctx: CanvasRenderingContext2D,
    color: string,
  ): CanvasPattern | string {
    const cached = this.hatchPatternCache.get(color);
    if (cached) return cached;

    const size = 8;
    const canvas = document.createElement('canvas');
    canvas.width = size;
    canvas.height = size;

    const context = canvas.getContext('2d');
    if (!context) return colorToRgba(color, 0.15) ?? color;

    const lineColor = colorToRgba(color, 0.6) ?? color;
    context.strokeStyle = lineColor;
    context.lineWidth = 1;
    context.lineCap = 'butt';
    context.lineJoin = 'miter';
    context.beginPath();
    context.moveTo(0, size);
    context.lineTo(size, 0);
    context.stroke();

    const pattern = ctx.createPattern(canvas, 'repeat');
    if (!pattern) return lineColor;

    this.hatchPatternCache.set(color, pattern);
    return pattern;
  }
}
