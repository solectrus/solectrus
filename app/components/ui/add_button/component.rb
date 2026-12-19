# The button for a new entry on the desktop: a plus on the page, like in the
# head of a list or of the content of the settings. A phone has the action of
# Ui::TitleBar::Component instead, so the button hides itself below lg. It
# opens the form in the modal. The label names the new entry for the tooltip
# and for a screen reader.
#
#   = render Ui::AddButton::Component.new(href: new_settings_price_path, label: 'New price')
class Ui::AddButton::Component < ViewComponent::Base
  def initialize(href:, label:)
    super()
    @href = href
    @label = label
  end

  def call
    render Ui::Button::Component.new(
      href: @href,
      style: :control,
      icon: 'plus',
      class: 'max-lg:hidden',
      title: @label,
      'aria-label': @label,
      data: Ui::TurboModal::Component.link_data(tooltip: true),
    )
  end
end
