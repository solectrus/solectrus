# The two round buttons beside a chart that show it in the whole window and
# back. They work with the `chart-zoom` controller on a container with the
# group `group/zoom`: the container gets `data-zoomed` while the chart fills
# the window, and the buttons swap with it. `desktop_only: true` hides the
# button that enlarges the chart on a phone, where the chart fills the screen
# already.
#
#   = render Ui::ZoomButtons::Component.new
class Ui::ZoomButtons::Component < ViewComponent::Base
  def initialize(desktop_only: false)
    super()
    @desktop_only = desktop_only
  end

  def call
    safe_join(
      [
        tag.span(maximize, class: ['group-data-zoomed/zoom:hidden', ('max-lg:hidden' if @desktop_only)]),
        tag.span(minimize, class: 'hidden group-data-zoomed/zoom:block'),
      ],
    )
  end

  private

  def maximize
    button('up-right-and-down-left-from-center', t('.maximize'), action: 'chart-zoom#maximize', chart_zoom_target: 'maximizeBtn')
  end

  def minimize
    button('down-left-and-up-right-to-center', t('.minimize'), action: 'chart-zoom#minimize')
  end

  def button(icon, title, **data)
    render Ui::Button::Component.new(type: :plain, icon:, style: :chart, title:, data: { controller: 'tooltip', **data })
  end
end
