import { Controller } from '@hotwired/stimulus';
import { debounce, type Debounced } from '@/utils/debounce';
import { isReducedMotion, isTouchEnabled } from '@/utils/device';
import { appLocale } from '@/utils/locale';
import * as Turbo from '@hotwired/turbo';

import type {
  ChartOptions,
  ChartType,
  ChartData,
  ChartEvent,
  ActiveElement,
  Plugin,
} from 'chart.js';
import {
  Chart,
  LineElement,
  BarElement,
  PointElement,
  BarController,
  LineController,
  ScatterController,
  CategoryScale,
  LinearScale,
  TimeScale,
  Filler,
  Title,
  Tooltip,
} from 'chart.js';

import 'chartjs-adapter-luxon';
import zoomPlugin from 'chartjs-plugin-zoom';
import { CrosshairPlugin } from 'chartjs-plugin-crosshair';

import { buildCustomXAxisPlugin } from '@/utils/chartPluginCustomXAxis';
import { buildNowShadePlugin } from '@/utils/chartPluginNowShade';
import { buildPriceStepsPlugin } from '@/utils/chartPluginPriceSteps';
import { buildHoverSyncPlugin } from '@/utils/chartPluginHoverSync';
import { buildExtremesPlugin } from '@/utils/chartPluginExtremes';
import { buildRoundedStackTopPlugin } from '@/utils/chartPluginRoundedStackTop';

// Axes & styling
import {
  applyAxisStyles,
  applyXAxisEmphasis,
  buildAverageMarksPlugin,
  applyXAxisTemperatureFormatter,
  applyYAxisTickFormatter,
  applyYAxisZeroLine,
  applyY1TemperatureFormatter,
  applyZeroLineHighlight,
  getAxisColors,
} from './helpers';

// Options & tooltip setup
import {
  applyChartDefaults,
  chartContext,
  applyGroupedYAxisWidth,
  applyLocaleToTimeScale,
  applyTooltipTheme,
  configureChartTooltip,
  ensureFixedBottomTooltipPositioner,
  configurePowerBalanceTooltip,
  getPowerBalanceFlags,
  handleDoubleClickReset,
} from './helpers';

// Interactions
import {
  buildDrilldownUrl,
  handleChartClick,
  handleHoverCursor,
  handleTouchOrClick,
  touchTargetOf,
} from './helpers';

// Tooltips
import {
  buildTooltipCallbacks,
  GenericChartTooltip,
  PowerBalanceTooltip,
} from './helpers';

// Data & formatting
import {
  ColorManager,
  extractNumericValue,
  formatNumber,
  roundingDigits,
  isOverlapping,
  maxOf,
  minOf,
} from './helpers';
import type { Range, TimeScaleOptions, TooltipConfig } from './helpers';

Chart.register(
  LineElement,
  BarElement,
  PointElement,
  BarController,
  LineController,
  ScatterController,
  CategoryScale,
  LinearScale,
  TimeScale,
  Filler,
  Title,
  Tooltip,
  zoomPlugin,
  CrosshairPlugin,
);

applyChartDefaults();
ensureFixedBottomTooltipPositioner(-14);

const CHART_FONT_SIZE = 12;
const CHART_FONT_SIZE_FULLSCREEN = 17;

type ScaleOverrides = {
  target?: 'axis' | 'tooltip';
  autoKilo?: boolean;
  range?: Range;
  // In place of the unit of the chart
  unit?: string;
};

export default class extends Controller<HTMLCanvasElement> {
  static readonly values = {
    type: String,
    unit: String,
    decimals: Number,
    scalable: Boolean,
    currency: String,
    sourceLabel: String,
    usageLabel: String,
  };

  static readonly targets = ['container', 'canvas', 'data', 'options'];

  declare readonly containerTarget: HTMLDivElement;
  declare readonly hasContainerTarget: boolean;
  declare readonly canvasTarget: HTMLCanvasElement;
  declare readonly dataTarget: HTMLScriptElement;
  declare readonly optionsTarget: HTMLScriptElement;

