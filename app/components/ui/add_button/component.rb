# The button for a new entry on the desktop: a plus on the page, like in the
# head of a list or of the content of the settings. A phone has the action of
# Ui::TitleBar::Component instead, so the button hides itself below lg. It
# opens the form in the modal. The label names the new entry for the tooltip
# and for a screen reader.
#
#   = render Ui::AddButton::Component.new(href: new_settings_price_path, label: 'New price')
class Ui::AddButton::Component < ViewComponent::Base
  # The colors of a dropdown on the page, like the filter of a list
  CSS_CLASS = "hidden lg:flex size-9 shrink-0 items-center justify-center rounded-control click-animation focus-ring #{Ui::Dropdown::Component.button_class(:default)}".freeze
  private_constant :CSS_CLASS

  def initialize(href:, label:)
    super()
    @href = href
    @label = label
  end

  def call
    link_to @href,
            class: CSS_CLASS,
            title: @label,
            'aria-label': @label,
            data: Ui::TurboModal::Component.link_data(tooltip: true) do
      icon('plus')
    end
  end
end
