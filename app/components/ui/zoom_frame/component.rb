# The frame of a chart that a click shows in the whole window (see
# chart_zoom_controller.ts). It holds the zoom buttons at the top right, the
# title that shows only in the whole window, the overlay while the chart of
# the zoomed timeframe loads, and the chart as its content. `data:` adds the
# controller of the chart and its values; the frame adds `chart-zoom`.
# `desktop_only: true` keeps a phone from enlarging the chart (see
# Ui::ZoomButtons). The `controls` slot stands before the zoom buttons, like
# an InfoIcon.
#
#   = render Ui::ZoomFrame::Component.new(title: sensor.display_name, subtitle: timeframe.localized, data: { controller: 'chart' }) do
#     canvas
class Ui::ZoomFrame::Component < ViewComponent::Base
  FRAME_CLASS = 'flex flex-col group/zoom group-data-zoomed/zoom:fixed group-data-zoomed/zoom:inset-0 ' \
                'group-data-zoomed/zoom:z-45 group-data-zoomed/zoom:p-6 group-data-zoomed/zoom:bg-page'.freeze

  # z-6, not z-10: above the canvas and the loading overlay (z-5), but below
  # the header, whose own stacking context is z-10. At the same level these
  # buttons would cover a menu opened from the navigation above them. A
  # container can move them from the corner with the variables --zoom-top and
  # --zoom-right, like into the chart area (see Outlook::Component).
  CONTROLS_CLASS = 'absolute right-[var(--zoom-right,0px)] top-[var(--zoom-top,0px)] z-6 flex items-center gap-3 ' \
                   'group-data-zoomed/zoom:right-4 group-data-zoomed/zoom:top-4'.freeze

  # The title spans the full width beside the buttons, so clicks pass through
  TITLE_CLASS = 'hidden text-center pointer-events-none group-data-zoomed/zoom:relative ' \
                'group-data-zoomed/zoom:z-6 group-data-zoomed/zoom:block'.freeze

  LOADING_CLASS = 'hidden absolute inset-0 z-5 items-center justify-center bg-page ' \
                  '[&_.delayed-fade-in]:animate-none [&_.delayed-fade-in]:opacity-100'.freeze
  private_constant :FRAME_CLASS, :CONTROLS_CLASS, :TITLE_CLASS, :LOADING_CLASS

  renders_one :controls

  def initialize(title:, subtitle: nil, desktop_only: false, data: {}, **html_options)
    super()
    @title = title
    @subtitle = subtitle
    @desktop_only = desktop_only
    @data = data
    @html_options = html_options
  end

  def call
    tag.div(**@html_options, class: [FRAME_CLASS, @html_options[:class]], data: frame_data) do
      safe_join([controls_tag, title_tag, content, loading_tag])
    end
  end

  private

  def frame_data = @data.merge(controller: [@data[:controller], 'chart-zoom'].compact.join(' '))

  def controls_tag
    tag.div(class: CONTROLS_CLASS) { safe_join([controls, render(Ui::ZoomButtons::Component.new(desktop_only: @desktop_only))].compact) }
  end

  def title_tag
    tag.div(class: TITLE_CLASS) do
      tag.div(class: 'md:inline-flex md:items-baseline md:gap-2') do
        safe_join([tag.div(@title, class: 'font-bold text-fg'), (tag.div(@subtitle, class: 'font-normal text-muted') if @subtitle)].compact)
      end
    end
  end

  def loading_tag
    tag.div(class: LOADING_CLASS, data: { chart_zoom_target: 'loading' }) { render Ui::Loading::Component.new }
  end
end