  declare readonly hasCanvasTarget: boolean;
  declare readonly hasDataTarget: boolean;
  declare readonly hasOptionsTarget: boolean;

  declare typeValue: ChartType;
  declare readonly hasTypeValue: boolean;

  declare unitValue: string;
  declare readonly hasUnitValue: boolean;

  declare decimalsValue: number;
  declare readonly hasDecimalsValue: boolean;

  declare scalableValue: boolean;

  declare currencyValue: string;
  declare readonly hasCurrencyValue: boolean;

  declare sourceLabelValue: string;
  declare readonly hasSourceLabelValue: boolean;

  declare usageLabelValue: string;
  declare readonly hasUsageLabelValue: boolean;

  private boundHandleResize?: Debounced<[]>;
  private boundHandleDblClick?: (event: MouseEvent) => void;
  private boundHandleThemeChange?: () => void;
  private containerObserver?: ResizeObserver;
  private debouncedChartResize?: Debounced<[]>;
  private chart?: Chart;
  private readonly colorManager = new ColorManager((datasets) =>
    isOverlapping(datasets),
  );
  private animationTimeout?: ReturnType<typeof setTimeout>;

  private maxValue: number = 0;
  private minValue: number = 0;
  private locale: string = 'en';
  private lastTouchedTarget: string | null = null;
  private powerBalanceTooltip?: PowerBalanceTooltip;
  private genericTooltip?: GenericChartTooltip;

  connect() {
    this.process();

    this.boundHandleResize = debounce(100, this.handleResize.bind(this));
    window.addEventListener('resize', this.boundHandleResize);
    document.addEventListener('fullscreenchange', this.boundHandleResize);

    // Chart.js loses a resize that arrives during its first animation: it
    // keeps an older size for the next draw, and that size wins over the
    // newer one. This happens when the stats above grow after they load. A
    // late resize, once the container has settled, measures it again.
    if (this.hasContainerTarget) {
      this.debouncedChartResize = debounce(100, () => this.chart?.resize());
      this.containerObserver = new ResizeObserver(this.debouncedChartResize);
      this.containerObserver.observe(this.containerTarget);
    }

    this.boundHandleDblClick = this.handleDblClick.bind(this);
    this.canvasTarget.addEventListener('dblclick', this.boundHandleDblClick);

    this.boundHandleThemeChange = this.handleThemeChange.bind(this);
    document.addEventListener('theme:changed', this.boundHandleThemeChange);
  }

  disconnect() {
    if (this.animationTimeout) {
      clearTimeout(this.animationTimeout);
      this.animationTimeout = undefined;
      document.body.classList.remove('transition-stopper');
    }

    // A debounced call can still be pending, and it must not reach a chart
    // that is destroyed below.
    if (this.boundHandleResize) {
      window.removeEventListener('resize', this.boundHandleResize);
      document.removeEventListener('fullscreenchange', this.boundHandleResize);
      this.boundHandleResize.cancel();
    }

    this.containerObserver?.disconnect();
    this.debouncedChartResize?.cancel();

    // During a Turbo morph the canvas may already be removed from the DOM
    // before this controller disconnects, so guard the target access.
    if (this.boundHandleDblClick && this.hasCanvasTarget)
      this.canvasTarget.removeEventListener(
        'dblclick',
        this.boundHandleDblClick,
      );

    if (this.boundHandleThemeChange)
      document.removeEventListener(
        'theme:changed',
        this.boundHandleThemeChange,
      );

    this.destroyChart();

    this.powerBalanceTooltip?.destroy();
    this.powerBalanceTooltip = undefined;

    this.genericTooltip?.destroy();
    this.genericTooltip = undefined;
  }

  private handleResize() {
    // Disable animation when resizing
    document.body.classList.add('transition-stopper');

    this.destroyChart();
    this.process();

    this.animationTimeout = setTimeout(() => {
      // Re-enable animation
      document.body.classList.remove('transition-stopper');
    }, 200);
  }

