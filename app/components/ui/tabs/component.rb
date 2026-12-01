# The tabs below the head of a page on the colored bar, like the timeframes
# or the parts of the settings. A phone shows them as a segmented control,
# a wide screen in landscape as pills (see Ui::Tabs::Look). With
# `abbreviate: true`, a phone shows the inner tabs by their first letter.
# An item with a `menu` opens it from the current tab. `label:` names the
# row for a screen reader, in place of the default.
#
#   = render Ui::Tabs::Component.new do |tabs|
#     - tabs.with_item(name: 'Day', href: day_path, current: true)
class Ui::Tabs::Component < ViewComponent::Base
  renders_many :items, 'ItemComponent'

  def initialize(abbreviate: true, label: nil)
    super()
    @abbreviate = abbreviate
    @label = label
  end

  def nav_label = @label || t('.label')

  def before_render
    return unless @abbreviate

    items.each_with_index do |item, index|
      item.abbreviate = index.positive? && index < items.size - 1
    end
  end

  # One tab. It leads to its timeframe, and a timeframe that can be shown in
  # more than one way carries that choice as a menu. The menu opens from the
  # current tab alone, because the others lead somewhere first.
  class ItemComponent < ViewComponent::Base
    include Ui::Tabs::Look

    def initialize(name:, href:, current: false, menu: nil)
      super()
      @name = name
      @href = href
      @current = current
      @menu = menu
      @abbreviate = false
    end

    attr_reader :href, :menu

    def call
      return render(menu_component) if menu.present? && current

      link_to label,
              href,
              class: css_classes,
              'aria-current': (current ? 'location' : nil)
    end

    private

    def menu_component
      Ui::Tabs::Menu::Component.new(name:, items: menu, abbreviate: @abbreviate)
    end
  end
end
