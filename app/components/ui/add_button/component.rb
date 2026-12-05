# The button for a new entry of a list on the desktop: a plus on the header,
# where a phone has the action of Ui::TitleBar::Component. It opens the form
# in the modal and hides itself below lg. The label names the new entry for
# the tooltip and for a screen reader. `look: :card` puts it on the page
# instead, like in the head of the content of the settings.
#
#   = render Ui::AddButton::Component.new(href: new_settings_price_path, label: 'New price')
class Ui::AddButton::Component < ViewComponent::Base
  # The height of the other buttons on the header, like the car filter of
  # the charging sessions, and their look on the header or on the page
  BASE_CLASS = 'hidden lg:flex size-9 shrink-0 items-center justify-center rounded-control click-animation'.freeze
  LOOK_CLASS = {
    header: "focus-ring-chrome #{Ui::Dropdown::Component.button_class(:header)}",
    card: "focus-ring #{Ui::Dropdown::Component.button_class(:default)}",
  }.freeze
  private_constant :BASE_CLASS, :LOOK_CLASS

  def initialize(href:, label:, look: :header)
    super()
    @href = href
    @label = label
    @look = look
  end

  def call
    link_to @href,
            class: "#{BASE_CLASS} #{LOOK_CLASS[@look]}",
            title: @label,
            'aria-label': @label,
            data: Ui::TurboModal::Component.link_data(tooltip: true) do
      icon('plus')
    end
  end
end