  private handleThemeChange() {
    this.colorManager.clearCache();
    this.destroyChart();
    this.process();
  }

  // Chart.js keeps no canvas after destroy, so a later resize() would throw.
  // Drop the reference, then `this.chart?.` skips a destroyed chart.
  private destroyChart() {
    this.chart?.destroy();
    this.chart = undefined;
  }

  private process() {
    const data = this.getData();
    if (!data) return;

    const options = this.getOptions();
    if (!options) return;

    Chart.defaults.font.size = document.fullscreenElement
      ? CHART_FONT_SIZE_FULLSCREEN
      : CHART_FONT_SIZE;

    // Disable animation when user prefers reduced motion or during resize
    const serverAnimation = options.animation;
    if (
      isReducedMotion() ||
      document.body.classList.contains('transition-stopper')
    )
      options.animation = false;

    if (!options.scales?.x || !options.scales?.y) return;

    // I18n
    this.locale = appLocale();
    // Set locale for time-based charts (skip for scatter charts with linear x-axis)
    applyLocaleToTimeScale(options.scales.x as TimeScaleOptions, this.locale);

    this.maxValue = maxOf(data);
    this.minValue = minOf(data);

    const axisColors = getAxisColors(this.getCssVar.bind(this));
    applyAxisStyles(options, axisColors);
    applyGroupedYAxisWidth(options);
    applyTooltipTheme(options, this.getCssVar.bind(this));

    applyYAxisTickFormatter(options, (value, target) =>
      this.formattedNumber(value, { target }),
    );
    applyXAxisTemperatureFormatter(options);
    applyXAxisEmphasis(options);
    applyZeroLineHighlight(options, axisColors);
    applyY1TemperatureFormatter(options);
    applyYAxisZeroLine(options, axisColors, this.minValue);

    options.onClick = (
      _event: ChartEvent,
      elements: ActiveElement[],
      chart: Chart,
    ) => {
      handleChartClick(
        elements,
        chart,
        (path) =>
          handleTouchOrClick(
            isTouchEnabled,
            this.touchTargetState(),
            touchTargetOf(elements[0]),
            () => Turbo.visit(path),
          ),
        (timestamp) =>
          handleTouchOrClick(
            isTouchEnabled,
            this.touchTargetState(),
            touchTargetOf(elements[0]),
            () => this.navigateToDrilldown(timestamp),
          ),
      );
    };

    options.onHover = (
      event: ChartEvent,
      elements: ActiveElement[],
      chart: Chart,
    ) => handleHoverCursor(event, elements, chart);

    configureChartTooltip(options, data, {
      getTooltipFlags: getPowerBalanceFlags,
      configurePowerBalanceTooltip:
        this.configurePowerBalanceTooltip.bind(this),
      configureGenericTooltip: this.configureGenericTooltip.bind(this),
      configureTooltipCallbacks: this.configureTooltipCallbacks.bind(this),
    });

    this.colorManager.setChartType(this.typeValue);
    this.colorManager.applyDatasetColors(data, this.minValue, this.maxValue);

    const plugins = this.buildCustomPlugins(options);

    const suppressedAnimation =
      options.animation === false && !isReducedMotion();

    const context = chartContext(this.canvasTarget) ?? this.canvasTarget;
    this.chart = new Chart(context, {
      type: this.typeValue,
      data,
      options,
      plugins,
    });

    // Re-enable animation for subsequent updates (e.g. addPointToChart). Restore
    // the server's options: without them, Chart.js animates for its default
    // 1000 ms instead of 300 ms.
    if (suppressedAnimation && this.chart)
      this.chart.options.animation = serverAnimation;
  }

  private buildCustomPlugins(options: Record<string, unknown>): Plugin[] {
    return [
      ...buildCustomXAxisPlugin(options),
      ...buildNowShadePlugin(options, this.getCssVar.bind(this)),
      ...buildPriceStepsPlugin(options, this.getCssVar.bind(this)),
      ...buildHoverSyncPlugin(options),
      ...buildExtremesPlugin(
        options,
        this.getCssVar.bind(this),
        (value, unit) => this.formattedNumber(value, { unit }),
      ),
      buildRoundedStackTopPlugin(),
      buildAverageMarksPlugin(this.getCssVar.bind(this)),
    ];
  }

  private configurePowerBalanceTooltip(
    tooltip: TooltipConfig,
    flags: {
      isPowerBalance: boolean;
      sourceIds: Set<string>;
      usageIds: Set<string>;
      orderMap: Map<string, number>;
    },
  ): void {
    configurePowerBalanceTooltip(tooltip, flags, {
      getTooltip: () => this.powerBalanceTooltip,
      setTooltip: (tooltipInstance) => {
        this.powerBalanceTooltip = tooltipInstance;
      },
      buildTooltip: () => {
        // A line chart shows power, which stays in watts. Only a bar chart
        // of energy scales with the range of the tooltip.
        const autoKilo = this.typeValue !== 'line';
        return new PowerBalanceTooltip(
          (value, range) =>
            this.formattedNumber(Math.abs(value), { autoKilo, range }),
          this.sourceLabelValue,
          this.usageLabelValue,
        );
      },
    });
  }

  private configureGenericTooltip(tooltip: TooltipConfig): void {
    if (!this.genericTooltip) {
      this.genericTooltip = new GenericChartTooltip();
    }

    tooltip.enabled = false;
    tooltip.external = (context) => this.genericTooltip?.render(context);
  }

  private configureTooltipCallbacks(
    tooltip: TooltipConfig,
    data: ChartData,
    flags: {
      isPowerSplitterStack: boolean;
      isInverterStack: boolean;
      isHeatingStack: boolean;
      isTotalConsumptionStack: boolean;
    },
  ): void {
    tooltip.callbacks = buildTooltipCallbacks(
      {
        locale: this.locale,
        formattedNumber: (value, range) =>
          this.formattedNumber(value, { range }),
        roundingDigits: (range) => roundingDigits(this.scaleOptions({ range })),
        extractNumericValue,
      },
      data,
      flags,
    );
  }

  private getCssVar(name: string): string {
    return window
      .getComputedStyle(document.documentElement)
      .getPropertyValue(name)
      .trim();
  }

  private getData(): ChartData | undefined {
    if (this.hasDataTarget && this.dataTarget.textContent)
      return JSON.parse(this.dataTarget.textContent);
  }

  private getOptions(): ChartOptions | undefined {
    if (this.hasOptionsTarget && this.optionsTarget.textContent)
      return JSON.parse(this.optionsTarget.textContent);
  }

  private formattedNumber(number: number, options: ScaleOverrides = {}) {
    return formatNumber(number, {
      locale: this.locale,
      ...this.scaleOptions(options),
    });
  }

  // The scale of a number, which formattedNumber and roundingDigits share.
  // Without a range, the axis scales the value.
  private scaleOptions({
    target = 'tooltip',
    autoKilo = true,
    range,
    unit,
  }: ScaleOverrides) {
    return {
      target,
      autoKilo,
      unitValue: unit ?? this.unitValue,
      decimals: this.hasDecimalsValue ? this.decimalsValue : undefined,
      scalable: this.scalableValue,
      currency: this.currencyValue,
      range: range ?? this.axisRange(),
    };
  }

  // The range of the axis, for everything that is not shown inside one
  // tooltip. Both ends come from the same source, so they never mix.
  private axisRange(): Range {
    return {
      min: this.chart?.scales.y.min ?? this.minValue,
      max: this.chart?.scales.y.max ?? this.maxValue,
    };
  }

  private handleDblClick() {
    handleDoubleClickReset(this.chart);
  }

  private touchTargetState() {
    return {
      get: () => this.lastTouchedTarget,
      set: (value: string | null) => {
        this.lastTouchedTarget = value;
      },
    };
  }

  private navigateToDrilldown(timestamp: number) {
    const newUrl = buildDrilldownUrl(window.location.href, timestamp);
    if (newUrl) Turbo.visit(newUrl);
  }
}
